#pragma once

#include <windows.h>

#define CMDLINE_MAX 32768

// Just enough parsing for exe paths. No backslash escapes, paths don't need them.

// Points just past the first argument and the spaces after it.
const wchar_t *cmdline_skip_arg(const wchar_t *p);

// Copies the first argument out, without its quotes.
void cmdline_first_arg(const wchar_t *p, wchar_t *out, size_t out_len);
