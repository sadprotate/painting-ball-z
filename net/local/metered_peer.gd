class_name MeteredPeer
extends MultiplayerPeerExtension
## PBZ-119 (NET-12): development-only measurement of every packet this peer sends. Wraps the local
## ENet peer (`LocalENetProvider`, user argument `--net-meter`, developer mode only) and records the
## size of each packet SceneMultiplayer hands to the transport: RPCs with their headers and
## arguments, exactly what EOSG would receive. ENet fragments large packets, EOS does not (1170
## bytes at most, networking.md), so local ENet runs alone cannot catch an oversized message; with
## the meter they can. Everything else is delegated unchanged to the wrapped peer.
##
## `stats()`: packets and bytes sent; the largest packet per transfer mode; packets above
## `BUDGET` (1170 minus an allowance for EOSG's own header, whose size is not verified here) and
## above the 1170-byte EOS maximum. Each packet above the budget is logged once per size with its
## first bytes, which identify the RPC. Not a game feature: no setting, no UI beyond F3.

const ARG := "--net-meter"
const EOS_PACKET_LIMIT := 1170
## Assumed room for EOSG's packet header (event type, channel, transfer mode): not verified.
const EOSG_HEADER_ALLOWANCE := 8
const BUDGET := EOS_PACKET_LIMIT - EOSG_HEADER_ALLOWANCE

## The wrapped peer (ENetMultiplayerPeer): Session and Builds read its links through unwrap().
var inner: MultiplayerPeer
var sent := 0
var bytes := 0
var over_budget := 0
var over_limit := 0
var largest: Dictionary = {}  # transfer mode -> largest packet in bytes
var _logged_sizes: Dictionary = {}


## True when this run asked for the meter (developer mode only).
static func requested() -> bool:
	return Product.developer_mode() and OS.get_cmdline_user_args().has(ARG)


## The transport peer itself: `peer`, or the peer a MeteredPeer wraps.
static func unwrap(peer: MultiplayerPeer) -> MultiplayerPeer:
	return (peer as MeteredPeer).inner if peer is MeteredPeer else peer


## Every MeteredPeer created in this process (the e2e harness checks them all at the end).
static var all: Array[MeteredPeer] = []


func _init(wrapped: MultiplayerPeer) -> void:
	inner = wrapped
	inner.peer_connected.connect(func(id: int) -> void: peer_connected.emit(id))
	inner.peer_disconnected.connect(func(id: int) -> void: peer_disconnected.emit(id))
	all.append(self)


func stats() -> Dictionary:
	return {sent = sent, bytes = bytes, over_budget = over_budget, over_limit = over_limit, largest = largest.duplicate()}


func describe() -> String:
	var modes := PackedStringArray()
	for mode: int in [TRANSFER_MODE_RELIABLE, TRANSFER_MODE_UNRELIABLE_ORDERED, TRANSFER_MODE_UNRELIABLE]:
		if largest.has(mode):
			modes.append("%s %d B" % [["unreliable", "ordered", "reliable"][mode], int(largest[mode])])
	return "%d packets, %d bytes; largest %s; above %d B: %d; above %d B: %d" % [sent, bytes, ", ".join(modes) if not modes.is_empty() else "none",
		BUDGET, over_budget, EOS_PACKET_LIMIT, over_limit]


## Largest packet and over-budget counts over every MeteredPeer of this process.
static func summary() -> Dictionary:
	var out := {sent = 0, over_budget = 0, over_limit = 0, largest = 0}
	for meter in all:
		out.sent += meter.sent
		out.over_budget += meter.over_budget
		out.over_limit += meter.over_limit
		for size: int in meter.largest.values():
			out.largest = maxi(int(out.largest), size)
	return out


func _put_packet_script(buffer: PackedByteArray) -> Error:
	var size := buffer.size()
	var mode := inner.transfer_mode
	sent += 1
	bytes += size
	largest[mode] = maxi(int(largest.get(mode, 0)), size)
	if size > BUDGET:
		over_budget += 1
		if size > EOS_PACKET_LIMIT:
			over_limit += 1
		if not _logged_sizes.has(size):
			_logged_sizes[size] = true
			AppLog.warn("net", "Packet of %d bytes (budget %d, EOS maximum %d), mode %d, channel %d, starts %s." % [size, BUDGET,
				EOS_PACKET_LIMIT, mode, inner.transfer_channel, buffer.slice(0, 16).hex_encode()])
	return inner.put_packet(buffer)


func _get_packet_script() -> PackedByteArray:
	return inner.get_packet()


func _get_available_packet_count() -> int:
	return inner.get_available_packet_count()


func _get_max_packet_size() -> int:
	return inner.get_max_packet_size()


func _get_packet_channel() -> int:
	return inner.get_packet_channel()


func _get_packet_mode() -> TransferMode:
	return inner.get_packet_mode()


func _get_packet_peer() -> int:
	return inner.get_packet_peer()


func _set_transfer_channel(channel: int) -> void:
	inner.transfer_channel = channel


func _get_transfer_channel() -> int:
	return inner.transfer_channel


func _set_transfer_mode(mode: TransferMode) -> void:
	inner.transfer_mode = mode


func _get_transfer_mode() -> TransferMode:
	return inner.transfer_mode


func _set_target_peer(peer: int) -> void:
	inner.set_target_peer(peer)


func _is_server() -> bool:
	return inner.get_unique_id() == 1


func _poll() -> void:
	inner.poll()


func _close() -> void:
	inner.close()


func _disconnect_peer(peer: int, force: bool) -> void:
	inner.disconnect_peer(peer, force)


func _get_unique_id() -> int:
	return inner.get_unique_id()


func _set_refuse_new_connections(enable: bool) -> void:
	inner.refuse_new_connections = enable


func _is_refusing_new_connections() -> bool:
	return inner.refuse_new_connections


func _is_server_relay_supported() -> bool:
	return inner.is_server_relay_supported()


func _get_connection_status() -> ConnectionStatus:
	return inner.get_connection_status()
