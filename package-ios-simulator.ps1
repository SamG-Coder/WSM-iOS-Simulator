<#
.SYNOPSIS
  Deploys the stripped, AVX2+LTCG optimized iOS Simulator application into D:\IOSSimulator\WSM-App,
  places the one-click iOSSimulator.exe at the app root, and creates Desktop + Start Menu shortcuts.
#>
param(
    [string]$Target = "D:\IOSSimulator\WSM-App",
    [switch]$CreateShortcuts = $true
)
$ErrorActionPreference = 'Stop'
$src = $PSScriptRoot
$bin = Join-Path $src 'build\native\bin\Release'

foreach ($exe in 'wsm.exe', 'wsmd.exe', 'WsmManager.exe') {
    $dest = Join-Path $Target "bin\$exe"
    try {
        Copy-Item (Join-Path $bin $exe) $dest -Force
    } catch {
        Write-Warning "Skipping locked binary $exe (stop wsmd/WsmManager first to update it)"
    }
}
Copy-Item (Join-Path $bin 'iOSSimulator.exe') (Join-Path $Target 'iOSSimulator.exe') -Force
Copy-Item (Join-Path $src 'src\wsm-manager\*') (Join-Path $Target 'ui\') -Force
Copy-Item (Join-Path $src 'src\wsm-guest\agent\*') (Join-Path $Target 'src\wsm-guest\agent\') -Force
Copy-Item (Join-Path $src 'src\wsm-guest\provision\*') (Join-Path $Target 'src\wsm-guest\provision\') -Force

if ($CreateShortcuts) {
    $ws = New-Object -ComObject WScript.Shell
    $launcher = Join-Path $Target 'iOSSimulator.exe'
    $desktop = [Environment]::GetFolderPath('Desktop')
    $programs = [Environment]::GetFolderPath('Programs')
    foreach ($dir in @($desktop, $programs)) {
        $lnk = $ws.CreateShortcut((Join-Path $dir 'iOS Simulator.lnk'))
        $lnk.TargetPath = $launcher
        $lnk.WorkingDirectory = $Target
        $lnk.IconLocation = "$launcher,0"
        $lnk.Description = 'iOS Simulator on Windows (Optimized WSM Edition)'
        $lnk.Save()
    }
    Write-Host "Created 'iOS Simulator' shortcuts on Desktop and Start Menu." -ForegroundColor Green
}
Write-Host "Packaged iOS Simulator app at $Target\iOSSimulator.exe" -ForegroundColor Cyan
