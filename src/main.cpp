#define WIN32_LEAN_AND_MEAN
#include <Windows.h>

#include <atomic>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include "ps3eye.hpp"
#include "FrameBridge.h"

namespace {
constexpr int ID_CAMERA_BASE = 1000;
constexpr int ID_START_STOP = 2000;
constexpr int ID_STATUS = 2001;
constexpr int ID_HINT = 2002;
constexpr UINT_PTR PREVIEW_TIMER_ID = 1;
constexpr UINT_PTR FPS_TIMER_ID = 2;

struct CameraEntry {
    std::shared_ptr<ps3eye::camera> camera;
    std::string port;
    bool selected = false;
    bool streaming = false;
    std::atomic<bool> running{ false };
    std::atomic<unsigned long long> frames{ 0 };
    std::thread thread;
    HWND button = nullptr;
    std::mutex frameMutex;
    std::vector<uint8_t> latestFrame;
    bool hasFrame = false;
    int bridgeSlot = -1;
};

std::vector<std::unique_ptr<CameraEntry>> g_cameras;
HWND g_startStop = nullptr;
HWND g_status = nullptr;
HWND g_hint = nullptr;
bool g_capturing = false;
ps3eye_bridge::Publisher g_frameBridge;

void CaptureLoop(CameraEntry* entry) {
    const size_t frameBytes =
        static_cast<size_t>(entry->camera->width()) *
        static_cast<size_t>(entry->camera->height()) *
        static_cast<size_t>(entry->camera->bytes_per_pixel());
    std::vector<uint8_t> frame(frameBytes);

    while (entry->running.load()) {
        if (!entry->camera->get_frame(frame.data())) {
            entry->running.store(false);
            break;
        }
        {
            std::lock_guard<std::mutex> lock(entry->frameMutex);
            entry->latestFrame = frame;
            entry->hasFrame = true;
        }
        if (entry->bridgeSlot >= 0) {
            const DWORD stride = static_cast<DWORD>(entry->camera->width() *
                entry->camera->bytes_per_pixel());
            g_frameBridge.Publish(static_cast<DWORD>(entry->bridgeSlot),
                frame.data(), static_cast<DWORD>(entry->camera->width()),
                static_cast<DWORD>(entry->camera->height()), stride);
        }
        entry->frames.fetch_add(1);
    }
}

void DrawCameraTile(const DRAWITEMSTRUCT* draw) {
    const size_t index = static_cast<size_t>(draw->CtlID - ID_CAMERA_BASE);
    if (index >= g_cameras.size()) return;
    CameraEntry& entry = *g_cameras[index];

    HDC dc = draw->hDC;
    RECT rect = draw->rcItem;
    const int width = rect.right - rect.left;
    const int height = rect.bottom - rect.top;

    HBRUSH background = CreateSolidBrush(RGB(28, 32, 38));
    FillRect(dc, &rect, background);
    DeleteObject(background);

    bool drewFrame = false;
    if (entry.streaming) {
        std::lock_guard<std::mutex> lock(entry.frameMutex);
        if (entry.hasFrame && !entry.latestFrame.empty()) {
            BITMAPINFO bitmap = {};
            bitmap.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
            bitmap.bmiHeader.biWidth = entry.camera->width();
            bitmap.bmiHeader.biHeight = -entry.camera->height();
            bitmap.bmiHeader.biPlanes = 1;
            bitmap.bmiHeader.biBitCount = static_cast<WORD>(entry.camera->bytes_per_pixel() * 8);
            bitmap.bmiHeader.biCompression = BI_RGB;

            SetStretchBltMode(dc, HALFTONE);
            StretchDIBits(dc, rect.left + 2, rect.top + 2, width - 4, height - 4,
                0, 0, entry.camera->width(), entry.camera->height(),
                entry.latestFrame.data(), &bitmap, DIB_RGB_COLORS, SRCCOPY);
            drewFrame = true;
        }
    }

    if (!drewFrame) {
        SetBkMode(dc, TRANSPARENT);
        SetTextColor(dc, RGB(225, 230, 235));
        HFONT font = static_cast<HFONT>(GetStockObject(DEFAULT_GUI_FONT));
        HFONT oldFont = static_cast<HFONT>(SelectObject(dc, font));

        std::string title = "CAMERA " + std::to_string(index + 1);
        std::string detail = entry.port.empty() ? "USB path unavailable" : entry.port;
        std::string state = entry.selected ? "SELECTED" : "Click to select";

        RECT textRect = rect;
        textRect.top += 24;
        DrawTextA(dc, title.c_str(), -1, &textRect, DT_CENTER | DT_SINGLELINE);
        textRect.top += 28;
        DrawTextA(dc, detail.c_str(), -1, &textRect, DT_CENTER | DT_SINGLELINE);
        textRect.top += 24;
        DrawTextA(dc, state.c_str(), -1, &textRect, DT_CENTER | DT_SINGLELINE);

        SelectObject(dc, oldFont);
    }
    else {
        RECT label = rect;
        label.top = label.bottom - 24;
        HBRUSH shade = CreateSolidBrush(RGB(15, 18, 22));
        FillRect(dc, &label, shade);
        DeleteObject(shade);

        SetBkMode(dc, TRANSPARENT);
        SetTextColor(dc, RGB(255, 255, 255));
        const std::string caption = "CAMERA " + std::to_string(index + 1) +
            "  |  " + entry.port;
        DrawTextA(dc, caption.c_str(), -1, &label,
            DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);
    }

    const COLORREF borderColor = entry.selected ? RGB(40, 170, 95) : RGB(105, 112, 120);
    HPEN pen = CreatePen(PS_SOLID, entry.selected ? 3 : 1, borderColor);
    HGDIOBJ oldPen = SelectObject(dc, pen);
    HGDIOBJ oldBrush = SelectObject(dc, GetStockObject(HOLLOW_BRUSH));
    Rectangle(dc, rect.left, rect.top, rect.right, rect.bottom);
    SelectObject(dc, oldBrush);
    SelectObject(dc, oldPen);
    DeleteObject(pen);
}

void UpdateCameraButtons() {
    int selected = 0;
    for (const auto& entry : g_cameras) {
        if (entry->selected) ++selected;
        if (entry->button) InvalidateRect(entry->button, nullptr, TRUE);
    }

    if (g_hint) {
        const std::string hint = std::to_string(selected) +
            " of 2 cameras selected. Select exactly two cameras.";
        SetWindowTextA(g_hint, hint.c_str());
    }
    if (g_startStop) {
        SetWindowTextW(g_startStop, g_capturing ? L"Stop capture" : L"Start capture");
        EnableWindow(g_startStop, g_capturing || selected == 2);
    }
}

void StopCapture() {
    if (!g_capturing) return;

    for (auto& entry : g_cameras) {
        if (entry->streaming) {
            entry->running.store(false);
            entry->camera->stop();
        }
    }
    for (auto& entry : g_cameras) {
        if (entry->thread.joinable()) entry->thread.join();
        entry->streaming = false;
        if (entry->bridgeSlot >= 0) {
            g_frameBridge.SetActive(static_cast<DWORD>(entry->bridgeSlot), false);
            entry->bridgeSlot = -1;
        }
        {
            std::lock_guard<std::mutex> lock(entry->frameMutex);
            entry->hasFrame = false;
            entry->latestFrame.clear();
        }
    }

    g_frameBridge.Close();
    g_capturing = false;
    SetWindowTextW(g_status, L"Capture stopped.");
    UpdateCameraButtons();
}

void StartCapture() {
    int selected = 0;
    for (const auto& entry : g_cameras) if (entry->selected) ++selected;
    if (selected != 2 || g_capturing) return;

    if (!g_frameBridge.Open()) {
        MessageBoxW(nullptr, L"Could not create the PS3 Eye shared-memory frame bridge.",
            L"PS3EyeCapture", MB_ICONERROR | MB_OK);
        return;
    }

    g_capturing = true;
    int nextBridgeSlot = 0;
    for (auto& entry : g_cameras) {
        entry->bridgeSlot = -1;
        if (!entry->selected) continue;
        entry->bridgeSlot = nextBridgeSlot++;
        if (!entry->camera->start()) {
            const char* error = entry->camera->error_string();
            std::string message = "Could not start camera ";
            message += entry->port;
            if (error) message += std::string(": ") + error;
            MessageBoxA(nullptr, message.c_str(), "PS3EyeCapture", MB_ICONERROR | MB_OK);
            StopCapture();
            return;
        }

        entry->frames.store(0);
        entry->running.store(true);
        entry->streaming = true;
        entry->thread = std::thread(CaptureLoop, entry.get());
    }

    SetWindowTextW(g_status, L"Streaming: slot 0 -> RFC, slot 1 -> FFC.");
    UpdateCameraButtons();
}

void ScanCameras() {
    ps3eye::camera::set_debug(false);
    const auto devices = ps3eye::list_devices();

    for (size_t i = 0; i < devices.size(); ++i) {
        auto entry = std::make_unique<CameraEntry>();
        entry->camera = devices[i];

        if (entry->camera->init(ps3eye::res_VGA, 60, ps3eye::fmt_BGR)) {
            char port[256] = {};
            if (entry->camera->usb_port(port, sizeof(port))) entry->port = port;
            g_cameras.push_back(std::move(entry));
        }
    }
}

LRESULT CALLBACK WindowProc(HWND hwnd, UINT message, WPARAM wParam, LPARAM lParam) {
    switch (message) {
    case WM_CREATE: {
        ScanCameras();

        g_hint = CreateWindowW(L"STATIC", L"", WS_CHILD | WS_VISIBLE,
            24, 20, 580, 28, hwnd, reinterpret_cast<HMENU>(ID_HINT), nullptr, nullptr);

        const int left = 24, top = 60, tileW = 270, tileH = 125, gap = 18;
        for (size_t i = 0; i < g_cameras.size(); ++i) {
            const int col = static_cast<int>(i % 2);
            const int row = static_cast<int>(i / 2);
            g_cameras[i]->button = CreateWindowA("BUTTON", "",
                WS_CHILD | WS_VISIBLE | BS_OWNERDRAW,
                left + col * (tileW + gap), top + row * (tileH + gap),
                tileW, tileH, hwnd, reinterpret_cast<HMENU>(ID_CAMERA_BASE + i),
                GetModuleHandleW(nullptr), nullptr);
        }

        const int controlsY = top + static_cast<int>((g_cameras.size() + 1) / 2) * (tileH + gap) + 10;
        g_startStop = CreateWindowW(L"BUTTON", L"Start capture",
            WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON,
            left, controlsY, 170, 38, hwnd,
            reinterpret_cast<HMENU>(ID_START_STOP), GetModuleHandleW(nullptr), nullptr);
        g_status = CreateWindowW(L"STATIC", L"Scanning complete.",
            WS_CHILD | WS_VISIBLE,
            left + 190, controlsY + 8, 390, 28, hwnd,
            reinterpret_cast<HMENU>(ID_STATUS), nullptr, nullptr);

        if (g_cameras.empty()) {
            SetWindowTextW(g_status, L"No PS3 Eye cameras initialized. Check USB connections and driver.");
        }
        UpdateCameraButtons();
        SetTimer(hwnd, PREVIEW_TIMER_ID, 33, nullptr);
        SetTimer(hwnd, FPS_TIMER_ID, 1000, nullptr);
        return 0;
    }
    case WM_DRAWITEM:
        DrawCameraTile(reinterpret_cast<DRAWITEMSTRUCT*>(lParam));
        return TRUE;
    case WM_COMMAND: {
        const int id = LOWORD(wParam);
        if (id == ID_START_STOP) {
            if (g_capturing) StopCapture(); else StartCapture();
            return 0;
        }
        if (id >= ID_CAMERA_BASE && id < ID_CAMERA_BASE + static_cast<int>(g_cameras.size()) && !g_capturing) {
            auto& entry = *g_cameras[static_cast<size_t>(id - ID_CAMERA_BASE)];
            if (entry.selected) entry.selected = false;
            else {
                int selected = 0;
                for (const auto& item : g_cameras) if (item->selected) ++selected;
                if (selected < 2) entry.selected = true;
            }
            UpdateCameraButtons();
            return 0;
        }
        break;
    }
    case WM_TIMER:
        if (wParam == PREVIEW_TIMER_ID) {
            for (const auto& entry : g_cameras) {
                if (entry->streaming && entry->button) InvalidateRect(entry->button, nullptr, FALSE);
            }
        }
        if (wParam == FPS_TIMER_ID && g_capturing) {
                std::wstring status;
                for (size_t i = 0; i < g_cameras.size(); ++i) {
                    const auto& entry = g_cameras[i];
                    if (!entry->streaming) continue;
                    const auto fps = entry->frames.exchange(0);
                    if (!status.empty()) status += L"     ";
                    status += L"Camera ";
                    status += std::to_wstring(i + 1);
                    status += L": ";
                    status += std::to_wstring(fps);
                    status += L" FPS";
                }
            SetWindowTextW(g_status, status.c_str());
        }
        return 0;
    case WM_DESTROY:
        KillTimer(hwnd, PREVIEW_TIMER_ID);
        KillTimer(hwnd, FPS_TIMER_ID);
        StopCapture();
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, message, wParam, lParam);
}
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, PWSTR, int showCommand) {
    const wchar_t CLASS_NAME[] = L"PS3EyeCaptureWindow";

    WNDCLASSW wc = {};
    wc.lpfnWndProc = WindowProc;
    wc.hInstance = instance;
    wc.lpszClassName = CLASS_NAME;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.hbrBackground = reinterpret_cast<HBRUSH>(COLOR_WINDOW + 1);
    RegisterClassW(&wc);

    HWND hwnd = CreateWindowExW(0, CLASS_NAME, L"PS3 Eye Capture",
        WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT, 650, 540,
        nullptr, nullptr, instance, nullptr);
    if (!hwnd) return 1;

    ShowWindow(hwnd, showCommand);
    UpdateWindow(hwnd);

    MSG msg = {};
    while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    return static_cast<int>(msg.wParam);
}
