#import "Discovery.h"
#import "Log.h"
#import <QuartzCore/QuartzCore.h>
#include <arpa/inet.h>
#include <chiaki/discovery.h>
#include <fcntl.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netdb.h>
#include <poll.h>

// Home networks of this Mac: Wi-Fi and cable with a private address. The VPN and everything else are left alone.
typedef struct {
	uint32_t ip, bcast;
} Net;
static int homeNets(Net *out, int max) {
	struct ifaddrs *ifs = NULL;
	int n = 0;
	getifaddrs(&ifs);
	for (struct ifaddrs *i = ifs; i && n < max; i = i->ifa_next) {
		if (!i->ifa_addr || i->ifa_addr->sa_family != AF_INET || strncmp(i->ifa_name, "en", 2) || !i->ifa_broadaddr) continue;
		if (!(i->ifa_flags & IFF_BROADCAST) || !(i->ifa_flags & IFF_RUNNING) || (i->ifa_flags & IFF_POINTOPOINT)) continue;
		uint32_t a = ntohl(((struct sockaddr_in *)i->ifa_addr)->sin_addr.s_addr);
		if ((a >> 24) != 10 && (a >> 20) != 0xAC1 && (a >> 16) != 0xC0A8) continue;
		out[n++] = (Net){a, ntohl(((struct sockaddr_in *)i->ifa_broadaddr)->sin_addr.s_addr)};
	}
	freeifaddrs(ifs);
	return n;
}

static void field(const char *text, const char *name, char *out, size_t size) {
	const char *v = strstr(text, name);
	if (!v) return;
	v += strlen(name);
	strlcpy(out, v, MIN(size, strcspn(v, "\r\n") + 1));
}

// In somebody else's home another PS5 can answer, even at the address ours has at home. The number tells them apart; as long as it is not
// known, the last address goes first.
int weighAnswer(const char *text, const char *from, const char *known, const char *mine, Found *out) {
	if (!strstr(text, "host-type:PS5")) return 0;
	Found f = {.code = strncmp(text, "HTTP/1.1 ", 9) ? 0 : atoi(text + 9)};
	strlcpy(f.ip, from, sizeof f.ip);
	field(text, "running-app-name:", f.app, sizeof f.app);
	field(text, "host-id:", f.id, sizeof f.id);
	BOOL there = known && !strcmp(from, known), sure = mine && mine[0];
	if (sure && (f.id[0] ? strcasecmp(f.id, mine) != 0 : !there)) {
		out->other = YES;
		return 0;
	}
	*out = f;
	return sure || there || !known || !known[0] ? 2 : 1;
}

