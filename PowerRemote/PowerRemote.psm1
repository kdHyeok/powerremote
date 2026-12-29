Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not $IsWindows) { throw 'PowerRemote requires PowerShell 7.4 or later on Windows.' }

$script:DataDirectory = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'PowerRemote'

function Read-RemoteProfile {
    param([string]$Name)

    $path = Join-Path $script:DataDirectory "profile-$Name.json"
    if (-not [IO.File]::Exists($path)) { throw "Remote profile '$Name' does not exist." }
    $profile = Get-Content -LiteralPath $path -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable
    # Older releases saved SSH-capable profiles as Sftp.
    if ($profile['Protocol'] -eq 'Sftp') { $profile['Protocol'] = 'Ssh' }
    $profile['IdentityFile'] ??= ''
    $profile['ProtectedKeyPassphrase'] ??= ''
    [pscustomobject]$profile
}

function Set-RemoteProfile {
    [CmdletBinding(DefaultParameterSetName = 'Password')]
    param(
        [Parameter(Mandatory, Position = 0)][ValidatePattern('\A[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}\z')][string]$Name,
        [Parameter(Mandatory)][ValidatePattern('\A[a-zA-Z0-9:][a-zA-Z0-9.:-]*\z')][string]$HostName,
        [ValidateSet('Ssh')][string]$Protocol = 'Ssh',
        [ValidateRange(1, 65535)][int]$Port = 22,
        [ValidatePattern('\ASHA256:[a-zA-Z0-9+/]{43}=?\z')][string]$SshFingerprint,
        [string]$UserName,
        [Parameter(ParameterSetName = 'Password')][PSCredential]$Credential,
        [Parameter(Mandatory, ParameterSetName = 'Key')][string]$IdentityFile,
        [Parameter(ParameterSetName = 'Key')][SecureString]$KeyPassphrase
    )

    if ([Uri]::CheckHostName($HostName) -eq [UriHostNameType]::Unknown) {
        throw 'Enter a DNS name or an IP address without a scheme, brackets or port.'
    }
    $password = ''
    $passphrase = ''
    if ($PSCmdlet.ParameterSetName -eq 'Key') {
        $file = Get-Item -LiteralPath $IdentityFile
        if ($file -isnot [IO.FileInfo] -or $file.Extension -in '.pub', '.ppk') {
            throw 'Use the path to an OpenSSH private key file.'
        }
        $IdentityFile = $file.FullName
    }

    $path = Join-Path $script:DataDirectory "profile-$($Name.ToLowerInvariant()).json"
    if (-not $SshFingerprint -and [IO.File]::Exists($path)) {
        $existing = Read-RemoteProfile $Name
        if ($existing.Protocol -eq 'Ssh' -and $existing.HostName -eq $HostName -and $existing.Port -eq $Port) {
            $SshFingerprint = $existing.SshFingerprint
        }
    }
    if (-not $SshFingerprint) { $SshFingerprint = Confirm-RemoteHostKey $HostName $Port }
    $SshFingerprint = 'SHA256:' + $SshFingerprint.Substring(7).TrimEnd('=')

    if ($IdentityFile) {
        if (-not $UserName) { $UserName = Read-Host 'SSH user name' }
        if (-not $PSBoundParameters.ContainsKey('KeyPassphrase')) {
            $KeyPassphrase = Read-Host 'Private key passphrase (press Enter if there is none)' -AsSecureString
        }
        if ($KeyPassphrase -and $KeyPassphrase.Length) { $passphrase = ConvertFrom-SecureString $KeyPassphrase }
    }
    else {
        if (-not $Credential) {
            $prompt = @{ Message = "Sign-in for $Name ($HostName)" }
            if ($UserName) { $prompt.UserName = $UserName }
            $Credential = Get-Credential @prompt
        }
        if (-not $Credential -or -not $Credential.Password.Length) { throw 'A password is required.' }
        $UserName = $Credential.UserName
        $password = ConvertFrom-SecureString $Credential.Password
    }
    if ([string]::IsNullOrWhiteSpace($UserName) -or $UserName -match '[\p{Cc}]') { throw 'Enter a valid user name.' }

    $profile = [ordered]@{
        Name = $Name.ToLowerInvariant()
        Protocol = $Protocol
        HostName = $HostName
        Port = $Port
        UserName = $UserName
        SshFingerprint = $SshFingerprint
        IdentityFile = $IdentityFile
        ProtectedPassword = $password
        ProtectedKeyPassphrase = $passphrase
    }
    $null = [IO.Directory]::CreateDirectory($script:DataDirectory)
    $temporary = "$path.$([Guid]::NewGuid().ToString('n')).tmp"
    try {
        [IO.File]::WriteAllText($temporary, (ConvertTo-Json -InputObject $profile))
        [IO.File]::Move($temporary, $path, $true)
    }
    finally { [IO.File]::Delete($temporary) }
    Get-RemoteProfile $Name
}

