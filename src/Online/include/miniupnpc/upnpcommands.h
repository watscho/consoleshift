// See miniupnpc.h.
#pragma once

#define UPNPCOMMAND_SUCCESS 0

int UPNP_GetExternalIPAddress(const char *url, const char *service, char *address);
int UPNP_AddPortMapping(const char *url, const char *service, const char *outside, const char *inside, const char *client, const char *what,
	const char *protocol, const char *host, const char *seconds);
int UPNP_DeletePortMapping(const char *url, const char *service, const char *outside, const char *protocol, const char *host);