static BOOL look(const char *known, const char *mine, BOOL sweep, const Net *net, int nets, Found *out) {
	// The broadcast uses its own socket: security software on the Mac may close it together with the socket
	int s = socket(AF_INET, SOCK_DGRAM, 0), b = socket(AF_INET, SOCK_DGRAM, 0);
	if (s < 0 || b < 0) {
		if (s >= 0) close(s);
		if (b >= 0) close(b);
		return NO;
	}
	fcntl(s, F_SETFL, O_NONBLOCK);
	fcntl(b, F_SETFL, O_NONBLOCK);
	int one = 1;
	setsockopt(b, SOL_SOCKET, SO_BROADCAST, &one, sizeof one);
	const char *m = "SRCH * HTTP/1.1\ndevice-discovery-protocol-version:00030010\n";
	BOOL ok = NO;
	for (int round = 0; round < 5 && !ok; round++) {
		struct sockaddr_in a = {.sin_len = sizeof a, .sin_family = AF_INET, .sin_port = htons(9302)};
		if (known && known[0] && inet_pton(AF_INET, known, &a.sin_addr) == 1) sendto(s, m, strlen(m) + 1, 0, (void *)&a, sizeof a);
		for (int i = 0; i < nets; i++) {
			a.sin_addr.s_addr = htonl(net[i].bcast);
			sendto(b, m, strlen(m) + 1, 0, (void *)&a, sizeof a);
			if (sweep && round == 1)
				for (uint32_t h = 1; h < 255; h++) {
					a.sin_addr.s_addr = htonl((net[i].ip & 0xFFFFFF00u) | h);
					sendto(s, m, strlen(m) + 1, 0, (void *)&a, sizeof a);
					if (h % 32 == 0) usleep(5000);
				}
		}
		char buf[2048], ip[INET_ADDRSTRLEN];
		BOOL maybe = NO;
		for (double end = CACurrentMediaTime() + 0.3; !ok && CACurrentMediaTime() < end;) {
			struct pollfd p[2] = {{s, POLLIN}, {b, POLLIN}};
			if (poll(p, 2, 50) <= 0) continue;
			BOOL got = NO;
			for (int i = 0; i < 2 && !ok; i++) {
				struct sockaddr_in from;
				socklen_t fl = sizeof from;
				ssize_t r = recvfrom(p[i].fd, buf, sizeof buf - 1, 0, (void *)&from, &fl);
				if (r <= 0) continue;
				got = YES;
				buf[r] = 0;
				inet_ntop(AF_INET, &from.sin_addr, ip, sizeof ip);
				int w = weighAnswer(buf, ip, known, mine, out);
				maybe = maybe || w == 1;
				ok = w == 2;
			}
			if (!got) usleep(20000);
		}
		ok = ok || maybe;
	}
	close(b);
	close(s);
	return ok;
}

// The known address and a broadcast. Not every PS5 answers broadcasts, so with `sweep` neighbouring addresses are asked once too.
BOOL findPS5(const char *known, const char *mine, BOOL sweep, Found *out) {
	Net net[4];
	int nets = homeNets(net, 4);
	if (known && !strncmp(known, "127.", 4)) nets = 0; // test against a fake console: do not touch the real network
	if (!nets && !(known && known[0])) {
		LogLine(@"the Mac is not on a home network");
		return NO;
	}
	return look(known, mine, sweep, net, nets, out);
}

BOOL askPS5(const char *ip, const char *mine, Found *out) { return ip[0] && look(ip, mine, NO, NULL, 0, out); }

BOOL lookUp(const char *name, char ip[16]) {
	struct addrinfo want = {.ai_family = AF_INET, .ai_socktype = SOCK_DGRAM}, *all = NULL;
	if (!name || getaddrinfo(name, NULL, &want, &all) || !all) return NO;
	BOOL ok = inet_ntop(AF_INET, &((struct sockaddr_in *)all->ai_addr)->sin_addr, ip, 16) != NULL;
	freeaddrinfo(all);
	return ok;
}

// Only a linked account can wake the PS5: the packet carries its key. The PS5 settings must allow it too.
BOOL wakePS5(const char *ip, NSData *registKey) {
	char key[17] = {0}, *end = NULL;
	if (registKey.length != 16) return NO;
	memcpy(key, registKey.bytes, 16);
	uint64_t cred = strtoull(key, &end, 16);
	if (end == key || *end) return NO;
	struct sender {
		ChiakiLog quiet;
		ChiakiDiscovery way;
	} *s = calloc(1, sizeof *s);
	chiaki_log_init(&s->quiet, 0, NULL, NULL); // the library prints the packet with the key, which must not reach the log
	if (chiaki_discovery_init(&s->way, &s->quiet, AF_INET) != CHIAKI_ERR_SUCCESS) {
		free(s);
		return NO;
	}
	BOOL ok = chiaki_discovery_wakeup(&s->quiet, &s->way, ip, cred, true) == CHIAKI_ERR_SUCCESS;
	// With a VPN on, macOS holds the packet until the VPN has looked at it, and a socket closed at once takes the packet with it
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_global_queue(0, 0), ^{
		chiaki_discovery_fini(&s->way);
		free(s);
	});
	return ok;
}
double gWakeWait = 45; // how many seconds to wait for the PS5 to wake up
