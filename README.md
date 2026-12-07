# WSM — iOS Simulator Edition

> **Forked from [mxhm11cr/WSM](https://github.com/mxhm11cr/WSM)** — Windows Subsystem for macOS.  
> This fork strips out everything unrelated to **iOS Simulator** and aggressively optimizes the Windows host compositor, VNC frame pipeline, QEMU/WHPX runtime, macOS guest, and iOS Simulator daemons for running **iOS Simulator on Windows**.

---

## What Changed vs. Upstream (`mxhm11cr/WSM`)

### Stripped (iOS Simulator–Only)
- Removed ARM64 / TCG emulation (`src/wsm-arm64`) — hardware x64 WHPX only
- Removed GitHub auto-updater (`updater.hpp`/`.cpp`) and background polling thread
- Removed physical USB passthrough (`usb_passthrough.hpp`, `/api/usb/*`)
- Removed Windows Explorer `.dmg`/`.pkg`/`.app` shell associations, Start Menu `.lnk` generators (`shell_integration`), and `wsmlaunch.exe`
- Removed 38 built-in System Apps modal and `wsm-system-icons.sh` extractor
- Replaced generic Mac Apps UI with a dedicated **iOS Simulator Manager** (`src/wsm-manager/index.html`, `app.js`) + `wsm sim` CLI (`launch`, `devices`, `shutdown`, `erase`, `openurl`, `tune`)

### Host & Rendering Optimizations
- **Compiler:** MSVC `/O2 /Oi /Ot /GL /arch:AVX2` + `/LTCG` in Release (`CMakeLists.txt`)
- **Zero-Allocation Dirty-Row Streaming (`window_streamer.cpp`):** Persistent per-window scratch buffers (0 heap allocations per frame), dirty-row-only VNC copy/alpha-fill/diff, AVX2-vectorizable 32-bit alpha fill, pipelined VNC `FramebufferUpdateRequest`, and throttled debug snapshots
- **Cached Integer Corner LUT (`window_pixels.hpp`):** Eliminates per-frame `std::sqrt()` and floating-point math, bounded to dirty rows `[row_begin, row_end)` so partial updates never double-blend corners
- **1-Frame DXGI GPU Latency Cap (`compositor.cpp`):** `IDXGIDevice1::SetMaximumFrameLatency(1)`
- **Process & Thread Priorities:** `ABOVE_NORMAL_PRIORITY_CLASS` on `wsmd.exe` and `qemu-system-x86_64.exe`, `THREAD_PRIORITY_HIGHEST` on `input_loop()`, `THREAD_PRIORITY_ABOVE_NORMAL` on `vnc_loop()` and `capture_loop()`

### QEMU / Guest / Simulator Optimizations
- **QEMU Profile (`runtime_host.cpp`):** Default `12 vCPUs / 14 GB RAM`, `virtio-blk`, `l2-cache-size=64M`, `cache.no-flush=on`, `discard=unmap`, `1280×1024` display, and `+avx2,+fma,+bmi1,+bmi2,+f16c,+movbe`
- **macOS Guest (`wsm-trim.sh` v11):** Disables 150+ non-Simulator macOS services (App Store, iCloud/CloudKit, Contacts, QuickLook, Calendar, AirPlay, CoreDuet, Symptoms, Location, Time Machine, motion/transparency)
- **iOS Simulator (`wsm-sim-tune.sh` v3):** Forces Metal 3 GPU rendering (`FramebufferRendererHint = 1`, `MetalPreferDiscreteGPU = true`), disables bezel chrome & Liquid Glass blurs, and persistently disables 65+ profiled iOS background daemons (`PosterBoard`, `chronod`, `Spotlight`, `swcd`, `icloudmailagent`, `ScreenTimeAgent`, `mlhostd`, etc.)
- **Native Win32 Launcher (`iOSSimulator.exe`):** Zero-console single-click launcher that opens the iPhone Simulator directly onto Windows and sits in the System Tray (with quick Focus, Optimize, Sleep, Device Manager, and Quit actions)
- **Automated Minimal Xcode + iOS Runtime Bootstrap (`scripts/bootstrap-ios-simulator.ps1`, `src/wsm-guest/agent/wsm-install-simulator.sh`):** Downloads Universal `x86_64` Xcode via `xcodes --experimental-unxip --no-superuser --empty-trash`, strips ~10–15 GB of watchOS/tvOS/visionOS/DriverKit/Docs/Instruments, and downloads **only** the iOS Simulator runtime

---

## Building from Source

### Prerequisites
- Windows 10 (21H2+) or Windows 11 x64 with **Windows Hypervisor Platform** enabled (`dism /online /enable-feature /featurename:HypervisorPlatform /all /norestart` + reboot)
- Vulkan-capable GPU (tested on NVIDIA GeForce RTX 5080 + AMD Ryzen 7 9800X3D)
- Visual Studio 2022/2026 (C++20 MSVC toolset) + CMake 3.25+

### Build
```powershell
# 1. Extract pinned Microsoft.Web.WebView2 SDK (1.0.4370.26) into third_party/webview2
# 2. Configure & build Release (AVX2 + LTCG)
cmake -S . -B build/native -A x64
cmake --build build/native --config Release --parallel

# 3. Run headless tests
ctest --test-dir build/native -C Release --output-on-failure -R "^(wsm_app_sync_tests|wsm_child_process_tests|wsm_qmp_input_tests|wsm_qmp_inheritance_tests|wsm_runtime_storage_tests)$"
```

### Package & Bootstrap
```powershell
# Deploy binaries + create Desktop/Start Menu 'iOS Simulator' shortcuts (requires WSM runtime assets: QEMU + reims-ctl + prebuilt kexts)
powershell -ExecutionPolicy Bypass -File .\package-ios-simulator.ps1

# Provision macOS + install minimal Xcode & iOS Simulator runtime
powershell -ExecutionPolicy Bypass -File .\scripts\bootstrap-ios-simulator.ps1
```

---

## License & Attribution

This project is a derivative work of **[mxhm11cr/WSM](https://github.com/mxhm11cr/WSM)**, licensed under the **Apache License 2.0** (see [LICENSE](LICENSE), [NOTICE](NOTICE), and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)).  
macOS, Xcode, and iOS Simulator are trademarks of Apple Inc.; Windows is a trademark of Microsoft Corporation.
