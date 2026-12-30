/*
 * bin/reply.so, loaded into the stock hostapd (LD_PRELOAD, dongle.sh) while the Danpung package is installed.
 *
 * Danpung asks hostapd on its control socket whether the AP is up. The stock hostapd answers as the wifi user
 * (1010) with NET_ADMIN and NET_RAW only, and Danpung's end of the socket lies in a folder only root may enter:
 * the answer ends with EACCES and Danpung takes the AP for one that isn't ready. Here hostapd keeps
 * CAP_DAC_OVERRIDE, not in effect; it is in effect only while an answer that was just refused is sent once more.
 */
#include <errno.h>
#include <linux/capability.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <unistd.h>

#define DAC (1u << CAP_DAC_OVERRIDE)

int capset(cap_user_header_t head, const cap_user_data_t caps) {
    struct __user_cap_data_struct more[2] = {{0, 0, 0}, {0, 0, 0}};
    more[0] = caps[0];
    if (head->version != _LINUX_CAPABILITY_VERSION_1) more[1] = caps[1];
    more[0].permitted |= DAC;
    if (syscall(__NR_capset, head, more) == 0) return 0;
    return syscall(__NR_capset, head, caps);
}

ssize_t sendto(int s, const void *data, size_t n, int flags, const struct sockaddr *to, socklen_t len) {
    struct __user_cap_header_struct head = {_LINUX_CAPABILITY_VERSION_3, 0};
    struct __user_cap_data_struct was[2], with[2];
    ssize_t r = syscall(__NR_sendto, s, data, n, flags, to, len);
    if (r >= 0 || errno != EACCES || !to || to->sa_family != AF_UNIX) return r;
    if (syscall(__NR_capget, &head, was)) { errno = EACCES; return -1; }
    with[0] = was[0]; with[1] = was[1]; with[0].effective |= DAC;
    if (syscall(__NR_capset, &head, with)) { errno = EACCES; return -1; }
    r = syscall(__NR_sendto, s, data, n, flags, to, len);
    int e = errno;
    syscall(__NR_capset, &head, was);
    errno = e;
    return r;
}
