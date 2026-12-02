// The analytics servers are blocked in the Mac's /etc/hosts by `nothoyo hosts`, which keeps the list.

#include "hosts.h"
#include "unix.h"

BOOL hosts_blocked(const wchar_t *dir) {
    return unix_nothoyo(dir, "hosts", "check", NULL);
}

BOOL hosts_block(const wchar_t *dir) {
    return unix_nothoyo(dir, "hosts", "block", NULL);
}
