#pragma once

#include <windows.h>

// TRUE when /etc/hosts blocks every analytics host the patcher needs out of the way, over
// IPv4 and IPv6, and lookups agree. Logs the ones that aren't.
BOOL hosts_blocked(void);

// Asks macOS for an admin password and blocks those hosts in /etc/hosts. TRUE once they're
// blocked, FALSE if the user said no or it didn't take.
BOOL hosts_block(void);
