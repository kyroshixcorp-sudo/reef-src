// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause

// bind(2) with the BSD rule for the IPv6 wildcard address: on macOS a dual-stack socket (IPV6_V6ONLY off, the default)
// can bind [::]:port while another socket holds 0.0.0.0:port; IPv4 connections go to the IPv4 socket. Linux refuses the
// second bind with EADDRINUSE. Servers that listen on both families with one port (GCDWebServer and the like: IPv4 on
// port 0 first, then IPv6 on the port it got; Tumult Hype's preview server) fail on Linux. When the Linux bind refuses
// such a socket, it is retried as IPv6 only, which routes the connections as macOS does. Evidence: EVIDENCE.md.

#include <errno.h>
#include <dlfcn.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <netinet/in.h>

int bind(int fd, const struct sockaddr *address, socklen_t length) {
    static int (*original)(int, const struct sockaddr *, socklen_t);
    if (!original) {
        Dl_info info;   // Reef's libSystem (the re-exported original) holds the real bind, as it does malloc
        if (dladdr((const void *)malloc, &info))
            original = (int (*)(int, const struct sockaddr *, socklen_t))dlsym(info.dli_fbase, "bind");
        if (!original) {
            errno = ENOSYS;
            return -1;
        }
    }
    int result = original(fd, address, length);
    if (result == 0 || errno != EADDRINUSE || !address || address->sa_family != AF_INET6 || length < sizeof(struct sockaddr_in6))
        return result;
    const struct sockaddr_in6 *in6 = (const struct sockaddr_in6 *)address;
    if (!IN6_IS_ADDR_UNSPECIFIED(&in6->sin6_addr) || in6->sin6_port == 0)
        return result;
    int v6only = 0;
    socklen_t size = sizeof v6only;
    if (getsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &v6only, &size) != 0 || v6only) {
        errno = EADDRINUSE;
        return -1;
    }
    int on = 1, off = 0;
    if (setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &on, sizeof on) != 0) {
        errno = EADDRINUSE;
        return -1;
    }
    result = original(fd, address, length);
    if (result != 0) {
        int saved = errno;
        setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &off, sizeof off);
        errno = saved;
    }
    return result;
}
