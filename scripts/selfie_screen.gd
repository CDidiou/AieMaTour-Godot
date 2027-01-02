extends Control
# « Mon selfie » (comptes) : date de naissance, envoi d'une photo avec accord,
# réponse aux portraits proposés, accord serveur de jeu par serveur de jeu et
# effacement. Tout vient du serveur de joueurs ; rien n'est gardé sur l'appareil.

signal closed()
signal session_refused()
signal erased() # les portraits en cache ne valent plus rien

const ApiClient := preload("res://scripts/network/api_client.gd")
const PlayersClient := preload("res://scripts/network/players_client.gd")
const ThemeStore := preload("res://scripts/theme_store.gd")
const WIDTH := 340
const PHOTO_MAX := 12 * 1024 * 1024 # octets, comme le serveur
const ANSWER_MAX := 65536
const TIMEOUT := 15.0
const UPLOAD_TIMEOUT := 90.0
const CONSENT := "Ma photo sera conservée 90 jours sur le serveur de joueurs. " \
		+ "L'administrateur la confiera à un service d'intelligence artificielle extérieur " \
		+ "pour en tirer mes portraits. Rien n'est montré aux autres sans mon accord, " \
		+ "et je peux tout effacer ici à tout moment."
const CONSENT_VERSION := 1 # du texte ci-dessus
const NAMES := {"golem": "Golem", "ninja": "Ninja", "archer": "Archer",
		"dragon": "Dragon", "pirate": "Pirate", "mage": "Mage"}

var state := {} # réponse de « /v1/moi/amusant » ; vide tant qu'elle manque
var busy := false
var message := ""
var consent: CheckBox
var choose_button: Button
var birth_input: LineEdit
var erase_button: Button

var _url := ""
var _session := ""
var _images := {} # empreinte -> texture
var _column: VBoxContainer
var _dialog: FileDialog
var _web_picked: JavaScriptObject # gardé tant que le navigateur peut répondre
var _consented := false
var _confirming := false # effacement : un second appui le confirme


func setup(base_url: String, session: String) -> void:
	_url = base_url
	_session = session


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color(0.09, 0.141, 0.227)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	_column = VBoxContainer.new()
	_column.custom_minimum_size = Vector2(WIDTH, 0)
	_column.add_theme_constant_override("separation", 14)
	center.add_child(_column)
	refresh()


# Relit tout : l'administrateur a pu proposer des portraits.
func refresh() -> void:
	busy = true
	_render()
	var answer := await _call(HTTPClient.METHOD_GET, "/v1/moi/amusant")
	if not _accepted(answer, 200):
		busy = false
		_render()
		return
	var data: Variant = JSON.parse_string(answer[1].get_string_from_utf8())
	if not _is_state(data):
		message = "Réponse du serveur de joueurs inattendue"
		busy = false
		_render()
		return
	state = data
	for portrait in state["portraits"]:
		var sha: String = portrait["sha256"]
		if _images.has(sha):
			continue
		var file := await _call(HTTPClient.METHOD_GET, "/v1/moi/portraits/" + sha)
		var image := Image.new()
		if not file.is_empty() and file[0] == 200 and image.load_webp_from_buffer(file[1]) == OK:
			_images[sha] = ImageTexture.create_from_image(image)
	busy = false
	_render()


func declare_birthdate() -> void:
	var day := PlayersClient.parse_birthdate(birth_input.text)
	if day == "":
		message = "Date attendue : JJ/MM/AAAA"
		_render()
		return
	await _act(HTTPClient.METHOD_PUT, "/v1/moi/date-naissance", {"date_naissance": day},
			"Date enregistrée")


func send_photo(bytes: PackedByteArray) -> void:
	if busy or not _consented:
		return
	if bytes.is_empty():
		message = "Photo illisible"
		_render()
		return
	if bytes.size() > PHOTO_MAX:
		message = "Photo trop lourde (12 Mo au plus)"
		_render()
		return
	busy = true
	message = "Envoi de la photo…"
	_render()
	var answer := await _call(HTTPClient.METHOD_PUT,
			"/v1/moi/selfie?consentement=%d" % CONSENT_VERSION, bytes,
			"application/octet-stream", UPLOAD_TIMEOUT)
	if _accepted(answer, 204):
		message = "Photo envoyée. Vos portraits apparaîtront ici quand ils seront prêts."
		_consented = false
		await refresh()
		return
	busy = false
	_render()


func respond(personnage: String, sha: String, accepted: bool) -> void:
	await _act(HTTPClient.METHOD_POST, "/v1/moi/portraits/" + personnage,
			{"sha256": sha, "accepte": accepted},
			"Portrait accepté" if accepted else "Portrait refusé")


func authorize(instance_id: String, allowed: bool) -> void:
	await _act(HTTPClient.METHOD_PUT,
			"/v1/moi/serveurs/%s/portraits" % instance_id.uri_encode(), {"autorise": allowed},
			"Accord enregistré" if allowed else "Accord retiré")


