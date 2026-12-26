// Stand-ins for the internet part of chiaki-ng (PSN sign-in, NAT traversal, curl).
// ConsoleShift works on the home network only, so these are never called: holepunch_session is always NULL.
#include <netinet/in.h>
#include <chiaki/remote/holepunch.h>
#include <string.h>

ChiakiErrorCode chiaki_aia_init(void) { return CHIAKI_ERR_SUCCESS; }
void chiaki_aia_fini(void) {}

ChiakiHolepunchRegistInfo chiaki_get_regist_info(ChiakiHolepunchSession session)
{
	ChiakiHolepunchRegistInfo info;
	(void)session;
	memset(&info, 0, sizeof(info));
	return info;
}
void chiaki_get_ps_selected_addr(ChiakiHolepunchSession session, char *ps_ip) { (void)session; ps_ip[0] = 0; }
uint16_t chiaki_get_ps_ctrl_port(ChiakiHolepunchSession session) { (void)session; return 0; }
chiaki_socket_t *chiaki_get_holepunch_sock(ChiakiHolepunchSession session, ChiakiHolepunchPortType type) { (void)session; (void)type; return NULL; }
ChiakiErrorCode holepunch_session_create_offer(ChiakiHolepunchSession session) { (void)session; return CHIAKI_ERR_UNKNOWN; }
ChiakiErrorCode chiaki_holepunch_session_punch_hole(ChiakiHolepunchSession session, ChiakiHolepunchPortType type) { (void)session; (void)type; return CHIAKI_ERR_UNKNOWN; }
void chiaki_holepunch_session_fini(ChiakiHolepunchSession session) { (void)session; }
