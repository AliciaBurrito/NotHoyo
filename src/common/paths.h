#pragma once

#include <windows.h>

const wchar_t *path_file_name(const wchar_t *path);

// Cuts the last component off in place. FALSE once there's nothing left to cut.
BOOL path_strip_last(wchar_t *path);

BOOL path_is_dir(const wchar_t *path);
BOOL path_is_file(const wchar_t *path);

// TRUE if path is inside dir (or is dir). Case-insensitive, like Windows.
BOOL path_is_under(const wchar_t *path, const wchar_t *dir);

// Steam passes Unix paths. Turns one into a DOS path, and leaves DOS paths as they are.
BOOL path_to_dos(const wchar_t *in, wchar_t *out, size_t out_len);

void path_module_dir(HMODULE module, wchar_t *out, size_t out_len);

// Compares "4.7.0" style versions, like strcmp.
int version_compare(const char *a, const char *b);
