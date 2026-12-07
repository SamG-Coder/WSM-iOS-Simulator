<#
.SYNOPSIS
  End-to-end bootstrap for iOS Simulator on Windows (WSM iOS Simulator Edition).
  - Verifies WHPX + Vulkan
  - Starts wsmd daemon
  - Provisions minimal macOS runtime on D: (if not yet installed)
  - Configures 8 vCPUs / 12 GB RAM for Simulator
  - Installs & strips Xcode to iOS Simulator-only + downloads ONLY the iOS Simulator runtime
  - Launches iOS Simulator on Windows

.PARAMETER XcodeXip
  Optional Windows path to a downloaded Xcode .xip file (e.g. D:\Downloads\Xcode_16.xip).
#>
param(
    [string]$XcodeXip = "",
    [int]$Cpus = 8,
    [int]$MemoryMiB = 12288,
    [string]$AppDir = "D:\IOSSimulator\WSM-App"
)

$ErrorActionPreference = 'Stop'
$base = "http://127.0.0.1:17421"
$bin  = Join-Path $AppDir "bin"

Write-Host "[1/5] Checking WHPX & Vulkan..." -ForegroundColor Cyan
& (Join-Path $bin "wsm.exe") doctor | Out-Null
if ($LASTEXITCODE -ne 0) {
    throw "Host readiness check failed. Enable Windows Hypervisor Platform and reboot first."
}

Write-Host "[2/5] Ensuring wsmd daemon is running..." -ForegroundColor Cyan
$alive = $false
try { $null = Invoke-RestMethod "$base/api/health" -TimeoutSec 2; $alive = $true } catch {}
if (-not $alive) {
    Start-Process -FilePath (Join-Path $bin "wsmd.exe") -WorkingDirectory $bin -WindowStyle Hidden
    for ($i = 0; $i -lt 20; $i++) {
        Start-Sleep -Milliseconds 500
        try { $null = Invoke-RestMethod "$base/api/health" -TimeoutSec 2; $alive = $true; break } catch {}
    }
}
if (-not $alive) { throw "wsmd did not start on $base" }

Write-Host "[3/5] Checking macOS runtime provisioning..." -ForegroundColor Cyan
$st = Invoke-RestMethod "$base/api/vm/status"
if ($st.state -eq "not_installed") {
    $prog = Invoke-RestMethod "$base/api/setup/progress"
    if (-not $prog.busy) {
        Write-Host "Starting macOS runtime download & minimal provisioning..." -ForegroundColor Yellow
        $null = Invoke-RestMethod -Method Post -Uri "$base/api/setup/begin" -Body '{"license_accepted":true}' -ContentType 'application/json'
    }
    do {
        Start-Sleep -Seconds 10
        $prog = Invoke-RestMethod "$base/api/setup/progress"
        Write-Host ("  [{0}%] {1} - {2}" -f $prog.percent, $prog.title, $prog.detail)
    } while ($prog.busy)
    if ($prog.error) { throw "macOS provisioning failed: $($prog.error)" }
}

Write-Host "[4/5] Applying Simulator VM resources ($Cpus vCPUs, $MemoryMiB MiB RAM)..." -ForegroundColor Cyan
$null = Invoke-RestMethod -Method Post -Uri "$base/api/settings/resources" -Body "$Cpus $MemoryMiB"
$null = Invoke-RestMethod -Method Post -Uri "$base/api/vm/start"

Write-Host "Waiting for macOS runtime to become ready..." -ForegroundColor Yellow
for ($i = 0; $i -lt 120; $i++) {
    $st = Invoke-RestMethod "$base/api/vm/status"
    if ($st.state -eq "ready") { break }
    Start-Sleep -Seconds 2
}

Write-Host "[5/5] Running minimal iOS Simulator bootstrap inside macOS..." -ForegroundColor Cyan
$sshKey = Join-Path $AppDir "runtime\config\guest\id_ed25519"
$scriptLocal = Join-Path $AppDir "src\wsm-guest\agent\wsm-install-simulator.sh"
if (Test-Path $sshKey) {
    $guestXip = ""
    if ($XcodeXip -and (Test-Path $XcodeXip)) {
        $full = (Resolve-Path $XcodeXip).Path
        $drive = $full.Substring(0, 1).ToUpper()
        $rel = $full.Substring(2).Replace('\', '/')
        $guestXip = "~/Windows/$drive$rel"
    }
    $envPrefix = ""
    if (-not $guestXip) {
        Write-Host ""
        $appleId = Read-Host "Enter your Apple ID (email)"
        $secPass = Read-Host "Enter your Apple ID Password" -AsSecureString
        $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secPass)
        try { $plainPass = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr) }
        finally { [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
        $u64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($appleId))
        $p64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($plainPass))
        $envPrefix = "XCODES_USERNAME=`"`$(printf '%s' '$u64' | base64 -d)`" XCODES_PASSWORD=`"`$(printf '%s' '$p64' | base64 -d)`" "
    }
    & scp -i $sshKey -P 2222 -o StrictHostKeyChecking=no -o UserKnownHostsFile=NUL $scriptLocal "wsm@127.0.0.1:Library/Caches/WSM/wsm-install-simulator.sh"
    & ssh -tt -i $sshKey -p 2222 -o StrictHostKeyChecking=no -o UserKnownHostsFile=NUL wsm@127.0.0.1 "${envPrefix}zsh ~/Library/Caches/WSM/wsm-install-simulator.sh '$guestXip'"
} else {
    Write-Warning "SSH key not found yet at $sshKey — launch Simulator from WsmManager once provisioning completes."
}

Write-Host "Launching iOS Simulator..." -ForegroundColor Green
$null = Invoke-RestMethod -Method Post -Uri "$base/api/simulator/launch" -Body ""
