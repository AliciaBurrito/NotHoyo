#pragma once

#include <windows.h>

// Runs one of NotHoyo's Mac scripts in dir with /bin/sh and waits for it. TRUE if it exited 0.
// verb and arg_path can be NULL; arg_path is a Windows path, passed on as a Mac one.
BOOL unix_script(const wchar_t *dir, const wchar_t *script, const char *verb, const wchar_t *arg_path);
