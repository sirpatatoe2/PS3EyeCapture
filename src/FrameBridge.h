#pragma once

#ifndef PS3EYE_FRAME_BRIDGE_H
#define PS3EYE_FRAME_BRIDGE_H

#include <Windows.h>
#include <cstdint>
#include <cstring>
#include <cwchar>
#include <sddl.h>

#pragma comment(lib, "Advapi32.lib")

namespace ps3eye_bridge {

constexpr wchar_t kMappingName[] = L"Global\\PS3EyeCaptureFramesV1";
constexpr wchar_t kMutexName[] = L"Global\\PS3EyeCaptureFramesV1_Mutex";
constexpr DWORD kMagic = 0x42334550; // "PE3B"
constexpr DWORD kVersion = 1;
constexpr DWORD kFrameWidth = 640;
constexpr DWORD kFrameHeight = 480;
constexpr DWORD kBytesPerPixel = 3;
constexpr DWORD kFrameStride = kFrameWidth * kBytesPerPixel;
constexpr DWORD kFrameBytes = kFrameStride * kFrameHeight;
constexpr DWORD kSlotCount = 2;
constexpr ULONGLONG kMaxFrameAgeMs = 1000;

struct SharedFrameSlot {
    DWORD active;
    DWORD width;
    DWORD height;
    DWORD stride;
    DWORD byteCount;
    ULONGLONG sequence;
    ULONGLONG timestampMs;
    BYTE pixels[kFrameBytes];
};

struct SharedFrameBuffer {
    DWORD magic;
    DWORD version;
    DWORD totalBytes;
    DWORD slotCount;
    SharedFrameSlot slots[kSlotCount];
};

static_assert(sizeof(SharedFrameBuffer) < MAXDWORD, "Frame bridge mapping is too large");

inline bool WaitForBridgeMutex(HANDLE mutex, DWORD timeoutMs = INFINITE) {
    if (!mutex) return false;
    const DWORD result = WaitForSingleObject(mutex, timeoutMs);
    return result == WAIT_OBJECT_0 || result == WAIT_ABANDONED;
}

class Publisher {
public:
    Publisher() = default;
    Publisher(const Publisher&) = delete;
    Publisher& operator=(const Publisher&) = delete;

    ~Publisher() { Close(); }

