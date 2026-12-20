// Part of Shramko Goggles Link (AGPL-3.0-or-later).
#include "CWindowsScreens.h"

#ifdef _WIN32
#define COBJMACROS
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <initguid.h>
#include <dxgi.h>
#include <stdlib.h>

int32_t sgl_screens(sgl_screen *screens, int32_t most) {
    IDXGIFactory1 *factory = NULL;
    if (FAILED(CreateDXGIFactory1(&IID_IDXGIFactory1, (void **)&factory))) return 0;
    int32_t count = 0;
    IDXGIAdapter1 *adapter = NULL;
    for (UINT a = 0; IDXGIFactory1_EnumAdapters1(factory, a, &adapter) == S_OK; a++) {
        IDXGIOutput *output = NULL;
        for (UINT o = 0; IDXGIAdapter1_EnumOutputs(adapter, o, &output) == S_OK; o++) {
            DXGI_OUTPUT_DESC about;
            DEVMODEW mode = {.dmSize = sizeof(DEVMODEW)};
            // The mode, not the desktop's coordinates: Windows scales those for a program that does not know about scaling.
            if (count < most && SUCCEEDED(IDXGIOutput_GetDesc(output, &about)) && about.AttachedToDesktop
                && EnumDisplaySettingsW(about.DeviceName, ENUM_CURRENT_SETTINGS, &mode)) {
                const WCHAR *digits = about.DeviceName;
                while (*digits && (*digits < L'0' || *digits > L'9')) digits++;
                screens[count++] = (sgl_screen){
                    .adapter = (int32_t)a, .output = (int32_t)o, .number = (int32_t)wcstol(digits, NULL, 10),
                    .width = (int32_t)mode.dmPelsWidth, .height = (int32_t)mode.dmPelsHeight,
                    .is_main = about.DesktopCoordinates.left == 0 && about.DesktopCoordinates.top == 0,
                };
            }
            IDXGIOutput_Release(output);
        }
        IDXGIAdapter1_Release(adapter);
    }
    IDXGIFactory1_Release(factory);
    return count;
}

typedef struct {
    sgl_window *out;
    int32_t most;
    int32_t count;
} sgl_enum_ctx;

static BOOL CALLBACK sgl_enum_window_cb(HWND hwnd, LPARAM lparam) {
    sgl_enum_ctx *ctx = (sgl_enum_ctx *)lparam;
    if (ctx->count >= ctx->most) return FALSE;
    if (!IsWindowVisible(hwnd) || IsIconic(hwnd)) return TRUE;
    int len = GetWindowTextLengthW(hwnd);
    if (len <= 0) return TRUE;
    WCHAR wide[256];
    int got = GetWindowTextW(hwnd, wide, 256);
    if (got <= 0) return TRUE;
    RECT rc;
    if (!GetWindowRect(hwnd, &rc)) return TRUE;
    int32_t w = (int32_t)(rc.right - rc.left);
    int32_t h = (int32_t)(rc.bottom - rc.top);
    if (w < 64 || h < 64) return TRUE;

    sgl_window *dst = &ctx->out[ctx->count];
    dst->hwnd = (uint64_t)(uintptr_t)hwnd;
    dst->width = w;
    dst->height = h;
    dst->title[0] = '\0';
    WideCharToMultiByte(CP_UTF8, 0, wide, -1, dst->title, (int)sizeof(dst->title), NULL, NULL);
    if (dst->title[0] != '\0') ctx->count++;
    return TRUE;
}

int32_t sgl_windows(sgl_window *windows, int32_t most) {
    if (!windows || most <= 0) return 0;
    sgl_enum_ctx ctx = { .out = windows, .most = most, .count = 0 };
    EnumWindows(sgl_enum_window_cb, (LPARAM)&ctx);
    return ctx.count;
}
#else
int32_t sgl_screens(sgl_screen *screens, int32_t most) {
    (void)screens, (void)most;
    return 0;
}

int32_t sgl_windows(sgl_window *windows, int32_t most) {
    (void)windows, (void)most;
    return 0;
}
#endif
