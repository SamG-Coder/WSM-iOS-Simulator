// iOSSimulator.exe — Native Win32 direct-to-Simulator launcher + System Tray controller.
// Double-click launches iOS Simulator directly onto Windows (no WebView2 window) and sits
// quietly in the system tray for instant device switching, sleep/resume, and tuning.
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <shellapi.h>

#include <filesystem>
#include <string>
#include <thread>

#pragma comment(lib, "ws2_32.lib")
#pragma comment(lib, "shell32.lib")

namespace fs = std::filesystem;

namespace {

constexpr UINT WM_TRAY = WM_APP + 1;
constexpr UINT ID_TRAY_OPEN = 1001;
constexpr UINT ID_TRAY_OPTIMIZE = 1002;
constexpr UINT ID_TRAY_MANAGER = 1003;
constexpr UINT ID_TRAY_SLEEP = 1004;
constexpr UINT ID_TRAY_SHUTDOWN_ALL = 1005;
constexpr UINT ID_TRAY_QUIT = 1006;

fs::path g_bin_dir;
NOTIFYICONDATAW g_nid{};

std::string http_call(const char* method, const char* path, const std::string& body = {}, DWORD timeout_ms = 2000) {
    SOCKET s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (s == INVALID_SOCKET) return {};
    setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, reinterpret_cast<const char*>(&timeout_ms), sizeof(timeout_ms));
    setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, reinterpret_cast<const char*>(&timeout_ms), sizeof(timeout_ms));
    sockaddr_in addr{};
    addr.sin_family = AF_INET;
    addr.sin_port = htons(17421);
    inet_pton(AF_INET, "127.0.0.1", &addr.sin_addr);
    if (connect(s, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) != 0) {
        closesocket(s);
        return {};
    }
    std::string req = std::string(method) + " " + path +
                      " HTTP/1.1\r\nHost: 127.0.0.1:17421\r\nContent-Length: " +
                      std::to_string(body.size()) + "\r\nConnection: close\r\n\r\n" + body;
    send(s, req.data(), static_cast<int>(req.size()), 0);
    std::string resp;
    char buf[2048];
    int n = 0;
    while ((n = recv(s, buf, sizeof(buf), 0)) > 0) resp.append(buf, n);
    closesocket(s);
    return resp;
}

bool ensure_wsmd() {
    if (!http_call("GET", "/api/health", "", 800).empty()) return true;
    fs::path wsmd = g_bin_dir / L"wsmd.exe";
    if (!fs::exists(wsmd)) return false;
    STARTUPINFOW si{};
    si.cb = sizeof(si);
    si.dwFlags = STARTF_USESHOWWINDOW;
    si.wShowWindow = SW_HIDE;
    PROCESS_INFORMATION pi{};
    std::wstring cmd = L"\"" + wsmd.wstring() + L"\"";
    if (CreateProcessW(nullptr, cmd.data(), nullptr, nullptr, FALSE, CREATE_NO_WINDOW,
                       nullptr, g_bin_dir.c_str(), &si, &pi)) {
        CloseHandle(pi.hThread);
        CloseHandle(pi.hProcess);
    }
    for (int i = 0; i < 40; ++i) {
        Sleep(150);
        if (!http_call("GET", "/api/health", "", 800).empty()) return true;
    }
    return false;
}

void focus_simulator_window_on_windows() {
    EnumWindows([](HWND h, LPARAM) -> BOOL {
        if (!IsWindowVisible(h)) return TRUE;
        wchar_t title[256]{};
        GetWindowTextW(h, title, 256);
        std::wstring t(title);
        if (t.find(L"Simulator") != std::wstring::npos || t.find(L"iPhone") != std::wstring::npos || t.find(L"iPad") != std::wstring::npos) {
            if (t != L"WSM" && t != L"iOS Simulator") {
                ShowWindow(h, SW_RESTORE);
                SetForegroundWindow(h);
                return FALSE;
            }
        }
        return TRUE;
    }, 0);
}

void launch_simulator_async() {
    std::thread([] {
        if (!ensure_wsmd()) return;
        http_call("POST", "/api/simulator/launch", "", 15000);
        Sleep(300);
        focus_simulator_window_on_windows();
    }).detach();
}

fs::path find_bin_dir(const fs::path& exe_dir) {
    if (fs::exists(exe_dir / L"wsmd.exe")) return exe_dir;
    if (fs::exists(exe_dir / L"bin" / L"wsmd.exe")) return exe_dir / L"bin";
    return exe_dir;
}