# Deux appuis : le premier demande confirmation.
func erase() -> void:
	if not _confirming:
		_confirming = true
		_render()
		return
	_confirming = false
	busy = true
	# Avant la demande : quitter l'écran ou perdre la réponse ne garde aucun visage.
	erased.emit()
	_render()
	var answer := await _call(HTTPClient.METHOD_DELETE, "/v1/moi/selfie")
	if _accepted(answer, 204):
		message = "Selfie et portraits effacés"
		_images.clear()
		await refresh()
		return
	busy = false
	_render()


# Une demande sans réponse attendue, puis tout est relu.
func _act(method: HTTPClient.Method, path: String, body: Dictionary, done: String) -> void:
	if busy:
		return
	busy = true
	_render()
	var answer := await _call(method, path, JSON.stringify(body).to_utf8_buffer(),
			"application/json")
	if _accepted(answer, 204):
		message = done
	# Relu aussi après un refus : la proposition affichée a pu changer.
	var kept := message
	await refresh()
	message = kept
	_render()


# [statut, corps] ; vide si le serveur de joueurs est injoignable.
func _call(method: HTTPClient.Method, path: String, body := PackedByteArray(),
		content_type := "", timeout := TIMEOUT) -> Array:
	var request := HTTPRequest.new()
	request.timeout = timeout
	request.max_redirects = 0 # une photo et une session ne partent pas ailleurs
	request.body_size_limit = ANSWER_MAX
	add_child(request)
	var headers := PackedStringArray(["X-AieMaTour-Version: " + ApiClient.client_version(),
			"Authorization: Bearer " + _session])
	if content_type != "":
		headers.append("Content-Type: " + content_type)
	if request.request_raw(_url + path, headers, method, body) != OK:
		request.queue_free()
		await get_tree().process_frame
		return []
	var response: Array = await request.request_completed
	request.queue_free()
	if response[0] != HTTPRequest.RESULT_SUCCESS:
		return []
	return [response[1], response[3]]


# Vrai si la réponse a le statut attendu ; sinon le dit.
func _accepted(answer: Array, expected: int) -> bool:
	if answer.is_empty():
		message = "Serveur de joueurs injoignable"
		return false
	if answer[0] == expected:
		return true
	if answer[0] == 401:
		session_refused.emit()
		return false
	var data: Variant = JSON.parse_string(answer[1].get_string_from_utf8())
	message = str(data.get("message", "")) if data is Dictionary else ""
	if message == "":
		message = "Demande refusée (%d)" % answer[0]
	return false


static func _is_state(data: Variant) -> bool:
	if not (data is Dictionary and data.get("majeur") is bool \
			and data.get("portraits") is Array and data.get("serveurs") is Array):
		return false
	var portraits_ok: bool = data["portraits"].all(func(p): return p is Dictionary \
			and p.get("personnage") in NAMES and p.get("etat") in ["propose", "accepte"] \
			and str(p.get("sha256")).is_valid_hex_number() and str(p.get("sha256")).length() == 64)
	return portraits_ok and data["serveurs"].all(func(s): return s is Dictionary \
			and s.get("instance_id") is String and s.get("nom") is String \
			and s.get("autorise") is bool)


func _render() -> void:
	for child in _column.get_children():
		_column.remove_child(child)
		child.queue_free()
	consent = null
	choose_button = null
	birth_input = null
	erase_button = null
	var title := _label("Mon selfie", 36)
	_column.add_child(title)
	ThemeStore.apply_title(title)
	if message != "":
		_column.add_child(_label(message, 18))

	if state.is_empty():
		if busy:
			_column.add_child(_label("Chargement…", 18))
		else:
			_column.add_child(_button("Réessayer", refresh))
	elif state.get("date_naissance") == null:
		_render_birthdate()
	else:
		_render_photo()
		_render_portraits()
		_render_servers()
		_render_erase()
	_column.add_child(_button("Retour", func(): closed.emit(), true))


func _render_birthdate() -> void:
	_column.add_child(_label("Seul un joueur majeur peut envoyer un selfie. "
			+ "Votre date de naissance n'est demandée qu'une fois.", 18))
	birth_input = LineEdit.new()
	birth_input.placeholder_text = "JJ/MM/AAAA"
	birth_input.max_length = 10
	birth_input.custom_minimum_size = Vector2(0, 52)
	birth_input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	birth_input.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_column.add_child(birth_input)
	_column.add_child(_button("Enregistrer la date", declare_birthdate))


func _render_photo() -> void:
	var selfie: Variant = state.get("selfie")
	if selfie is Dictionary:
		_column.add_child(_label("Photo envoyée le %s, effacée le %s." % [
				_day(selfie.get("depose_le")), _day(selfie.get("efface_le"))], 18))
	if not state["majeur"]:
		_column.add_child(_label("L'envoi d'un selfie est réservé aux majeurs. "
				+ "Le mode amusant reste disponible.", 18))
		return
	if int(state.get("consentement", 0)) != CONSENT_VERSION:
		_column.add_child(_label("Mettez le jeu à jour pour envoyer une photo.", 18))
		return
	_column.add_child(_label(CONSENT, 16))
	consent = CheckBox.new()
	consent.text = "J'accepte"
	consent.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	consent.custom_minimum_size = Vector2(0, 48)
	consent.add_theme_font_size_override("font_size", 22)
	consent.set_pressed_no_signal(_consented)
	consent.disabled = busy
	consent.toggled.connect(func(pressed: bool):
		_consented = pressed
		choose_button.disabled = not pressed or busy)
	_column.add_child(consent)
	choose_button = _button("Envoyer une autre photo" if selfie is Dictionary else "Choisir une photo",
			_choose)
	choose_button.disabled = busy or not _consented
	_column.add_child(choose_button)


