#include "CSensors.h"
#include <sys/types.h>
#include <sys/sysctl.h>
#include <sys/socket.h>
#include <net/if.h>
#include <net/if_mib.h>
#include <net/if_types.h>
#include <string.h>

// The interface MIB is used on purpose: for ordinary processes the routing sysctl (NET_RT_IFLIST2) and
// getifaddrs() return byte counters truncated to 32 bits, which wrap every 4 GB. These are the full values.
int net_counters(net_counter_t *out, int max) {
    int highest = 0;
    size_t len = sizeof highest;
    int countMib[] = { CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_SYSTEM, IFMIB_IFCOUNT };
    if (sysctl(countMib, 5, &highest, &len, NULL, 0) != 0) return -1;

    int n = 0;
    for (int i = 1; i <= highest && n < max; i++) {
        struct ifmibdata d;
        size_t size = sizeof d;
        int mib[] = { CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, i, IFDATA_GENERAL };
        if (sysctl(mib, 6, &d, &size, NULL, 0) != 0) continue;   // gap: interface was removed
        if (d.ifmd_data.ifi_type != IFT_ETHER || strncmp(d.ifmd_name, "en", 2) != 0) continue;
        out[n].index = (uint32_t)i;
        out[n].in_bytes = d.ifmd_data.ifi_ibytes;
        out[n].out_bytes = d.ifmd_data.ifi_obytes;
        n++;
    }
    return n;
}
