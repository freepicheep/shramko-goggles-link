// Part of Shramko Goggles Link (AGPL-3.0-or-later).
#pragma once
#include <stdbool.h>
#include <stdint.h>

/// A screen, numbered as windows-native/sgl-capture-win.exe counts.
typedef struct {
    int32_t adapter, output;
    /// The number Windows shows in its display settings ("\\.\DISPLAY2" is 2), 0 when it has none.
    int32_t number;
    int32_t width, height;
    /// The one with the taskbar's main part.
    bool is_main;
} sgl_screen;

/// Writes at most `most` screens, returns how many. 0 on every system but Windows.
int32_t sgl_screens(sgl_screen *screens, int32_t most);

/// A visible titled top-level window on Windows.
typedef struct {
    uint64_t hwnd;
    int32_t width, height;
    char title[256];
} sgl_window;

/// Writes at most `most` visible top-level windows, returns how many. 0 on every system but Windows.
int32_t sgl_windows(sgl_window *windows, int32_t most);
