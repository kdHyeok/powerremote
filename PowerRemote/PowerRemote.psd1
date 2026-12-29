@{
    RootModule = 'PowerRemote.psm1'
    ModuleVersion = '2.0.0'
    GUID = '594393e7-fd1a-4e1d-88d2-bbe5bbec4dc1'
    Description = 'Connect to saved SSH hosts by alias in PowerShell 7 on Windows.'
    PowerShellVersion = '7.4'
    CompatiblePSEditions = @('Core')
    FunctionsToExport = @('Set-RemoteProfile', 'Get-RemoteProfile', 'Remove-RemoteProfile', 'Enter-RemoteSsh')
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
