// Loaded into Jellyfin and Emby (DYLD_INSERT_LIBRARIES): whatever address
// they ask for, a socket is bound to loopback. They can't open a port to
// the network, not even on a first start with settings of their own.
#include <arpa/inet.h>
#include <netinet/in.h>
#include <string.h>
#include <sys/socket.h>

static int loopback_bind(int fd, const struct sockaddr *a, socklen_t n) {
  if (a && a->sa_family == AF_INET && n >= sizeof(struct sockaddr_in)) {
    struct sockaddr_in b;
    memcpy(&b, a, sizeof b);
    if ((ntohl(b.sin_addr.s_addr) >> 24) != 127) b.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    return bind(fd, (struct sockaddr *)&b, sizeof b);
  }
  if (a && a->sa_family == AF_INET6 && n >= sizeof(struct sockaddr_in6)) {
    struct sockaddr_in6 b;
    memcpy(&b, a, sizeof b);
    // A socket for both families gets 127.0.0.1 (Emby asks for [::],
    // whatever its settings say), one for IPv6 only gets ::1.
    int only = 1;
    socklen_t len = sizeof only;
    getsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &only, &len);
    b.sin6_addr = in6addr_loopback;
    if (!only) inet_pton(AF_INET6, "::ffff:127.0.0.1", &b.sin6_addr);
    b.sin6_scope_id = 0;
    return bind(fd, (struct sockaddr *)&b, sizeof b);
  }
  return bind(fd, a, n);
}

__attribute__((used, section("__DATA,__interpose"))) static struct {
  const void *new_fn, *old_fn;
} interpose[] = {{(const void *)loopback_bind, (const void *)bind}};
