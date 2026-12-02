#pragma once

#include <windows.h>

// TRUE when `nothoyo hosts` in dir says every HoYoverse analytics server is blocked.
BOOL hosts_blocked(const wchar_t *dir);

// Asks for an admin password and blocks them. FALSE if the user said no or it didn't work.
BOOL hosts_block(const wchar_t *dir);
