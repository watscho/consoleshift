#import "Router.h"
#import "Log.h"
#import <QuartzCore/QuartzCore.h>
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <net/if_media.h>
#include <net/route.h>
#include <netinet/ip_icmp.h>
#include <os/lock.h>
#include <poll.h>
#include <stdatomic.h>
#include <sys/ioctl.h>
#include <sys/sockio.h>
#include <sys/sysctl.h>

// Connecting a UDP socket sends nothing, it only picks the way
unsigned cardFor(struct in_addr to, char name[IF_NAMESIZE]) {
	struct sockaddr_in a = {.sin_len = sizeof a, .sin_family = AF_INET, .sin_port = htons(9), .sin_addr = to}, own = {0};
	socklen_t n = sizeof own;
	int s = socket(AF_INET, SOCK_DGRAM, 0);
	if (s < 0) return 0;
	BOOL ok = !connect(s, (void *)&a, sizeof a) && !getsockname(s, (void *)&own, &n);
	close(s);
	struct ifaddrs *all = NULL;
	unsigned card = 0;
	if (!ok || getifaddrs(&all)) return 0;
	for (struct ifaddrs *i = all; i && !card; i = i->ifa_next)
		if (i->ifa_addr && i->ifa_addr->sa_family == AF_INET &&
		    ((struct sockaddr_in *)i->ifa_addr)->sin_addr.s_addr == own.sin_addr.s_addr) {
			card = if_nametoindex(i->ifa_name);
			strlcpy(name, i->ifa_name, IF_NAMESIZE);
		}
	freeifaddrs(all);
	return card;
}

#ifdef CONSOLESHIFT_TESTS
int gVpn = -1;
#endif
// The card of a VPN has a single address at its other end and not a whole network
BOOL vpnOn(void) {
#ifdef CONSOLESHIFT_TESTS
	if (gVpn >= 0) return gVpn;
#endif
	struct in_addr out = {htonl(0xCB007101)}; // 203.0.113.1, set aside for examples: only the usual way leads there
	struct ifreq r = {0};
	int s = cardFor(out, r.ifr_name) ? socket(AF_INET, SOCK_DGRAM, 0) : -1;
	if (s < 0) return NO;
	BOOL vpn = !ioctl(s, SIOCGIFFLAGS, &r) && r.ifr_flags & IFF_POINTOPOINT;
	close(s);
	return vpn;
}

static BOOL isWifi(const char *card) {
	struct ifmediareq m = {0};
	strlcpy(m.ifm_name, card, sizeof m.ifm_name);
	int s = socket(AF_INET, SOCK_DGRAM, 0);
	if (s < 0) return NO;
	BOOL wifi = !ioctl(s, SIOCGIFMEDIA, &m) && IFM_TYPE(m.ifm_current) == IFM_IEEE80211;
	close(s);
	return wifi;
}

BOOL findRouter(const char *ps5, char *out, size_t size, BOOL *wifi) {
	struct in_addr to;
	char name[IF_NAMESIZE] = "";
	unsigned card = inet_pton(AF_INET, ps5, &to) == 1 ? cardFor(to, name) : 0;
	if (!card) return NO;
	*wifi = isWifi(name);
	int what[] = {CTL_NET, PF_ROUTE, 0, AF_INET, NET_RT_FLAGS, RTF_GATEWAY};
	size_t n = 0;
	if (sysctl(what, 6, NULL, &n, NULL, 0) || !n) return NO;
	NSMutableData *d = [NSMutableData dataWithLength:n += 4096]; // the table may grow in between
	if (sysctl(what, 6, d.mutableBytes, &n, NULL, 0)) return NO;
	const char *p = d.bytes, *end = p + n;
	while (p + sizeof(struct rt_msghdr) <= end) {
		const struct rt_msghdr *r = (void *)p;
		if (!r->rtm_msglen) break;
		p += r->rtm_msglen;
		const struct sockaddr_in *dst = (void *)(r + 1);
		if (r->rtm_index != card || (r->rtm_addrs & (RTA_DST | RTA_GATEWAY)) != (RTA_DST | RTA_GATEWAY) || dst->sin_addr.s_addr) continue;
		const struct sockaddr_in *way = (void *)((char *)dst + (dst->sin_len ? (dst->sin_len + 3) & ~3 : 4));
		if (way->sin_family == AF_INET && inet_ntop(AF_INET, &way->sin_addr, out, (socklen_t)size)) return YES;
	}
	return NO;
}

