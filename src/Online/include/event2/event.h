// The calls of libevent that chiaki-ng's holepunch.c makes, and nothing else. What stands behind them is src/Online/Wait.m.
#pragma once

#include <sys/time.h>

typedef int evutil_socket_t;
typedef void (*event_callback_fn)(evutil_socket_t, short, void *);

struct event_base;
struct event;

#define EV_READ 0x02
#define EV_PERSIST 0x10

struct event_base *event_base_new(void);
void event_base_free(struct event_base *b);
int event_base_dispatch(struct event_base *b);
int event_base_loopexit(struct event_base *b, const struct timeval *after);
struct event *event_new(struct event_base *b, evutil_socket_t fd, short what, event_callback_fn call, void *user);
int event_add(struct event *e, const struct timeval *after);
void event_free(struct event *e);