void show_tray_menu(HWND hwnd) {
    HMENU menu = CreatePopupMenu();
    AppendMenuW(menu, MF_STRING, ID_TRAY_OPEN, L"Open / Focus iOS Simulator");
    AppendMenuW(menu, MF_STRING, ID_TRAY_OPTIMIZE, L"Optimize Simulator Now");
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(menu, MF_STRING, ID_TRAY_MANAGER, L"Open Device Manager...");
    AppendMenuW(menu, MF_STRING, ID_TRAY_SHUTDOWN_ALL, L"Shut Down Simulated Devices");
    AppendMenuW(menu, MF_STRING, ID_TRAY_SLEEP, L"Sleep Runtime (0% CPU, ~1s resume)");
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(menu, MF_STRING, ID_TRAY_QUIT, L"Shut Down Runtime && Quit");
    SetMenuDefaultItem(menu, ID_TRAY_OPEN, FALSE);

    POINT pt{};
    GetCursorPos(&pt);
    SetForegroundWindow(hwnd);
    TrackPopupMenu(menu, TPM_RIGHTBUTTON | TPM_BOTTOMALIGN, pt.x, pt.y, 0, hwnd, nullptr);
    DestroyMenu(menu);
}

LRESULT CALLBACK tray_wnd_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    if (msg == WM_TRAY) {
        if (lp == WM_LBUTTONDBLCLK || lp == WM_LBUTTONUP) {
            launch_simulator_async();
        } else if (lp == WM_RBUTTONUP || lp == WM_CONTEXTMENU) {
            show_tray_menu(hwnd);
        }
        return 0;
    }
    if (msg == WM_COMMAND) {
        switch (LOWORD(wp)) {
            case ID_TRAY_OPEN:
                launch_simulator_async();
                break;
            case ID_TRAY_OPTIMIZE:
                std::thread([] { http_call("POST", "/api/simulator/tune", "", 5000); }).detach();
                break;
            case ID_TRAY_MANAGER: {
                fs::path mgr = g_bin_dir / L"WsmManager.exe";
                if (fs::exists(mgr)) ShellExecuteW(nullptr, L"open", mgr.c_str(), nullptr, g_bin_dir.c_str(), SW_SHOWNORMAL);
                break;
            }
            case ID_TRAY_SHUTDOWN_ALL:
                std::thread([] { http_call("POST", "/api/simulator/shutdown", "all", 15000); }).detach();
                break;
            case ID_TRAY_SLEEP:
                std::thread([] { http_call("POST", "/api/vm/sleep", "", 10000); }).detach();
                break;
            case ID_TRAY_QUIT:
                std::thread([hwnd] {
                    http_call("POST", "/api/vm/stop", "", 30000);
                    PostMessageW(hwnd, WM_CLOSE, 0, 0);
                }).detach();
                break;
        }
        return 0;
    }
    if (msg == WM_DESTROY) {
        Shell_NotifyIconW(NIM_DELETE, &g_nid);
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

} // namespace

int WINAPI wWinMain(HINSTANCE hinst, HINSTANCE, PWSTR cmdline, int) {
    WSADATA wsa{};
    WSAStartup(MAKEWORD(2, 2), &wsa);

    wchar_t exe_buf[MAX_PATH]{};
    GetModuleFileNameW(nullptr, exe_buf, MAX_PATH);
    g_bin_dir = find_bin_dir(fs::path(exe_buf).parent_path());

    const std::wstring args = cmdline ? cmdline : L"";
    if (args.find(L"--manager") != std::wstring::npos) {
        ensure_wsmd();
        fs::path mgr = g_bin_dir / L"WsmManager.exe";
        if (fs::exists(mgr)) ShellExecuteW(nullptr, L"open", mgr.c_str(), nullptr, g_bin_dir.c_str(), SW_SHOWNORMAL);
        WSACleanup();
        return 0;
    }

    // Single-instance check: if already running in tray, just wake/focus iOS Simulator!
    HANDLE mutex = CreateMutexW(nullptr, TRUE, L"Local\\WSM_iOSSimulator_NativeTray");
    if (GetLastError() == ERROR_ALREADY_EXISTS) {
        if (ensure_wsmd()) {
            http_call("POST", "/api/simulator/launch", "", 15000);
            Sleep(250);
            focus_simulator_window_on_windows();
        }
        if (mutex) CloseHandle(mutex);
        WSACleanup();
        return 0;
    }

    WNDCLASSW wc{};
    wc.lpfnWndProc = tray_wnd_proc;
    wc.hInstance = hinst;
    wc.lpszClassName = L"WsmIOSSimulatorTray";
    RegisterClassW(&wc);

    HWND hwnd = CreateWindowExW(0, wc.lpszClassName, L"iOS Simulator", 0, 0, 0, 0, 0, HWND_MESSAGE, nullptr, hinst, nullptr);
    g_nid.cbSize = sizeof(g_nid);
    g_nid.hWnd = hwnd;
    g_nid.uID = 1;
    g_nid.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
    g_nid.uCallbackMessage = WM_TRAY;
    g_nid.hIcon = ExtractIconW(hinst, exe_buf, 0);
    if (!g_nid.hIcon) g_nid.hIcon = LoadIconW(nullptr, IDI_APPLICATION);
    wcscpy_s(g_nid.szTip, L"iOS Simulator (Click to Focus, Right-Click for Menu)");
    Shell_NotifyIconW(NIM_ADD, &g_nid);

    // Immediately launch/focus the iOS Simulator window directly on Windows!
    launch_simulator_async();

    MSG msg{};
    while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }

    if (mutex) CloseHandle(mutex);
    WSACleanup();
    return 0;
}
