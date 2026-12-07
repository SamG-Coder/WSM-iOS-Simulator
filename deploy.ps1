param([string]$Target = "D:\IOSSimulator\WSM-App")
$ErrorActionPreference = 'Stop'
$src = $PSScriptRoot
$bin = Join-Path $src 'build\native\bin\Release'

foreach ($exe in 'wsm.exe', 'wsmd.exe', 'WsmManager.exe') {
    Copy-Item (Join-Path $bin $exe) (Join-Path $Target "bin\$exe") -Force
}
$oldLauncher = Join-Path $Target 'bin\wsmlaunch.exe'
if (Test-Path $oldLauncher) { Remove-Item $oldLauncher -Force }

Copy-Item (Join-Path $src 'src\wsm-manager\*') (Join-Path $Target 'ui\') -Force
Copy-Item (Join-Path $src 'src\wsm-guest\agent\*') (Join-Path $Target 'src\wsm-guest\agent\') -Force
Copy-Item (Join-Path $src 'src\wsm-guest\provision\*') (Join-Path $Target 'src\wsm-guest\provision\') -Force
$oldIcons = Join-Path $Target 'src\wsm-guest\agent\wsm-system-icons.sh'
if (Test-Path $oldIcons) { Remove-Item $oldIcons -Force }

Write-Host "Deployed stripped & optimized iOS Simulator Edition to $Target"