static uint16_t checksum(const void *b, size_t n) {
	const uint16_t *p = b;
	uint32_t s = 0;
	for (; n > 1; n -= 2) s += *p++;
	s = (s >> 16) + (s & 0xffff);
	return ~(s + (s >> 16));
}

typedef struct {
	struct icmp head;
	char pad[28];
} Ask;

@implementation Router {
	os_unfair_lock _lock;
	Echoes _all;
	atomic_int _turn; // every start and stop begins a new one, and the loop of an older one ends
}

- (instancetype)init {
	self = [super init];
	_lock = OS_UNFAIR_LOCK_INIT;
	return self;
}

- (void)watch:(NSString *)ps5 {
	char way[INET_ADDRSTRLEN];
	BOOL wifi = NO, ok = findRouter(ps5.UTF8String, way, sizeof way, &wifi);
	[self stop];
	[self forget];
	_wifi = wifi;
	LogLine(@"%@", !ok ? @"no router found, so trouble has no side" : wifi ? @"the Mac is on Wi-Fi" : @"the Mac is on a cable");
	if (ok) [self ask:@(way)];
}

- (void)stop {
	atomic_fetch_add(&_turn, 1);
}

- (void)forget {
	os_unfair_lock_lock(&_lock);
	_all.n = _all.next = 0;
	os_unfair_lock_unlock(&_lock);
}

- (void)read:(Echoes *)out {
	os_unfair_lock_lock(&_lock);
	*out = _all;
	os_unfair_lock_unlock(&_lock);
}

- (void)ask:(NSString *)address {
	struct sockaddr_in to = {.sin_len = sizeof to, .sin_family = AF_INET};
	if (inet_pton(AF_INET, address.UTF8String, &to.sin_addr) != 1) return;
	int turn = atomic_fetch_add(&_turn, 1) + 1;
	[self forget];
	NSThread *t = [[NSThread alloc] initWithBlock:^{ [self loop:to turn:turn]; }];
	t.name = @"router";
	t.qualityOfService = NSQualityOfServiceUserInteractive; // or a busy Mac looks like a slow network
	[t start];
}

- (void)loop:(struct sockaddr_in)to turn:(int)turn {
	int s = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP); // needs no special rights, unlike a raw socket
	if (s < 0) {
		LogLine(@"the way to the router can't be measured: %s", strerror(errno));
		return;
	}
	uint16_t id = arc4random(), sent = 0; // answers to other programs arrive here too
	for (double next = CACurrentMediaTime(); atomic_load(&_turn) == turn;) {
		double now = CACurrentMediaTime();
		if (now >= next) {
			Ask a = {.head = {.icmp_type = ICMP_ECHO, .icmp_id = id, .icmp_seq = htons(sent++)}};
			a.head.icmp_cksum = checksum(&a, sizeof a);
			os_unfair_lock_lock(&_lock);
			if (atomic_load(&_turn) == turn) addEcho(&_all, now);
			os_unfair_lock_unlock(&_lock);
			sendto(s, &a, sizeof a, 0, (void *)&to, sizeof to); // if it cannot be sent, it counts as not answered
			next = MAX(next + ECHO_EVERY, now);                 // after a sleep there is no hurry to catch up
			continue;
		}
		struct pollfd f = {s, POLLIN};
		if (poll(&f, 1, (int)ceil((next - now) * 1000)) <= 0) continue;
		uint8_t b[256];
		struct sockaddr_in from = {0};
		socklen_t fl = sizeof from;
		ssize_t n = recvfrom(s, b, sizeof b, MSG_DONTWAIT, (void *)&from, &fl);
		size_t skip = n > 0 ? (b[0] & 15) * 4 : 0; // the answer comes with its IP header
		const struct icmp *h = (void *)(b + skip);
		if (n < (ssize_t)skip + ICMP_MINLEN || h->icmp_type != ICMP_ECHOREPLY || h->icmp_id != id ||
		    from.sin_addr.s_addr != to.sin_addr.s_addr)
			continue;
		os_unfair_lock_lock(&_lock);
		if (atomic_load(&_turn) == turn) answered(&_all, (uint16_t)(sent - 1 - ntohs(h->icmp_seq)), CACurrentMediaTime());
		os_unfair_lock_unlock(&_lock);
	}
	close(s);
}

@end
