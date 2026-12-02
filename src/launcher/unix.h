#pragma once

#include <windows.h>

// Runs `nothoyo <cmd> [verb] [path]` in dir and waits. arg_path is a Windows path, passed on as a Mac one.
BOOL unix_nothoyo(const wchar_t *dir, const char *cmd, const char *verb, const wchar_t *arg_path);

// Shows a macOS dialog through `nothoyo dialog` in dir rather than a Wine one. kind is "stop",
// "caution" or "note"; buttons go left to right and can be NULL, leaving just OK. Returns which
// button was picked, 1 for the first, or 0 when cancelled. Falls back to a Windows message box
// where macOS isn't there.
int unix_dialog(const wchar_t *dir, const wchar_t *message, const char *kind, const char *b1,
                const char *b2, const char *b3);
