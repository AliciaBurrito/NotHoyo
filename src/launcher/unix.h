#pragma once

#include <windows.h>

// Runs `nothoyo <cmd> [verb] [path]` in dir and waits. arg_path is a Windows path, passed on as a Mac one.
BOOL unix_nothoyo(const wchar_t *dir, const char *cmd, const char *verb, const wchar_t *arg_path);

// A translated `nothoyo dialog`, with {1} and so on from values (NULL-ended). NULL buttons means
// just OK. Returns the button from 1, or 0 if cancelled.
int unix_dialog(const wchar_t *dir, const char *kind, const wchar_t *message, const wchar_t *const *values,
                const char *b1, const char *b2, const char *b3);

// Fills in message's values, in English, for the log.
void unix_fill(wchar_t *out, int len, const wchar_t *message, const wchar_t *const *values);
