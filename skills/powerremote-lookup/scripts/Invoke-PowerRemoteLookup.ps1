#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('\A[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}\z')][string]$Name,
    [ValidateSet('Connect', 'List', 'Find', 'Read', 'Search', 'Run')][string]$Operation = 'Connect',
    [ValidatePattern('\A/[^\p{Cc}]*\z')][ValidateLength(1, 4096)][string]$Path,
    [ValidatePattern('\A[^\p{Cc}]+\z')][ValidateLength(1, 1024)][string]$Query,
    [ValidateRange(1, 200)][int]$Limit = 50,
    [ValidateRange(10, 120)][int]$TimeoutSeconds = 30,
    [string[]]$Command
)

$ErrorActionPreference = 'Stop'
if ($Operation -in 'List', 'Find', 'Read', 'Search' -and -not $Path) { throw '-Path must name an absolute path on the server.' }
if ($Operation -in 'Find', 'Search' -and -not $Query) { throw '-Query is required for Find and Search.' }
if ($Operation -eq 'Run') {
    if (-not $Command -or $Command.Where({ [string]::IsNullOrWhiteSpace($_) -or $_.Contains([char]0) }).Count) {
        throw '-Operation Run requires non-empty shell commands without NUL characters.'
    }
} elseif ($PSBoundParameters.ContainsKey('Command')) { throw '-Command requires -Operation Run.' }

function ConvertTo-ShellLiteral([string]$Value) {
    "'" + $Value.Replace("'", "'\''") + "'"
}

$pathArgument = ConvertTo-ShellLiteral $Path
$queryArgument = ConvertTo-ShellLiteral $Query
$directoryCheck = 'test -d {0} || {{ printf "%s\n" "Directory not found."; exit 2; }}' -f $pathArgument
$fileCheck = 'test -f {0} || {{ printf "%s\n" "Regular file not found."; exit 2; }}' -f $pathArgument
$lookup = switch ($Operation) {
    Connect { 'printf "%s\n" connected' }
    List { "$directoryCheck; find -P $pathArgument -mindepth 1 -maxdepth 1 -print" }
    Find { "$directoryCheck; find -P $pathArgument -mindepth 1 -maxdepth 3 -type f -name $queryArgument -print" }
    Read { "$fileCheck; head -c 32768 -- $pathArgument" }
    Search {
        "$fileCheck; head -c 1048576 -- $pathArgument | grep -a -n -F -m $Limit -- $queryArgument; " +
            'statuses=("${PIPESTATUS[@]}"); [[ ${statuses[0]} == 0 || ${statuses[0]} == 141 ]] && [[ ${statuses[1]} -le 1 ]]'
    }
}

