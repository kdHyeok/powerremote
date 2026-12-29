#Requires -Version 7.4
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$ModuleRoot = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'PowerShell/Modules'),
    [string]$SkillRoot = (Join-Path ($env:CODEX_HOME ?? (Join-Path ([Environment]::GetFolderPath('UserProfile')) '.codex')) 'skills')
)

$ErrorActionPreference = 'Stop'
if (-not $IsWindows) { throw 'PowerRemote requires Windows.' }
if (-not (Get-Command ssh.exe -CommandType Application -ErrorAction SilentlyContinue)) {
    throw 'Install the Windows OpenSSH Client before installing PowerRemote.'
}

$moduleSource = Join-Path $PSScriptRoot 'PowerRemote'
$skillSource = Join-Path $PSScriptRoot 'skills/powerremote-lookup'
$manifest = Test-ModuleManifest -Path (Join-Path $moduleSource 'PowerRemote.psd1')
$moduleTarget = Join-Path $ModuleRoot "PowerRemote/$($manifest.Version)"
$skillTarget = Join-Path $SkillRoot 'powerremote-lookup'
$parts = @(
    @{ Source = $moduleSource; Target = $moduleTarget; Files = @('PowerRemote.psd1', 'PowerRemote.psm1', 'PowerRemote.AskPass.exe') }
    @{ Source = $skillSource; Target = $skillTarget; Files = @('SKILL.md', 'references/guide.md', 'scripts/Invoke-PowerRemoteLookup.ps1') }
)

$files = foreach ($part in $parts) {
    foreach ($file in $part.Files) {
        $sourcePath = Join-Path $part.Source $file
        $targetPath = Join-Path $part.Target $file
        $sourceHash = (Get-FileHash -LiteralPath $sourcePath).Hash
        if (Test-Path -LiteralPath $targetPath) {
            if ($sourceHash -cne (Get-FileHash -LiteralPath $targetPath).Hash) {
                throw "An installed file differs from the distribution: $targetPath. Back up the existing copy before reinstalling."
            }
        } else {
            @{ Source = $sourcePath; Target = $targetPath }
        }
    }
}

foreach ($file in $files) {
    if ($PSCmdlet.ShouldProcess($file.Target, 'Install PowerRemote file')) {
        $null = [IO.Directory]::CreateDirectory((Split-Path -Parent $file.Target))
        [IO.File]::Copy($file.Source, $file.Target, $false)
    }
}

if (-not $WhatIfPreference) {
    Write-Output "PowerRemote $($manifest.Version): $moduleTarget"
    Write-Output "Codex skill: $skillTarget"
}
