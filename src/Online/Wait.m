// What chiaki-ng's internet part needs from libevent, and answers for what ConsoleShift leaves out: ports opened by the router (miniupnpc)
// and the library's own repair of a server's certificate, which macOS does by itself.
#import <Foundation/Foundation.h>
#include <netinet/in.h>
#include <poll.h>
#include <event2/event.h>
#include <miniupnpc/miniupnpc.h>
#include <miniupnpc/upnpcommands.h>
#include <miniupnpc/upnperrors.h>
#include <curl/curl.h>
#include <chiaki/remote/holepunch.h>
#include <chiaki/time.h>
#import "Web.h"

#pragma mark - libevent: waiting on many sockets at once

struct event {
	struct event_base *base;
	struct event *next;
	int fd;
	event_callback_fn call;
	void *user;
};
struct event_base {
	struct event *first;
	double until; // the wait ends then, 0 = nobody has asked for an end
	BOOL enough;
	int round; // see webStop
};

static double clockNow(void) { return chiaki_time_now_monotonic_us() / 1e6; }

struct event_base *event_base_new(void) {
	struct event_base *b = calloc(1, sizeof(*b));
	if (b) b->round = webRound();
	return b;
}

void event_base_free(struct event_base *b) { free(b); }

int event_base_loopexit(struct event_base *b, const struct timeval *after) {
	if (after)
		b->until = clockNow() + after->tv_sec + after->tv_usec / 1e6;
	else
		b->enough = YES;
	return 0;
}

int event_base_dispatch(struct event_base *b) {
	nfds_t n = 0;
	for (struct event *e = b->first; e; e = e->next) n++;
	struct pollfd *p = calloc(n + 1, sizeof(*p));
	if (!p) return -1;
	int answer = 0;
	b->enough = NO;
	while (!b->enough) {
		nfds_t i = 0;
		for (struct event *e = b->first; e; e = e->next) p[i++] = (struct pollfd){e->fd, POLLIN, 0};
		double left = b->until ? b->until - clockNow() : 1;
		int ready = left > 0 ? poll(p, n, (int)ceil(MIN(left, 0.2) * 1000)) : 0;
		// The library looks for a way for up to 10 s without asking whether the user still wants it
		if ((ready < 0 && errno != EINTR) || b->round != webRound()) {
			answer = -1;
			break;
		}
		i = 0;
		// As with libevent, everything that is ready gets its call, also after one of them has asked for the end
		for (struct event *e = b->first, *next; ready > 0 && e; e = next, i++) {
			next = e->next;
			if (p[i].revents & POLLNVAL)
				e->fd = -1; // closed meanwhile, nobody waits for it any more
			else if (p[i].revents)
				e->call(e->fd, EV_READ, e->user);
		}
		if (b->until && clockNow() >= b->until) break;
	}
	b->until = 0;
	free(p);
	return answer;
}

struct event *event_new(struct event_base *b, evutil_socket_t fd, short what, event_callback_fn call, void *user) {
	struct event *e = calloc(1, sizeof(*e));
	if (e) *e = (struct event){b, NULL, fd, call, user};
	return e;
}

int event_add(struct event *e, const struct timeval *after) {
	e->next = e->base->first;
	e->base->first = e;
	return 0;
}

void event_free(struct event *e) {
	if (!e) return;
	for (struct event **at = &e->base->first; *at; at = &(*at)->next) {
		if (*at != e) continue;
		*at = e->next;
		break;
	}
	free(e);
}

#pragma mark - miniupnpc: no router found

struct UPNPDev *upnpDiscover(int ms, const char *card, const char *socket, int port, int ipv6, unsigned char ttl, int *error) {
	if (error) *error = -1;
	return NULL;
}
void freeUPNPDevlist(struct UPNPDev *list) {}
int UPNP_GetValidIGD(struct UPNPDev *list, struct UPNPUrls *urls, struct IGDdatas *data, char *inside, int size, char *outside,
                     int outsideSize) {
	return 0;
}
int UPNP_GetExternalIPAddress(const char *url, const char *service, char *address) { return -1; }
int UPNP_AddPortMapping(const char *url, const char *service, const char *outside, const char *inside, const char *client, const char *what,
                        const char *protocol, const char *host, const char *seconds) {
	return -1;
}
int UPNP_DeletePortMapping(const char *url, const char *service, const char *outside, const char *protocol, const char *host) { return -1; }
const char *strupnperror(int error) { return "not used"; }

#pragma mark - aia.c of the library: the repair is off, only the question whether to stop is real

#include "aia.h"

ChiakiErrorCode chiaki_aia_init(void) { return CHIAKI_ERR_SUCCESS; }
void chiaki_aia_fini(void) {}
size_t chiaki_aia_blob_len(void) { return 0; }
uint32_t chiaki_aia_blob_generation(void) { return 0; }
char *chiaki_aia_blob_take(size_t *length) { return NULL; }
char *chiaki_aia_blob_with_ca(FILE *file, size_t *length) { return NULL; }
bool chiaki_aia_blob_add_pem(const char *pem, size_t length) { return false; }
bool chiaki_aia_peek_leaf(const char *host, uint8_t **der, size_t *length, ChiakiLog *log, const ChiakiAiaControl *control) {
	return false;
}
ChiakiErrorCode chiaki_aia_recover(const uint8_t *leaf, size_t leafLength, char **pem, size_t *length, ChiakiLog *log,
                                   const ChiakiAiaControl *control) {
	return CHIAKI_ERR_UNKNOWN;
}
bool chiaki_aia_should_stop(const ChiakiAiaControl *c) {
	return c && ((c->canceled && c->canceled(c->user)) || (c->deadline_ms && chiaki_time_now_monotonic_ms() >= c->deadline_ms));
}
