# Reconstruit les index de TCM sans interface, pour le Planificateur de tâches.
param(
    [string]$DataRoot = '\\10.220.32.4\tftp\TelConfigManager',
    [switch]$Forcer
)
$options = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'TCM.ps1'), '-IndexSeul', '-DataRoot', $DataRoot)
if ($Forcer) { $options += '-Forcer' }
& (Join-Path $PSHOME 'powershell.exe') @options
exit $LASTEXITCODE