$frame = [Guid]::NewGuid().ToString('N')
if ($Operation -eq 'Run') {
    $steps = for ($index = 0; $index -lt $Command.Count; $index++) {
        $number = $index + 1
        $shellCommand = ConvertTo-ShellLiteral $Command[$index]
        @"
printf '%s %s\n' '$frame-begin' '$number'
eval $shellCommand </dev/null
printf '\n%s %s %s\n' '$frame-end' '$number' "`$?"
"@
    }
    # Drain capped output so later commands still run in the same Bash shell.
    $batch = $steps -join "`n"
    $remote = @"
{
$batch
} 2>&1 | LC_ALL=C awk -v frame='$frame' -v limit=$Limit '
function emit(line, size) {
  size = length(line) + 1
  if (!truncated && count < limit && bytes + size <= 32768) {
    print line
    count++
    bytes += size
  } else {
    truncated = 1
  }
}
`$1 == frame "-begin" && NF == 2 {
  active = 1
  pending = count = bytes = truncated = 0
  print
  next
}
`$1 == frame "-end" && NF == 3 && active {
  if (pending && previous != "") emit(previous)
  print `$0, truncated
  active = 0
  next
}
active {
  if (pending) emit(previous)
  previous = `$0
  pending = 1
}'
"@
} else {
    # Keep diagnostics inside the frame and preserve lookup failures when output is capped.
    $remote = @"
printf '%s\n' '$frame-begin'
( $lookup ) 2>&1 | head -n $Limit | head -c 32768
status=`${PIPESTATUS[0]}
if [[ `$status == 141 ]]; then status=0; fi
printf '\n%s %s\n' '$frame-end' "`$status"
"@
}
# The outer login shell receives one Bash invocation and an explicit exit.
$inputText = "bash -c $(ConvertTo-ShellLiteral ($remote.Replace("`r", '')))`nexit`n"

$pwsh = Get-Command pwsh.exe -CommandType Application | Select-Object -First 1
$start = [Diagnostics.ProcessStartInfo]::new($pwsh.Source)
$start.UseShellExecute = $false
$start.RedirectStandardInput = $start.RedirectStandardOutput = $start.RedirectStandardError = $true
$utf8 = [Text.UTF8Encoding]::new($false)
$start.StandardInputEncoding = $start.StandardOutputEncoding = $start.StandardErrorEncoding = $utf8
foreach ($arg in @('-NoLogo', '-NoProfile', '-NonInteractive', '-Command', "Enter-RemoteSsh '$Name' -ErrorAction Stop")) {
    $start.ArgumentList.Add($arg)
}

$process = [Diagnostics.Process]::Start($start)
try {
    $output = $process.StandardOutput.ReadToEndAsync()
    $errors = $process.StandardError.ReadToEndAsync()
    try {
        $process.StandardInput.Write($inputText)
        $process.StandardInput.Close()
    }
    catch [IO.IOException] {
        # An early login failure may close stdin before the lookup is sent.
    }
    if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
        $process.Kill($true)
        $process.WaitForExit()
        throw "SSH lookup timed out for '$Name'."
    }
    $response = $output.GetAwaiter().GetResult()
    $diagnostics = $errors.GetAwaiter().GetResult()
    if ($Operation -eq 'Run') {
        $steps = [regex]::Matches($response, "(?ms)^$frame-begin (?<number>\d+)\r?\n(?<body>.*?)^$frame-end \k<number> (?<status>\d+) (?<truncated>[01])\r?$")
    } else {
        $steps = [regex]::Matches($response, "(?ms)^$frame-begin\r?\n(?<body>.*?)\r?\n$frame-end (?<status>\d+)\r?$")
    }
    if (-not $steps.Count -or $process.ExitCode -ne 0) {
        $hint = if ($diagnostics -match 'Could not verify the SSH host key') { '호스트 키 확인 실패' }
            elseif ($diagnostics -match 'Permission denied') { '저장 인증 실패' }
            elseif ($diagnostics -match 'does not exist|is not recognized') { '별칭 또는 PowerRemote 모듈 확인 필요' }
            else { '조회 응답을 받지 못했습니다.' }
        throw "SSH 조회 실패 ($Name). $hint"
    }
    if ($Operation -eq 'Run') {
        $commands = for ($index = 0; $index -lt $steps.Count; $index++) {
            $step = $steps[$index]
            if ([int]$step.Groups['number'].Value -ne ($index + 1)) { throw 'SSH 명령 응답 순서를 확인할 수 없습니다.' }
            $body = $step.Groups['body'].Value -replace '\x1b\[[0-?]*[ -/]*[@-~]', '' -replace '[\p{Cc}\p{Cf}-[\t\r\n]]', ''
            [pscustomobject]@{
                Index = $index + 1
                ExitCode = [int]$step.Groups['status'].Value
                Output = $body.TrimEnd("`r", "`n")
                Truncated = $step.Groups['truncated'].Value -eq '1'
            }
        }
        [pscustomobject]@{
            Name = $Name
            Operation = $Operation
            Completed = $steps.Count -eq $Command.Count
            RequestedCount = $Command.Count
            Results = @($commands)
        }
        return
    }
    $result = $steps[0]
    $body = $result.Groups['body'].Value -replace '\x1b\[[0-?]*[ -/]*[@-~]', '' -replace '[\p{Cc}\p{Cf}-[\t\r\n]]', ''
    if ($result.Groups['status'].Value -ne '0') {
        throw "서버 조회 실패 ($Name, $Operation). $($body.TrimEnd())"
    }
    [pscustomobject]@{
        Name = $Name
        Operation = $Operation
        Path = $Path
        Output = $body.TrimEnd("`r", "`n")
    }
}
finally { $process.Dispose() }
