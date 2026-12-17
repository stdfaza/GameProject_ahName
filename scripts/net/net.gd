extends Node

## Net (autoload): koneksi multiplayer LAN.
## - ENet (UDP) di port 7777. Host = server (juga ikut bermain), maks 4 pemain.
## - Pencarian ruangan otomatis: host menyiarkan paket UDP broadcast tiap 1 detik
##   ke port 7778; pemain yang membuka "JOIN" mendengarkan port itu dan
##   menampilkan semua ruangan di jaringan yang sama (satu WiFi / hotspot).
## - Data lobby: nama, role, dan status ready tiap pemain, disinkronkan host.
## Tidak tersedia di versi web (browser tidak mengizinkan ENet / UDP).

signal lobby_changed
signal joined_lobby
signal join_failed(reason: String)
signal disconnected(reason: String)
signal rooms_changed
signal game_start_requested
signal back_to_lobby_requested
signal player_left(peer_id: int)

const PORT: int = 7777
const DISCOVERY_PORT: int = 7778
const MAX_PLAYERS: int = 4
const GAME_TAG: String = "SCORCHED_LAN_1"
const BROADCAST_INTERVAL: float = 1.0
const ROOM_TIMEOUT: float = 3.5

var active: bool = false
var in_game: bool = false
var players: Dictionary = {}          # peer_id(int) -> {"name", "role", "ready"}
var room_name: String = ""
var rooms: Dictionary = {}            # ip -> {"name", "host", "players", "max", "in_game", "t"}

## Siapa yang memberi damage saat ini (untuk kredit kill di host).
var damage_source_override: int = 0

var _peer = null   # ENetMultiplayerPeer, tidak diberi tipe statis (dibuat lewat ClassDB, lihat _new_enet)
var _bcast: PacketPeerUDP
var _listen: PacketPeerUDP
var _bcast_t: float = 0.0
var _pending_name: String = ""
var _pending_role: String = ""
var _joined: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


# =====================================================================
# STATUS
# =====================================================================

func supported() -> bool:
	return not OS.has_feature("web") and ClassDB.class_exists("ENetMultiplayerPeer")


func _new_enet():
	# Tidak menulis nama kelas ENet langsung: di build web kelas itu tidak ada,
	# dan referensi langsung akan membuat seluruh script gagal dimuat.
	if not supported():
		return null
	return ClassDB.instantiate("ENetMultiplayerPeer")


func is_host() -> bool:
	return active and multiplayer.is_server()


func is_client() -> bool:
	return active and not multiplayer.is_server()


func my_id() -> int:
	return multiplayer.get_unique_id() if active else 1


func damage_source() -> int:
	return damage_source_override if damage_source_override != 0 else my_id()


func sorted_ids() -> Array:
	var ids := players.keys()
	ids.sort()
	return ids


func all_ready() -> bool:
	for id in players:
		if id != 1 and not players[id]["ready"]:
			return false
	return true


func local_ips() -> Array:
	## IPv4 lokal (192.168.x.x, 10.x.x.x, 172.16-31.x.x) untuk ditampilkan di lobby.
	var out: Array = []
	for ip in IP.get_local_addresses():
		var parts := String(ip).split(".")
		if parts.size() != 4:
			continue
		var a := int(parts[0])
		var b := int(parts[1])
		if a == 192 and b == 168 or a == 10 or (a == 172 and b >= 16 and b <= 31):
			out.append(ip)
	return out


# =====================================================================
# HOST / JOIN / LEAVE
# =====================================================================

func host_game(pname: String, role: String) -> int:
	leave()
	_peer = _new_enet()
	if _peer == null:
		return ERR_UNAVAILABLE
	var err: int = _peer.create_server(PORT, MAX_PLAYERS - 1)
	if err != OK:
		_peer = null
		return err
	multiplayer.multiplayer_peer = _peer
	active = true
	in_game = false
	_joined = true
	room_name = "%s's room" % pname
	players = {1: {"name": pname, "role": role, "ready": true}}
	_start_broadcast()
	lobby_changed.emit()
	return OK


func join_game(ip: String, pname: String, role: String) -> int:
	leave()
	_peer = _new_enet()
	if _peer == null:
		return ERR_UNAVAILABLE
	var err: int = _peer.create_client(ip, PORT)
	if err != OK:
		_peer = null
		return err
	multiplayer.multiplayer_peer = _peer
	active = true
	_joined = false
	_pending_name = pname
	_pending_role = role
	return OK


func leave() -> void:
	_stop_broadcast()
	if _peer:
		_peer.close()
		_peer = null
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	active = false
	in_game = false
	_joined = false
	players.clear()
	damage_source_override = 0


# =====================================================================
# LOBBY
# =====================================================================

func set_my_role(role: String) -> void:
	if not active:
		return
	if is_host():
		players[1]["role"] = role
		_broadcast_lobby()
	else:
		_update_me.rpc_id(1, role, players.get(my_id(), {}).get("ready", false))


func set_ready(ready_flag: bool) -> void:
	if is_client():
		_update_me.rpc_id(1, players.get(my_id(), {}).get("role", _pending_role), ready_flag)


func host_start_game() -> void:
	if is_host():
		in_game = true
		_broadcast_lobby()
		_start_game.rpc()


