// The calls of miniupnpc that chiaki-ng's holepunch.c makes, and nothing else. ConsoleShift does not ask the router to open ports, so what stands
// behind them in src/Online/Wait.m only says that no router was found.
#pragma once

#include <stddef.h>

#define MINIUPNPC_API_VERSION 18
#define UPNPDISCOVER_SUCCESS 0

struct UPNPDev;
struct UPNPUrls {
	char *controlURL;
};
struct IGDdatas_service {
	char servicetype[1];
};
struct IGDdatas {
	struct IGDdatas_service first;
};

struct UPNPDev *upnpDiscover(int ms, const char *card, const char *socket, int port, int ipv6, unsigned char ttl, int *error);
void freeUPNPDevlist(struct UPNPDev *list);
int UPNP_GetValidIGD(struct UPNPDev *list, struct UPNPUrls *urls, struct IGDdatas *data, char *inside, int size, char *outside, int outsideSize);
