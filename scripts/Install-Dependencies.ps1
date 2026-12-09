# installs the exact versions the manifest requires; a newer release of a dependency would not satisfy its pin
param([string[]]$Extra = @())
$ErrorActionPreference = 'Stop'
$manifest = Import-PowerShellDataFile (Join-Path $PSScriptRoot '../CrossroadsIntegration/CrossroadsIntegration.psd1')
foreach ($module in $manifest.RequiredModules) {
  Install-Module $module.ModuleName -RequiredVersion $module.RequiredVersion -Scope CurrentUser -Force -SkipPublisherCheck
}
if ($Extra) { Install-Module $Extra -Scope CurrentUser -Force -SkipPublisherCheck }