    bool Open() {
        if (view_) return true;

        // The camera DMFT runs as SYSTEM in Session 0 while this publisher
        // runs in the interactive user session. Give both principals access.
        PSECURITY_DESCRIPTOR securityDescriptor = nullptr;
        if (!ConvertStringSecurityDescriptorToSecurityDescriptorW(
                L"D:(A;;GA;;;SY)(A;;GA;;;AU)",
                SDDL_REVISION_1, &securityDescriptor, nullptr)) {
            const DWORD error = GetLastError();
            wchar_t message[160]{};
            swprintf_s(message, _countof(message),
                L"Security descriptor creation failed. Win32 error: %lu", error);
            MessageBoxW(nullptr, message, L"PS3 Eye Capture", MB_OK | MB_ICONERROR);
            return false;
        }

        SECURITY_ATTRIBUTES securityAttributes{};
        securityAttributes.nLength = sizeof(securityAttributes);
        securityAttributes.lpSecurityDescriptor = securityDescriptor;
        securityAttributes.bInheritHandle = FALSE;

        mapping_ = CreateFileMappingW(
            INVALID_HANDLE_VALUE, &securityAttributes, PAGE_READWRITE, 0,
            static_cast<DWORD>(sizeof(SharedFrameBuffer)), kMappingName);
        const DWORD mappingError = mapping_ ? ERROR_SUCCESS : GetLastError();

        if (mapping_) {
            mutex_ = CreateMutexW(&securityAttributes, FALSE, kMutexName);
        }
        const DWORD mutexError = (mapping_ && !mutex_) ? GetLastError() : ERROR_SUCCESS;
        LocalFree(securityDescriptor);

        if (!mapping_) {
            wchar_t message[128]{};
            swprintf_s(message, _countof(message),
                L"CreateFileMappingW failed. Win32 error: %lu", mappingError);
            MessageBoxW(nullptr, message, L"PS3 Eye Capture", MB_OK | MB_ICONERROR);
            return false;
        }

        if (!mutex_) {
            wchar_t message[128]{};
            swprintf_s(message, _countof(message),
                L"CreateMutexW failed. Win32 error: %lu", mutexError);
            MessageBoxW(nullptr, message, L"PS3 Eye Capture", MB_OK | MB_ICONERROR);
            Close();
            return false;
        }

        view_ = static_cast<SharedFrameBuffer*>(
            MapViewOfFile(mapping_, FILE_MAP_READ | FILE_MAP_WRITE, 0, 0,
                sizeof(SharedFrameBuffer)));
        if (!view_) {
            const DWORD error = GetLastError();
            wchar_t message[128]{};
            swprintf_s(message, _countof(message),
                L"MapViewOfFile failed. Win32 error: %lu", error);
            MessageBoxW(nullptr, message, L"PS3 Eye Capture", MB_OK | MB_ICONERROR);
            Close();
            return false;
        }

        if (!WaitForBridgeMutex(mutex_)) {
            const DWORD error = GetLastError();
            wchar_t message[128]{};
            swprintf_s(message, _countof(message),
                L"WaitForBridgeMutex failed. Win32 error: %lu", error);
            MessageBoxW(nullptr, message, L"PS3 Eye Capture", MB_OK | MB_ICONERROR);
            Close();
            return false;
        }

        if (view_->magic != kMagic ||
            view_->version != kVersion ||
            view_->totalBytes != sizeof(SharedFrameBuffer) ||
            view_->slotCount != kSlotCount) {
            ZeroMemory(view_, sizeof(SharedFrameBuffer));
            view_->magic = kMagic;
            view_->version = kVersion;
            view_->totalBytes = static_cast<DWORD>(sizeof(SharedFrameBuffer));
            view_->slotCount = kSlotCount;
        }

        ReleaseMutex(mutex_);
        return true;
    }

    bool Publish(DWORD slot, const std::uint8_t* bgr, DWORD width,
        DWORD height, DWORD stride) {
        if (!view_ || !bgr || slot >= kSlotCount ||
            width != kFrameWidth || height != kFrameHeight ||
            stride < kFrameStride) {
            return false;
        }

        if (!WaitForBridgeMutex(mutex_, 20)) return false;

        SharedFrameSlot& target = view_->slots[slot];
        target.width = width;
        target.height = height;
        target.stride = kFrameStride;
        target.byteCount = kFrameBytes;

        for (DWORD row = 0; row < height; ++row) {
            std::memcpy(target.pixels + row * kFrameStride,
                bgr + row * stride, kFrameStride);
        }

        ++target.sequence;
        target.timestampMs = GetTickCount64();
        target.active = 1;

        ReleaseMutex(mutex_);
        return true;
    }

    void SetActive(DWORD slot, bool active) {
        if (!view_ || slot >= kSlotCount) return;
        if (!WaitForBridgeMutex(mutex_, 100)) return;
        view_->slots[slot].active = active ? 1u : 0u;
        if (!active) view_->slots[slot].timestampMs = 0;
        ReleaseMutex(mutex_);
    }

    void Close() {
        if (view_) {
            UnmapViewOfFile(view_);
            view_ = nullptr;
        }
        if (mutex_) {
            CloseHandle(mutex_);
            mutex_ = nullptr;
        }
        if (mapping_) {
            CloseHandle(mapping_);
            mapping_ = nullptr;
        }
    }

private:
    HANDLE mapping_ = nullptr;
    HANDLE mutex_ = nullptr;
    SharedFrameBuffer* view_ = nullptr;
};

} // namespace ps3eye_bridge

#endif // PS3EYE_FRAME_BRIDGE_H
