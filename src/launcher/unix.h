#pragma once

#include <windows.h>

// Runs one of NotHoyo's Mac scripts in dir with /bin/sh and waits for it. TRUE if it exited 0.
BOOL unix_script(const wchar_t *dir, const wchar_t *script, const char *verb);
