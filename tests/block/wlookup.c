// wlookup [child] <getaddrinfo|gethostbyname|dns> <name>: looks a name up the way a game does,
// through Wine, or has a child process of its own do it.
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windns.h>
#include <stdio.h>
#include <string.h>

static void lookup(const char *how, const char *name) {
    char text[64];
    if (!strcmp(how, "getaddrinfo")) {
        struct addrinfo hints = { .ai_family = AF_UNSPEC, .ai_socktype = SOCK_STREAM }, *res, *a;
        int e = getaddrinfo(name, "443", &hints, &res);
        if (e) { printf("error %d\n", e); return; }
        for (a = res; a; a = a->ai_next) {
            DWORD len = sizeof(text);
            WSAAddressToStringA(a->ai_addr, (DWORD)a->ai_addrlen, NULL, text, &len);
            printf("%s%s", a == res ? "" : " ", text);
        }
        printf("\n");
        freeaddrinfo(res);
    } else if (!strcmp(how, "gethostbyname")) {
        struct hostent *h = gethostbyname(name);
        if (!h) { printf("error %d\n", WSAGetLastError()); return; }
        printf("%s\n", inet_ntoa(*(struct in_addr *)h->h_addr_list[0]));
    } else if (!strcmp(how, "dns")) {
        PDNS_RECORD rec = NULL;
        DNS_STATUS s = DnsQuery_A(name, DNS_TYPE_A, DNS_QUERY_STANDARD, NULL, &rec, NULL);
        printf(s ? "error %ld\n" : "answered\n", (long)s);
        if (rec) DnsRecordListFree(rec, DnsFreeRecordList);
    }
    fflush(stdout);
}

int main(int argc, char **argv) {
    WSADATA wsa;
    if (argc == 4 && !strcmp(argv[1], "child")) {
        char cmd[512];
        STARTUPINFOA si = { .cb = sizeof(si) };
        PROCESS_INFORMATION pi;
        snprintf(cmd, sizeof(cmd), "\"%s\" %s %s", argv[0], argv[2], argv[3]);
        if (!CreateProcessA(NULL, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi)) return 1;
        WaitForSingleObject(pi.hProcess, INFINITE);
        return 0;
    }
    if (argc != 3 || WSAStartup(MAKEWORD(2, 2), &wsa)) return 2;
    lookup(argv[1], argv[2]);
    return 0;
}
