@tool
extends Node
## What pixelart.studio knows: whether this person is signed in, which projects they have, and what is drawn in the
## one they look at, with its files. Nothing here touches the Godot project.

## Something is different from before: signed in or out, other projects, other sprites, no connection.
signal changed

const SITE := "https://pixelart.studio"

var projects: Array[Dictionary] = [] ## those with sprites
var project := "" ## the one looked at
var sprites: Array[Dictionary] = [] ## what is drawn in it, as the site lists it
var files := {} ## a sprite's name -> its files as they belong into a Godot project: {"knight.png": bytes, ...}
var sheets := {} ## a sprite's name -> its picture

var code := "" ## while a sign-in waits for the browser: what both show
var page := "" ## the page that asks there
var looked := false ## since they signed in: before that an empty list says nothing
var offline := false
var said := "" ## a sentence for the person

var _here := false # in the editor
var _key := ""
var _asked := false # for a code
var _stamp := "" # of `sprites` and `files`
var _looking := false
var _again := false
var _all := false


func _enter_tree() -> void:
	_here = true
	_key = _keep().get_value(server(), "key", "")


## Switched off, or the dock is dragged to another side of the editor: Godot drops the questions under way without a word,
## so whoever waits for their answers is told here.
func _exit_tree() -> void:
	_here = false
	for http in get_children():
		if http is HTTPRequest:
			_drop.call_deferred(http)


func _drop(http: HTTPRequest) -> void:
	http.request_completed.emit(HTTPRequest.RESULT_REQUEST_FAILED, 0, PackedStringArray(), PackedByteArray())


func signed_in() -> bool:
	return _key != ""


## Where the site is. Another address only for tests: the editor setting "pixelart_studio/server", which no dialog shows.
static func server() -> String:
	var settings := EditorInterface.get_editor_settings()
	if settings.has_setting("pixelart_studio/server"):
		return str(settings.get_setting("pixelart_studio/server")).trim_suffix("/")
	return SITE


# ---------- signing in: the site gives a code, the person says yes to it in the browser, and we get the key ----------

func sign_in() -> void:
	if _asked: # (pressed twice)
		return
	_asked = true
	said = ""
	var answer := await _ask("/api/app/connect", {"device": _device()})
	_asked = false
	var begun := _json(answer)
	if answer.status != 200 or not str(begun.get("verify_url", "")).begins_with("http"):
		if not offline:
			said = _words(answer)
		changed.emit()
		return
	code = str(begun.code)
	page = str(begun.verify_url)
	changed.emit()
	OS.shell_open(page)
	var mine := code
	while true:
		var pause := Timer.new()
		add_child(pause)
		pause.start(clampf(float(begun.get("interval", 2)), 1, 10))
		await pause.timeout
		pause.queue_free()
		if code != mine: # (cancelled, or begun anew)
			return
		answer = await _ask("/api/app/connect/poll", {"poll_token": str(begun.poll_token)})
		if code != mine or not _here:
			return
		if answer.status == 200:
			_key = str(_json(answer).get("key", ""))
			_remember()
			break
		if answer.status == 410:
			said = "That took too long. Press “Sign in” again."
			break
	code = ""
	changed.emit()
	look()


func cancel() -> void:
	code = ""
	said = ""
	changed.emit()


func sign_out(why := "") -> void:
	_key = ""
	_remember()
	projects = []
	looked = false
	_forget()
	said = why
	changed.emit()


# The key lies beside the editor's own settings, which belong to this person and not to the Godot project: never in a folder that
# somebody shares. Not among those settings: the editor writes them when it closes, and shows them in a dialog.
static func _keep() -> ConfigFile:
	var kept := ConfigFile.new()
	kept.load(_kept_at())
	return kept


static func _kept_at() -> String:
	return EditorInterface.get_editor_paths().get_config_dir().path_join("pixelart_studio.cfg")


func _remember() -> void:
	var kept := _keep()
	kept.set_value(server(), "key", _key if _key != "" else null)
	kept.save(_kept_at())
	if OS.get_name() != "Windows":
		FileAccess.set_unix_permissions(_kept_at(), FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER)


static func _device() -> String:
	var name := OS.get_environment("COMPUTERNAME")
	if name == "" and FileAccess.file_exists("/etc/hostname"):
		name = FileAccess.get_file_as_string("/etc/hostname").strip_edges()
	return "Godot on " + (name if name != "" else "Mac" if OS.get_name() == "macOS" else OS.get_name())


# ---------- looking ----------

func choose(id: String) -> void:
	if id == project:
		return
	project = id
	_forget()
	changed.emit()
	look()


## Asks what is new in the project, with `all` also which projects there are.
func look(all := false) -> void:
	if _key == "" or not _here:
		return
	_all = _all or all
	_again = true
	if _looking: # (the one under way looks once more)
		return
	_looking = true
	while _again and _key != "" and _here:
		_again = false
		await _look()
	_looking = false
	changed.emit()


