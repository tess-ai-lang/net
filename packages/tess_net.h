#ifndef TESS_TESS_NET_H
#define TESS_TESS_NET_H

#include "../tess_abi.h"

/* abi-version: 1; hash: fnv1a64:0ac9740506544343 */
TessStatus tess_net_addr_to_string(TessStrView ip, int64_t port, TessString* *out_ret);
TessStatus tess_net_bytes_to_string(TessSliceView data, TessString* *out_ret);
TessStatus tess_net_current_platform(TessString* *out_ret);
TessStatus tess_net_default_backlog(int64_t *out_ret);
TessStatus tess_net_is_address_in_use(TessStrView message, uint8_t *out_ret);
TessStatus tess_net_is_closed(TessStrView message, uint8_t *out_ret);
TessStatus tess_net_is_connection_refused(TessStrView message, uint8_t *out_ret);
TessStatus tess_net_is_connection_reset(TessStrView message, uint8_t *out_ret);
TessStatus tess_net_is_error_kind(TessStrView message, TessStrView kind, uint8_t *out_ret);
TessStatus tess_net_is_host_not_found(TessStrView message, uint8_t *out_ret);
TessStatus tess_net_is_invalid_argument(TessStrView message, uint8_t *out_ret);
TessStatus tess_net_is_permission_denied(TessStrView message, uint8_t *out_ret);
TessStatus tess_net_is_platform_supported(uint8_t *out_ret);
TessStatus tess_net_is_timeout(TessStrView message, uint8_t *out_ret);
TessStatus tess_net_is_would_block(TessStrView message, uint8_t *out_ret);
TessStatus tess_net_listener_accept(int64_t handle, int64_t *out_ret);
TessStatus tess_net_listener_accept_timeout(int64_t handle, int64_t timeout_ms, int64_t *out_ret);
TessStatus tess_net_listener_close(int64_t handle);
TessStatus tess_net_listener_is_closed(int64_t handle, uint8_t *out_ret);
TessStatus tess_net_listener_local_addr(int64_t handle, TessString* *out_ret);
TessStatus tess_net_listener_local_port(int64_t handle, int64_t *out_ret);
TessStatus tess_net_listener_set_nonblocking(int64_t handle, uint8_t enabled);
TessStatus tess_net_max_buffer_size(int64_t *out_ret);
TessStatus tess_net_package_name(TessString* *out_ret);
TessStatus tess_net_package_platform(TessString* *out_ret);
TessStatus tess_net_package_version(TessString* *out_ret);
TessStatus tess_net_payload_bytes(int64_t handle, TessArray* *out_ret);
TessStatus tess_net_payload_from_bytes(TessSliceView data, int64_t *out_ret);
TessStatus tess_net_payload_len(int64_t handle, int64_t *out_ret);
TessStatus tess_net_payload_release(int64_t handle);
TessStatus tess_net_payload_text(int64_t handle, TessString* *out_ret);
TessStatus tess_net_resolve(TessStrView host, int64_t port, TessString* *out_ret);
TessStatus tess_net_resolve_count(TessStrView host, int64_t port, int64_t *out_ret);
TessStatus tess_net_stream_close(int64_t handle);
TessStatus tess_net_stream_is_closed(int64_t handle, uint8_t *out_ret);
TessStatus tess_net_stream_local_addr(int64_t handle, TessString* *out_ret);
TessStatus tess_net_stream_local_port(int64_t handle, int64_t *out_ret);
TessStatus tess_net_stream_peer_addr(int64_t handle, TessString* *out_ret);
TessStatus tess_net_stream_peer_port(int64_t handle, int64_t *out_ret);
TessStatus tess_net_stream_read(int64_t handle, int64_t max_len, int64_t *out_ret);
TessStatus tess_net_stream_read_exact(int64_t handle, int64_t len, int64_t *out_ret);
TessStatus tess_net_stream_read_exact_timeout(int64_t handle, int64_t len, int64_t timeout_ms, int64_t *out_ret);
TessStatus tess_net_stream_read_text(int64_t handle, int64_t max_len, TessString* *out_ret);
TessStatus tess_net_stream_read_text_timeout(int64_t handle, int64_t max_len, int64_t timeout_ms, TessString* *out_ret);
TessStatus tess_net_stream_read_timeout(int64_t handle, int64_t max_len, int64_t timeout_ms, int64_t *out_ret);
TessStatus tess_net_stream_set_keepalive(int64_t handle, uint8_t enabled);
TessStatus tess_net_stream_set_nodelay(int64_t handle, uint8_t enabled);
TessStatus tess_net_stream_set_nonblocking(int64_t handle, uint8_t enabled);
TessStatus tess_net_stream_shutdown(int64_t handle, int64_t mode);
TessStatus tess_net_stream_write(int64_t handle, TessSliceView data, int64_t *out_ret);
TessStatus tess_net_stream_write_all(int64_t handle, TessSliceView data);
TessStatus tess_net_stream_write_all_text(int64_t handle, TessStrView text);
TessStatus tess_net_stream_write_all_timeout(int64_t handle, TessSliceView data, int64_t timeout_ms);
TessStatus tess_net_stream_write_text(int64_t handle, TessStrView text, int64_t *out_ret);
TessStatus tess_net_stream_write_timeout(int64_t handle, TessSliceView data, int64_t timeout_ms, int64_t *out_ret);
TessStatus tess_net_string_to_bytes(TessStrView text, TessArray* *out_ret);
TessStatus tess_net_tcp_connect(TessStrView host, int64_t port, int64_t *out_ret);
TessStatus tess_net_tcp_connect_timeout(TessStrView host, int64_t port, int64_t timeout_ms, int64_t *out_ret);
TessStatus tess_net_tcp_listen(TessStrView host, int64_t port, int64_t *out_ret);
TessStatus tess_net_tcp_listen_with_backlog(TessStrView host, int64_t port, int64_t backlog, int64_t *out_ret);
TessStatus tess_net_udp_bind(TessStrView host, int64_t port, int64_t *out_ret);
TessStatus tess_net_udp_close(int64_t handle);
TessStatus tess_net_udp_connect(TessStrView host, int64_t port, int64_t *out_ret);
TessStatus tess_net_udp_connect_peer(int64_t handle, TessStrView host, int64_t port);
TessStatus tess_net_udp_is_closed(int64_t handle, uint8_t *out_ret);
TessStatus tess_net_udp_last_from_addr(int64_t handle, TessString* *out_ret);
TessStatus tess_net_udp_last_from_ip(int64_t handle, TessString* *out_ret);
TessStatus tess_net_udp_last_from_port(int64_t handle, int64_t *out_ret);
TessStatus tess_net_udp_local_addr(int64_t handle, TessString* *out_ret);
TessStatus tess_net_udp_local_port(int64_t handle, int64_t *out_ret);
TessStatus tess_net_udp_recv(int64_t handle, int64_t max_len, int64_t *out_ret);
TessStatus tess_net_udp_recv_from(int64_t handle, int64_t max_len, int64_t *out_ret);
TessStatus tess_net_udp_recv_from_timeout(int64_t handle, int64_t max_len, int64_t timeout_ms, int64_t *out_ret);
TessStatus tess_net_udp_recv_timeout(int64_t handle, int64_t max_len, int64_t timeout_ms, int64_t *out_ret);
TessStatus tess_net_udp_send(int64_t handle, TessSliceView data, int64_t *out_ret);
TessStatus tess_net_udp_send_timeout(int64_t handle, TessSliceView data, int64_t timeout_ms, int64_t *out_ret);
TessStatus tess_net_udp_send_to(int64_t handle, TessSliceView data, TessStrView host, int64_t port, int64_t *out_ret);
TessStatus tess_net_udp_send_to_timeout(int64_t handle, TessSliceView data, TessStrView host, int64_t port, int64_t timeout_ms, int64_t *out_ret);
TessStatus tess_net_udp_set_broadcast(int64_t handle, uint8_t enabled);
TessStatus tess_net_udp_set_nonblocking(int64_t handle, uint8_t enabled);
TessStatus tess_net_udp_set_reuse_addr(int64_t handle, uint8_t enabled);

#endif