func _render_portraits() -> void:
	var portraits: Array = state["portraits"]
	if portraits.is_empty():
		if state.get("selfie") is Dictionary:
			_column.add_child(_label("Vos portraits ne sont pas encore prêts.", 18))
			_column.add_child(_button("Actualiser", refresh))
		return
	_column.add_child(_label("Mes portraits", 24))
	for portrait in portraits:
		var proposed: bool = portrait["etat"] == "propose"
		_column.add_child(_label(NAMES[portrait["personnage"]]
				+ (" : proposé" if proposed else " : accepté"), 20))
		var image := TextureRect.new()
		image.texture = _images.get(portrait["sha256"])
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		image.custom_minimum_size = Vector2(160, 160)
		_column.add_child(image)
		if not proposed or not state["majeur"]:
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		for choice in [["Accepter", true], ["Refuser", false]]:
			var button := _button(choice[0],
					respond.bind(portrait["personnage"], portrait["sha256"], choice[1]))
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			button.disabled = busy or not image.texture # pas de réponse sans avoir vu
			row.add_child(button)
		_column.add_child(row)


func _render_servers() -> void:
	var accepted: bool = state["portraits"].any(func(p): return p["etat"] == "accepte")
	var servers: Array = state["serveurs"].filter(
			func(s): return s["autorise"] or (accepted and state["majeur"]))
	if servers.is_empty():
		return
	_column.add_child(_label("Où montrer mes portraits", 24))
	_column.add_child(_label("Tous les comptes d'un serveur coché pourront voir les portraits "
			+ "que l'administrateur y choisira.", 16))
	for server in servers:
		var box := CheckBox.new()
		box.text = server["nom"]
		box.clip_text = true
		box.custom_minimum_size = Vector2(0, 48)
		box.add_theme_font_size_override("font_size", 22)
		box.set_pressed_no_signal(server["autorise"])
		box.disabled = busy
		box.toggled.connect(func(pressed: bool): authorize(server["instance_id"], pressed))
		_column.add_child(box)


func _render_erase() -> void:
	var something: bool = state.get("selfie") is Dictionary or not state["portraits"].is_empty() \
			or state["serveurs"].any(func(s): return s["autorise"])
	if not something:
		return
	if _confirming:
		_column.add_child(_label("Votre photo et vos portraits seront effacés, "
				+ "et vous ne paraîtrez plus sur aucun serveur.", 18))
	erase_button = _button("Confirmer l'effacement" if _confirming
			else "Effacer mon selfie et mes portraits", erase)
	_column.add_child(erase_button)
	if _confirming:
		_column.add_child(_button("Annuler", func():
			_confirming = false
			_render()))


# Un navigateur ne laisse pas Godot parcourir les fichiers : c'est la page qui demande.
const WEB_PICKER := """
window.aiematourPickPhoto = function (done) {
	const input = document.createElement('input');
	input.type = 'file';
	input.accept = 'image/jpeg,image/png,image/webp';
	input.onchange = function () {
		if (input.files.length) input.files[0].arrayBuffer().then(done);
	};
	input.click();
};
"""


func _choose() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval(WEB_PICKER, true)
		_web_picked = JavaScriptBridge.create_callback(func(args: Array):
			send_photo(JavaScriptBridge.js_buffer_to_packed_byte_array(args[0])))
		JavaScriptBridge.get_interface("window").aiematourPickPhoto(_web_picked)
		return
	if _dialog == null:
		_dialog = FileDialog.new()
		_dialog.title = "Choisir une photo"
		_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_dialog.access = FileDialog.ACCESS_FILESYSTEM # exigé par le sélecteur d'Android
		_dialog.use_native_dialog = true
		_dialog.filters = PackedStringArray(["*.jpg,*.jpeg,*.png,*.webp;Photos;image/jpeg,image/png,image/webp"])
		_dialog.file_selected.connect(func(path: String):
			send_photo(FileAccess.get_file_as_bytes(path)))
		add_child(_dialog)
	_dialog.popup_centered_ratio(0.9)


# « 2026-12-31T… » devient « 31/12/2026 ».
static func _day(date: Variant) -> String:
	var parts := str(date).get_slice("T", 0).split("-")
	return "%s/%s/%s" % [parts[2], parts[1], parts[0]] if parts.size() == 3 else "?"


func _label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(WIDTH, 0)
	label.add_theme_font_size_override("font_size", font_size)
	return label


# « always » : reste utilisable pendant une demande.
func _button(text: String, action: Callable, always := false) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 60)
	button.add_theme_font_size_override("font_size", 22)
	button.disabled = busy and not always
	button.pressed.connect(action)
	return button