func _look() -> void:
	if (_all or projects.is_empty()) and not await _list():
		return
	if project == "":
		return
	var of := project
	var place := "/api/projects/" + of.uri_encode() + "/sprites"
	var answer := await _ask(place)
	if of != project:
		return
	if answer.status == 404: # (deleted on the site, or not theirs any more: the next look asks for the list again)
		projects = []
		_forget()
	if answer.status != 200:
		return
	var list := _json(answer)
	said = str(list.get("say", ""))
	if str(list.get("stamp", "")) == _stamp and _stamp != "":
		return
	# everything of the project at once: the pictures to show and the files to add are the same, and of one moment
	var pack := {}
	if list.get("sprites", []).size() > 0:
		answer = await _ask(place + "/godot.zip")
		if answer.status != 200 or of != project:
			return
		pack = _unpack(answer.body)
	sprites = []
	files = {}
	for one: Variant in list.get("sprites", []):
		if not one is Dictionary or not pack.has(one.get("name")):
			continue
		var drawn := Image.new()
		if drawn.load_png_from_buffer(pack[one.name].get(one.name + ".png", PackedByteArray())) != OK:
			continue
		drawn.generate_mipmaps() # (for those shown smaller than they are)
		sprites.append(one)
		files[one.name] = pack[one.name]
		sheets[one.name] = ImageTexture.create_from_image(drawn)
	_stamp = str(list.get("stamp", ""))


## The projects that have sprites, and the one that is open.
func _list() -> bool:
	var answer := await _ask("/api/projects")
	if answer.status != 200:
		return false
	_all = false
	looked = true
	projects = []
	var there := false
	for row: Variant in _json(answer).get("projects", []):
		if not row is Dictionary:
			continue
		# (a row that does not say how many it has is shown: better one too many than one missing)
		if int(row.get("sprites", 1)) > 0 or str(row.id) == project:
			projects.append(row)
			there = there or str(row.id) == project
	if not there:
		project = str(projects[0].id) if projects.size() > 0 else ""
		_forget()
	return true


func _forget() -> void:
	sprites = []
	files = {}
	sheets = {}
	said = ""
	_stamp = ""


## The files of a package by sprite. Only what belongs to one: a folder, and in it files called like it.
static func _unpack(zip: PackedByteArray) -> Dictionary:
	var out := {}
	# (Godot reads a ZIP from a file only)
	var path := EditorInterface.get_editor_paths().get_cache_dir().path_join("pixelart_studio_%d.zip" % OS.get_process_id())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return out
	file.store_buffer(zip)
	file.close()
	var reader := ZIPReader.new()
	if reader.open(path) == OK:
		var plain := RegEx.create_from_string("^([a-z0-9_-]+)/(\\1\\.(png|tres|tscn))$")
		for entry in reader.get_files():
			var parts := plain.search(entry)
			if parts != null:
				var name := parts.get_string(1)
				if not out.has(name):
					out[name] = {}
				out[name][parts.get_string(2)] = reader.read_file(entry)
		reader.close()
	DirAccess.remove_absolute(path)
	return out


# ---------- one question to the site ----------

## Answers {"status": 0 without a connection, "body": bytes}. What holds for every answer is settled here: whether there
## is a connection, and whether we are still signed in.
func _ask(path: String, say: Variant = null) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = 60
	add_child(http)
	var head := PackedStringArray(["User-Agent: pixelart-studio-godot/2.0"])
	var with := _key
	if with != "":
		head.append("Authorization: Bearer " + with)
	if say != null:
		head.append("Content-Type: application/json")
	var out := {"status": 0, "body": PackedByteArray()}
	if http.request(server() + path, head, HTTPClient.METHOD_GET if say == null else HTTPClient.METHOD_POST,
			"" if say == null else JSON.stringify(say)) == OK:
		var answer: Array = await http.request_completed
		if answer[0] == HTTPRequest.RESULT_SUCCESS:
			out = {"status": int(answer[1]), "body": answer[3]}
	http.queue_free()
	if with != _key or not _here: # (signed out or switched off meanwhile: this is for nobody any more)
		return {"status": -1, "body": PackedByteArray()}
	offline = out.status == 0 or out.status >= 500
	if out.status == 401 and with != "":
		sign_out("You were signed out. Sign in again and everything is back.")
	elif out.status == 403:
		said = _words(out)
	return out


static func _json(answer: Dictionary) -> Dictionary:
	var json := JSON.new()
	if json.parse(answer.body.get_string_from_utf8()) == OK and json.data is Dictionary:
		return json.data
	return {}


## What the site says went wrong: {"error": "..."} or plain words.
static func _words(answer: Dictionary) -> String:
	var text := str(_json(answer).get("error", answer.body.get_string_from_utf8())).strip_edges()
	return text if text != "" and text.length() < 300 and not text.begins_with("<") else "That did not work. Try again in a moment."