function Get-RemoteProfile {
    [CmdletBinding()]
    param([Parameter(Position = 0)][ValidatePattern('\A[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}\z')][string]$Name)

    if ($Name) {
        Read-RemoteProfile $Name | Select-Object Name, Protocol, HostName, Port, UserName,
            @{ Name = 'Authentication'; Expression = { if ($_.IdentityFile) { 'Key' } else { 'Password' } } },
            SshFingerprint, IdentityFile
        return
    }
    if (-not [IO.Directory]::Exists($script:DataDirectory)) { return }
    Get-ChildItem -LiteralPath $script:DataDirectory -Filter 'profile-*.json' -File |
        Sort-Object Name | ForEach-Object { Get-RemoteProfile $_.BaseName.Substring(8) }
}

function Remove-RemoteProfile {
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory, Position = 0)][ValidatePattern('\A[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}\z')][string]$Name)

    $path = Join-Path $script:DataDirectory "profile-$Name.json"
    if (-not [IO.File]::Exists($path)) { throw "Remote profile '$Name' does not exist." }
    if ($PSCmdlet.ShouldProcess($Name, 'Remove the local profile and saved credentials')) {
        [IO.File]::Delete($path)
    }
}

function Read-RemoteHostKey {
    param([string]$HostName, [int]$Port)

    $helper = Join-Path $PSScriptRoot 'PowerRemote.AskPass.exe'
    if (-not [IO.File]::Exists($helper)) { throw 'PowerRemote.AskPass.exe is missing from the module folder.' }
    $ssh = (Get-Command ssh.exe -CommandType Application).Source
    $temporary = [IO.Path]::GetTempFileName()
    try {
        $startInfo = [Diagnostics.ProcessStartInfo]::new($ssh)
        $startInfo.UseShellExecute = $false
        $startInfo.CreateNoWindow = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.Environment['POWERREMOTE_HOST_KEY_PROBE'] = $temporary
        $knownHostsCommand = 'KnownHostsCommand="{0}" record-host-key %I %t %K' -f $helper.Replace('\', '/')
        foreach ($argument in @('-F', 'none', '-o', $knownHostsCommand, '-o', 'BatchMode=yes',
                '-o', 'ConnectTimeout=5', '-o', 'StrictHostKeyChecking=yes', '-o', 'UserKnownHostsFile=none',
                '-o', 'GlobalKnownHostsFile=none', '-o', 'CheckHostIP=no', '-o', 'HostKeyAlgorithms=-*-cert-v01@openssh.com',
                '-N', '-T', '-n', '-p', [string]$Port, '--', $HostName)) {
            $startInfo.ArgumentList.Add($argument)
        }

        $process = [Diagnostics.Process]::Start($startInfo)
        try {
            $null = $process.StandardError.ReadToEndAsync()
            if (-not $process.WaitForExit(8000)) {
                $process.Kill($true)
                $process.WaitForExit()
            }
        }
        finally { $process.Dispose() }

        $candidate = [IO.File]::ReadAllText($temporary)
        if ($candidate -cmatch '\A(\S+) ([a-zA-Z0-9+/]+=*)\z') {
            $bytes = [Convert]::FromBase64String($Matches[2])
            $hash = [Convert]::ToBase64String([Security.Cryptography.SHA256]::HashData($bytes)).TrimEnd('=')
            [pscustomobject]@{ Type = $Matches[1]; Fingerprint = "SHA256:$hash"; KnownHostKey = $candidate }
        }
    }
    finally { [IO.File]::Delete($temporary) }
}

function Get-RemoteHostKeys {
    param([string]$HostName, [int]$Port, [string]$Fingerprint)

    $observed = Read-RemoteHostKey $HostName $Port
    if ($observed -and (-not $Fingerprint -or $observed.Fingerprint -ceq $Fingerprint)) { return $observed }

    # Existing pins can name a key type that the default OpenSSH handshake did not select.
    $keyScan = Get-Command ssh-keyscan.exe -CommandType Application -ErrorAction SilentlyContinue
    if (-not $keyScan) { return }
    $keys = & $keyScan.Source -T 5 -p $Port -- $HostName 2>$null
    foreach ($line in $keys) {
        if ($line -cmatch '^\S+ (\S+) ([a-zA-Z0-9+/]+=*)$') {
            $keyType = $Matches[1]
            $publicKey = $Matches[2]
            $bytes = [Convert]::FromBase64String($publicKey)
            $hash = [Convert]::ToBase64String([Security.Cryptography.SHA256]::HashData($bytes)).TrimEnd('=')
            [pscustomobject]@{ Type = $keyType; Fingerprint = "SHA256:$hash"; KnownHostKey = "$keyType $publicKey" }
        }
    }
}

function Confirm-RemoteHostKey {
    param([string]$HostName, [int]$Port)

    $keys = @(Get-RemoteHostKeys $HostName $Port)
    if (-not $keys.Count) { throw "No SSH host key was received from ${HostName}:$Port. Check the address and port." }
    $preferredTypes = @('ssh-ed25519', 'ecdsa-sha2-nistp256', 'ecdsa-sha2-nistp384', 'ecdsa-sha2-nistp521', 'ssh-rsa')
    $key = $keys | Sort-Object -Property {
        $rank = [Array]::IndexOf($preferredTypes, $_.Type)
        if ($rank -lt 0) { $preferredTypes.Count } else { $rank }
    } | Select-Object -First 1
    # The scan supplies a candidate key; the user decides whether to trust its fingerprint.
    $answer = Read-Host "Verify ${HostName}:$Port host key ($($key.Type)) $($key.Fingerprint). Type yes to trust it"
    if ($answer -ne 'yes') { throw 'The SSH host key was not approved. The profile was not saved.' }
    $key.Fingerprint
}

function Enter-RemoteSsh {
    [CmdletBinding()]
    param([Parameter(Mandatory, Position = 0)][ValidatePattern('\A[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}\z')][string]$Name)

    $profile = Read-RemoteProfile $Name
    if ($profile.Protocol -ne 'Ssh') { throw "'$Name' is a legacy FTP profile. Register it as an SSH profile with Set-RemoteProfile." }
    $ssh = (Get-Command ssh.exe -CommandType Application -ErrorAction Stop).Source
    $key = Get-RemoteHostKeys $profile.HostName $profile.Port $profile.SshFingerprint |
        Where-Object { $_.Fingerprint -ceq $profile.SshFingerprint } | Select-Object -First 1
    if (-not $key) {
        throw "Could not verify the SSH host key for $($profile.HostName):$($profile.Port). Check the address and the saved fingerprint."
    }
    $knownHostName = if ($profile.Port -eq 22) { $profile.HostName } else { "[$($profile.HostName)]:$($profile.Port)" }
    $knownHosts = Join-Path $script:DataDirectory "known-host-$([Guid]::NewGuid().ToString('n')).tmp"

    $startInfo = [Diagnostics.ProcessStartInfo]::new($ssh)
    $startInfo.UseShellExecute = $false
    $secret = if ($profile.IdentityFile) { $profile.ProtectedKeyPassphrase } else { $profile.ProtectedPassword }
    if ($secret) {
        $askPass = Join-Path $PSScriptRoot 'PowerRemote.AskPass.exe'
        if (-not [IO.File]::Exists($askPass)) { throw 'PowerRemote.AskPass.exe is missing from the module folder.' }
        $startInfo.Environment['SSH_ASKPASS'] = $askPass
        $startInfo.Environment['SSH_ASKPASS_REQUIRE'] = 'force'
        $null = $startInfo.Environment.Remove('SSH_ASKPASS_PROMPT')
        $startInfo.Environment['POWERREMOTE_ASKPASS_DPAPI'] = $secret
        $startInfo.Environment['POWERREMOTE_ASKPASS_KEY'] = if ($profile.IdentityFile) { '1' } else { '0' }
    }
    $authArguments = if ($profile.IdentityFile) {
        '-o', 'PreferredAuthentications=publickey', '-o', 'IdentitiesOnly=yes', '-o', 'IdentityAgent=none', '-i', $profile.IdentityFile
    }
    else { '-o', 'PreferredAuthentications=password' }
    $knownHostsOption = 'UserKnownHostsFile="{0}"' -f $knownHosts.Replace('\', '/')
    foreach ($argument in @('-F', 'none', '-o', $knownHostsOption, '-o', 'GlobalKnownHostsFile=none',
            '-o', 'StrictHostKeyChecking=yes', '-o', 'CheckHostIP=no', '-o', 'UpdateHostKeys=no',
            '-o', 'KbdInteractiveAuthentication=no', '-o', $(if ($secret) { 'BatchMode=no' } else { 'BatchMode=yes' }),
            '-o', 'NumberOfPasswordPrompts=1', '-o', 'ClearAllForwardings=yes',
            '-p', [string]$profile.Port, '-l', $profile.UserName) + $authArguments + @('--', $profile.HostName)) {
        $startInfo.ArgumentList.Add($argument)
    }

    try {
        [IO.File]::WriteAllText($knownHosts, "$knownHostName $($key.KnownHostKey)`n")
        $process = [Diagnostics.Process]::Start($startInfo)
        try {
            $process.WaitForExit()
            if ($process.ExitCode -ne 0) { throw "SSH exited with code $($process.ExitCode) for '$Name'." }
        }
        finally { $process.Dispose() }
    }
    finally { [IO.File]::Delete($knownHosts) }
}

Export-ModuleMember -Function Set-RemoteProfile, Get-RemoteProfile, Remove-RemoteProfile, Enter-RemoteSsh