func host_back_to_lobby() -> void:
	if is_host():
		in_game = false
		for id in players:
			if id != 1:
				players[id]["ready"] = false
		_broadcast_lobby()
		_back_to_lobby.rpc()


func _broadcast_lobby() -> void:
	if is_host():
		_sync_lobby.rpc(players, room_name, in_game)
		lobby_changed.emit()


@rpc("any_peer", "call_remote", "reliable")
func _register(pname: String, role: String, tag: String) -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	if tag != GAME_TAG:
		_rejected.rpc_id(id, "Versi game berbeda dengan host.")
		return
	if in_game:
		_rejected.rpc_id(id, "Permainan di ruangan ini sudah dimulai.")
		return
	if players.size() >= MAX_PLAYERS:
		_rejected.rpc_id(id, "Ruangan penuh (maks %d pemain)." % MAX_PLAYERS)
		return
	players[id] = {"name": pname.substr(0, 16), "role": role, "ready": false}
	_broadcast_lobby()


@rpc("any_peer", "call_remote", "reliable")
func _update_me(role: String, ready_flag: bool) -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	if players.has(id):
		players[id]["role"] = role
		players[id]["ready"] = ready_flag
		_broadcast_lobby()


@rpc("authority", "call_remote", "reliable")
func _sync_lobby(p: Dictionary, rname: String, ingame: bool) -> void:
	players = p
	room_name = rname
	in_game = ingame
	lobby_changed.emit()
	if not _joined and players.has(my_id()):
		_joined = true
		joined_lobby.emit()


@rpc("authority", "call_local", "reliable")
func _start_game() -> void:
	in_game = true
	game_start_requested.emit()


@rpc("authority", "call_local", "reliable")
func _back_to_lobby() -> void:
	in_game = false
	back_to_lobby_requested.emit()


@rpc("authority", "call_remote", "reliable")
func _rejected(reason: String) -> void:
	leave()
	join_failed.emit(reason)


# ---------------------------------------------------------------- sinyal ENet

func _on_peer_connected(_id: int) -> void:
	pass                                   # tunggu _register dari klien


func _on_peer_disconnected(id: int) -> void:
	players.erase(id)
	player_left.emit(id)
	if is_host():
		_broadcast_lobby()
	else:
		lobby_changed.emit()


func _on_connected() -> void:
	_register.rpc_id(1, _pending_name, _pending_role, GAME_TAG)


func _on_connection_failed() -> void:
	leave()
	join_failed.emit("Tidak bisa terhubung ke host. Pastikan satu WiFi dan firewall host mengizinkan game ini.")


func _on_server_disconnected() -> void:
	leave()
	disconnected.emit("Koneksi ke host terputus.")


# =====================================================================
# PENCARIAN RUANGAN (UDP BROADCAST)
# =====================================================================

func _start_broadcast() -> void:
	_bcast = PacketPeerUDP.new()
	_bcast.set_broadcast_enabled(true)
	_bcast_t = 0.0


func _stop_broadcast() -> void:
	if _bcast:
		_bcast.close()
		_bcast = null


func start_discovery() -> bool:
	stop_discovery()
	rooms.clear()
	_listen = PacketPeerUDP.new()
	if _listen.bind(DISCOVERY_PORT) != OK:
		_listen = null
		return false                       # port dipakai (mis. dua game di satu laptop)
	return true


func stop_discovery() -> void:
	if _listen:
		_listen.close()
		_listen = null


func _broadcast_targets() -> Array:
	# 255.255.255.255 + alamat broadcast subnet tiap kartu jaringan (lebih andal di Windows)
	var out: Array = ["255.255.255.255"]
	for ip in local_ips():
		var p := String(ip).split(".")
		var b := "%s.%s.%s.255" % [p[0], p[1], p[2]]
		if not b in out:
			out.append(b)
	return out


func _process(delta: float) -> void:
	# host: umumkan ruangan
	if _bcast and is_host():
		_bcast_t -= delta
		if _bcast_t <= 0.0:
			_bcast_t = BROADCAST_INTERVAL
			var msg := JSON.stringify({
				"tag": GAME_TAG, "name": room_name, "host": players.get(1, {}).get("name", "?"),
				"players": players.size(), "max": MAX_PLAYERS, "in_game": in_game,
			}).to_utf8_buffer()
			for target in _broadcast_targets():
				_bcast.set_dest_address(target, DISCOVERY_PORT)
				_bcast.put_packet(msg)

	# pencari: kumpulkan ruangan
	if _listen:
		var changed := false
		var now := Time.get_ticks_msec() / 1000.0
		while _listen.get_available_packet_count() > 0:
			var pkt := _listen.get_packet()
			var ip := _listen.get_packet_ip()
			var data = JSON.parse_string(pkt.get_string_from_utf8())
			if typeof(data) != TYPE_DICTIONARY or data.get("tag", "") != GAME_TAG:
				continue
			data["t"] = now
			if not rooms.has(ip):
				changed = true
			elif rooms[ip]["players"] != data["players"] or rooms[ip]["in_game"] != data["in_game"]:
				changed = true
			rooms[ip] = data
		for ip in rooms.keys():
			if now - float(rooms[ip]["t"]) > ROOM_TIMEOUT:
				rooms.erase(ip)
				changed = true
		if changed:
			rooms_changed.emit()
