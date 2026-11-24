#pragma once

#include <windows.h>

// Called for every process we can read the image path of. Return FALSE to stop early.
typedef BOOL (*proc_visit_fn)(DWORD pid, const wchar_t *image, void *ctx);
void proc_each(proc_visit_fn visit, void *ctx);

// Starts a command line. Returns the process handle, or NULL with GetLastError set.
HANDLE proc_start(wchar_t *cmdline, const wchar_t *cwd);

// Loads a DLL into an already running process with a remote LoadLibraryW call.
BOOL proc_load_dll(DWORD pid, const wchar_t *dll);

// Waits for a process with this exact image path to show up and then go away. Gives up
// if it doesn't show up within appear_ms.
void proc_wait_for_image(const wchar_t *image, DWORD appear_ms);
