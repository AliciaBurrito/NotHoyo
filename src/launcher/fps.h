#pragma once

#include <windows.h>

// Writes the 120 FPS row's frame rate into Star Rail's saved settings. Does nothing if the row
// is off or the game hasn't saved any settings yet.
void fps_apply(void);

// Rewrites "FPS":<n> in Star Rail's settings JSON, which isn't null-terminated, into out, which has
// room for len + 16. FALSE if there's no such field. The number it had goes in old.
BOOL fps_rewrite(const BYTE *in, DWORD len, int fps, BYTE *out, DWORD *out_len, int *old);
