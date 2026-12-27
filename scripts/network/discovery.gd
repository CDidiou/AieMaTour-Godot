extends Node
# Recherche des serveurs sur le réseau local (UDP) : une demande diffusée, chaque
# serveur répond au seul demandeur. Format : contracts/schemas/decouverte/.

signal updated(servers: Array) # à chaque nouveau serveur : {id, nom, adresse, port, version}
signal finished(servers: Array)

const PORT := 8765 # « decouverte.port » du contrat
const SERVICE := "aiematour"
const MAX_DATAGRAM := 512
const DURATION := 1.5 # secondes d'écoute
const RESEND_AT := 0.5 # seconde demande : un datagramme UDP peut se perdre

var port := PORT # modifiable par les tests
var _udp: PacketPeerUDP
var _servers := {} # id -> serveur
var _elapsed := 0.0
var _resent := false


func _ready() -> void:
	set_process(_udp != null)


func is_searching() -> bool:
	return _udp != null


func search() -> void:
	stop()
	_servers = {}
	_elapsed = 0.0
	_resent = false
	_udp = PacketPeerUDP.new()
	if _udp.bind(0, "0.0.0.0") != OK:
		_udp = null
		finished.emit([])
		return
	_udp.set_broadcast_enabled(true) # sur Android : CHANGE_WIFI_MULTICAST_STATE
	_send()
	set_process(true)


func stop() -> void:
	if _udp != null:
		_udp.close()
		_udp = null
	set_process(false)


func _send() -> void:
	var request := JSON.stringify({"service": SERVICE, "type": "recherche"}).to_utf8_buffer()
	for address in targets(IP.get_local_addresses()):
		if _udp.set_dest_address(address, port) == OK:
			_udp.put_packet(request) # une interface sans réseau échoue : sans conséquence


# Diffusion générale, celle de chaque réseau privé (supposé en /24 : Windows
# n'envoie la générale que par une seule interface) et ce PC.
static func targets(local_addresses: PackedStringArray) -> PackedStringArray:
	var result := PackedStringArray(["255.255.255.255", "127.0.0.1"])
	for address in local_addresses:
		var parts := address.split(".")
		if parts.size() != 4 or not _is_private(parts):
			continue
		var broadcast := "%s.%s.%s.255" % [parts[0], parts[1], parts[2]]
		if not result.has(broadcast):
			result.append(broadcast)
	return result


static func _is_private(parts: PackedStringArray) -> bool:
	var first := int(parts[0])
	var second := int(parts[1])
	return first == 10 or (first == 192 and second == 168) \
			or (first == 172 and second >= 16 and second <= 31)


func _process(delta: float) -> void:
	while _udp != null and _udp.get_available_packet_count() > 0:
		var data := _udp.get_packet()
		if _add(data, _udp.get_packet_ip()):
			updated.emit(_servers.values())
	if _udp == null:
		return
	_elapsed += delta
	if not _resent and _elapsed >= RESEND_AT:
		_resent = true
		_send()
	if _elapsed >= DURATION:
		stop()
		finished.emit(_servers.values())


# Préférence entre les adresses d'un même serveur : réseau privé, puis ce PC,
# puis le reste, et en dernier 169.254.x.x (interface sans adresse attribuée).
static func rank(address: String) -> int:
	var parts := address.split(".")
	if parts.size() == 4 and _is_private(parts):
		return 3
	if address.begins_with("127."):
		return 2
	return 0 if address.begins_with("169.254.") else 1


# Vrai si la liste a changé. Un datagramme qui n'est pas une annonce est ignoré.
func _add(data: PackedByteArray, address: String) -> bool:
	if data.size() > MAX_DATAGRAM:
		return false
	var json := JSON.new() # sans message d'erreur sur un datagramme étranger
	if json.parse(data.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return false
	var message: Dictionary = json.data
	if message.get("service") != SERVICE or message.get("type") != "annonce":
		return false
	var id = message.get("id")
	var server_name = message.get("nom")
	var server_port = message.get("port")
	var version = message.get("version_protocole")
	if not (id is String and server_name is String and version is String and server_port is float):
		return false
	if server_port < 1 or server_port > 65535:
		return false
	# Un serveur répond une fois par interface : une seule ligne, avec la
	# meilleure adresse.
	if _servers.has(id) and rank(address) <= rank(_servers[id]["adresse"]):
		return false
	_servers[id] = {"id": id, "nom": server_name, "adresse": address,
			"port": int(server_port), "version": version}
	return true
