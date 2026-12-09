#include <winsock2.h>
#include <ws2tcpip.h>

#include "blocked.h"
#include "lookup.h"

static BOOL nowhere(const struct addrinfo *a) {
    if (a->ai_family == AF_INET) {
        ULONG v = ((const struct sockaddr_in *)a->ai_addr)->sin_addr.s_addr;
        return v == htonl(INADDR_ANY) || v == htonl(INADDR_LOOPBACK);
    }
    if (a->ai_family == AF_INET6) {
        const IN6_ADDR *v = &((const struct sockaddr_in6 *)a->ai_addr)->sin6_addr;
        return IN6_IS_ADDR_UNSPECIFIED(v) || IN6_IS_ADDR_LOOPBACK(v);
    }
    return FALSE;
}

// Looks names up the way the game does, so the answer reflects whatever does the blocking. A
// lookup that fails says nothing either way, so it counts as not blocked.
BOOL lookup_blocked(void) {
    WSADATA wsa;
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) return FALSE;
    BOOL ok = TRUE;
    for (int i = 0; ok && BLOCKED_HOSTS[i]; i++) {
        struct addrinfo hints = { .ai_family = AF_UNSPEC, .ai_socktype = SOCK_STREAM }, *res;
        if (getaddrinfo(BLOCKED_HOSTS[i], NULL, &hints, &res) != 0) {
            ok = FALSE;
            break;
        }
        for (const struct addrinfo *a = res; a; a = a->ai_next) ok = ok && nowhere(a);
        freeaddrinfo(res);
    }
    WSACleanup();
    return ok;
}
