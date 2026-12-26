@tool
extends VBoxContainer
## The dock: signed out one sentence and one button; signed in the project's sprites, each with one press to have it in this
## Godot project and to bring it up to date.

const Studio := preload("studio.gd")
const Shelf := preload("shelf.gd")
const Picture := preload("picture.gd")

const EVERY := 20.0 ## seconds between two looks at the site
const REMEMBER := "pixelart_studio" # in what the editor keeps about this Godot project (.godot/editor, never committed)

var studio := Studio.new()
var shelf := Shelf.new()

var _rows := {} # a sprite's name -> {"box", "picture", "name", "button", "added"}
var _pending := {} # names on their way into the project
var _written := PackedStringArray() # files Godot has not read yet
var _reading := false
var _trouble := "" # why something could not be written

var _door := VBoxContainer.new() # signed out
var _hello := Label.new()
var _code := Label.new()
var _sign_in := Button.new()
var _again := LinkButton.new()
var _cancel := Button.new()
var _room := VBoxContainer.new() # signed in
var _menu := OptionButton.new()
var _more := MenuButton.new()
var _add_all := Button.new()
var _update_all := Button.new()
var _scroll := ScrollContainer.new()
var _list := VBoxContainer.new()
var _tip := Label.new()
var _keep := CheckBox.new()
var _says := Label.new() # above both: no connection, and what the site has to say


func _init() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(studio)
	for label: Label in [_hello, _tip, _says]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = 100

	_code.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_code.theme_type_variation = &"HeaderLarge"
	_sign_in.text = "Sign in"
	_sign_in.pressed.connect(studio.sign_in)
	_again.text = "Open the browser again"
	_again.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_again.pressed.connect(func() -> void: OS.shell_open(studio.page))
	_cancel.text = "Cancel"
	_cancel.pressed.connect(studio.cancel)
	for part: Control in [_hello, _code, _sign_in, _again, _cancel]:
		_door.add_child(part)

	_menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_menu.fit_to_longest_item = false
	_menu.clip_text = true
	_menu.tooltip_text = "Your projects with sprites"
	_menu.item_selected.connect(func(i: int) -> void:
		_remember("project", _menu.get_item_metadata(i))
		studio.choose(_menu.get_item_metadata(i)))
	_more.get_popup().add_item("Open pixelart.studio", 0)
	_more.get_popup().add_item("Sign out", 1)
	_more.get_popup().id_pressed.connect(func(id: int) -> void:
		if id == 0:
			OS.shell_open(Studio.server() + "/app" + ("/p/" + studio.project if studio.project != "" else ""))
		else:
			studio.sign_out())
	var top := HBoxContainer.new()
	top.add_child(_menu)
	top.add_child(_more)
	_add_all.text = "Add all"
	_add_all.pressed.connect(func() -> void: take(_names(false)))
	_update_all.text = "Update all"
	_update_all.pressed.connect(func() -> void: take(_names(true)))
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_list)
	_tip.text = "Drag a picture into your scene."
	_tip.modulate.a = 0.6
	_keep.text = "Keep them up to date"
	_keep.tooltip_text = "New versions come by themselves. A file you changed yourself stays as it is."
	_keep.toggled.connect(func(on: bool) -> void:
		_remember("keep", on)
		_show())
	for part: Control in [top, _update_all, _add_all, _tip, _scroll, _keep]:
		_room.add_child(part)
	_room.size_flags_vertical = Control.SIZE_EXPAND_FILL

	for part: Control in [_says, _door, _room]:
		add_child(part)


func _ready() -> void:
	var scale := EditorInterface.get_editor_scale()
	_list.add_theme_constant_override("separation", roundi(8 * scale))
	var tick := Timer.new()
	tick.wait_time = EVERY
	tick.autostart = true
	tick.timeout.connect(func() -> void:
		if is_visible_in_tree():
			studio.look())
	add_child(tick)
	_keep.set_pressed_no_signal(_remembered("keep", false))
	studio.changed.connect(_show)
	visibility_changed.connect(func() -> void:
		if is_visible_in_tree():
			studio.look())
	_look_around()


# (also each time the dock is dragged to another side of the editor)
func _enter_tree() -> void:
	EditorInterface.get_resource_filesystem().filesystem_changed.connect(_look_around)
	studio.look.call_deferred(true)


func _exit_tree() -> void:
	EditorInterface.get_resource_filesystem().filesystem_changed.disconnect(_look_around)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_IN: # (they were with their AI: whatever it drew is there when they come back)
			if is_visible_in_tree():
				studio.look(true)
		NOTIFICATION_THEME_CHANGED:
			_more.icon = get_theme_icon(&"GuiTabMenuHl", &"EditorIcons")


## What lies in the Godot project. Without a word from the person, the site's project is the one the sprites here are from.
func _look_around() -> void:
	shelf.look()
	if studio.project == "":
		var here := shelf.projects()
		studio.project = _remembered("project", here[0] if here.size() > 0 else "")
	_show()


func _remember(what: String, value: Variant) -> void:
	EditorInterface.get_editor_settings().set_project_metadata(REMEMBER, what, value)


func _remembered(what: String, otherwise: Variant) -> Variant:
	return EditorInterface.get_editor_settings().get_project_metadata(REMEMBER, what, otherwise)


# ---------- into the project ----------

## The sprites that are not here yet, or those here that have a newer version.
func _names(old: bool) -> Array:
	return studio.sprites.map(func(s: Dictionary) -> String: return s.name).filter(func(name: String) -> bool:
		return not _pending.has(name) and _state(name) == ("old" if old else "new"))


func _state(name: String) -> String:
	if not shelf.has(studio.project, name, studio.files[name]):
		return "new"
	return "old" if shelf.old(studio.project, _sprite(name), studio.files[name]) else "here"


func _sprite(name: String) -> Dictionary:
	for s in studio.sprites:
		if s.name == name:
			return s
	return {}


## Adds these sprites or brings them up to date.
func take(names: Array) -> void:
	var project := studio.project
	var clashes := PackedStringArray()
	for name: String in names:
		clashes.append_array(shelf.clashes(project, name, studio.files[name]))
	var replace := clashes.size() > 0 and await _may_replace(clashes)
	_trouble = ""
	for name: String in names:
		if project != studio.project or not studio.files.has(name): # (another project was opened over the question)
			continue
		var done: Variant = shelf.put(project, _sprite(name), studio.files[name], replace)
		if done is String:
			_trouble = done
			break
		if not done.is_empty():
			_pending[name] = true
			_written.append_array(done)
	_show()


## Asks for the files the person changed and the site as well. Whoever closes the question keeps theirs.
func _may_replace(files: PackedStringArray) -> bool:
	var ask := ConfirmationDialog.new()
	ask.title = "pixelart.studio"
	ask.dialog_text = "You changed %s in this Godot project.\nReplace %s with the new version?" % [
		" and ".join([", ".join(files.slice(0, -1)), files[-1]]) if files.size() > 1 else files[0],
		"them" if files.size() > 1 else "it"]
	ask.ok_button_text = "Replace"
	ask.cancel_button_text = "Keep mine"
	var said := [false]
	ask.confirmed.connect(func() -> void: said[0] = true)
	EditorInterface.popup_dialog_centered(ask)
	ask.get_cancel_button().grab_focus() # (an Enter too many loses nothing)
	while ask.visible:
		await ask.visibility_changed
	# (`confirmed` comes after the dialog is closed)
	await get_tree().process_frame
	ask.queue_free()
	return said[0]


func _process(_delta: float) -> void:
	if not _written.is_empty() and not _reading and not EditorInterface.get_resource_filesystem().is_scanning():
		_read()


## Lets Godot read what was written: a new folder by a scan, files it knows at once. Whatever is open and shows a sprite
## shows the new one from then on. Called from _process only: Godot may draw its progress meanwhile, and does not
## bear that in a signal of the tree or in a deferred call.
func _read() -> void:
	_reading = true
	var files := EditorInterface.get_resource_filesystem()
	var now := _written
	_written = PackedStringArray()
	var pictures := PackedStringArray()
	var unknown := false
	for path in now:
		if files.get_filesystem_path(path.get_base_dir()) == null:
			unknown = true
		else:
			files.update_file(path)
			if path.ends_with(".png"):
				pictures.append(path)
	if not pictures.is_empty():
		files.reimport_files(pictures)
	if unknown:
		files.scan()
		await files.filesystem_changed
	for path in now:
		if path.ends_with(".tres") and ResourceLoader.has_cached(path):
			_refresh(path, "animations")
	for path in now:
		if path.ends_with(".tscn") and ResourceLoader.has_cached(path):
			_renew(path)
	_reading = false
	if _written.is_empty():
		_pending = {}
	_look_around()


## Gives what Godot has loaded of a file the content the file has now. (CACHE_MODE_REPLACE would do it, but not in 4.2.)
func _refresh(path: String, content: String) -> void:
	ResourceLoader.load(path).set(content, ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE).get(content))


## Brings a sprite's scene up to date where it stands in an open scene. Godot leaves what is there as it was, and would save
## it as if the person had moved the feet themselves. What they did set themselves stays.
func _renew(path: String) -> void:
	var was: Node = (ResourceLoader.load(path) as PackedScene).instantiate()
	_refresh(path, "_bundled")
	var now: Node = (ResourceLoader.load(path) as PackedScene).instantiate()
	# (all open scenes since Godot 4.5; before, the one in front)
	var roots: Array = (EditorInterface.call(&"get_open_scene_roots") if EditorInterface.has_method(&"get_open_scene_roots")
		else [EditorInterface.get_edited_scene_root()])
	for root: Node in roots:
		if root == null:
			continue
		for node: Node in [root] + root.find_children("*", "AnimatedSprite2D", true, false):
			if node.scene_file_path == path:
				for what: String in ["offset", "animation", "autoplay"]:
					if node.get(what) == was.get(what) and was.get(what) != now.get(what):
						node.set(what, now.get(what))
	was.free()
	now.free()


# ---------- what is seen ----------

func _show() -> void:
	if not is_node_ready():
		return
	var inside := studio.signed_in()
	var waiting := studio.code != ""
	_door.visible = not inside
	_hello.text = ("Your browser shows a code. If it is this one, press “Connect” there." if waiting
		else "What your AI draws on pixelart.studio comes here, ready for your game.")
	_code.text = studio.code
	_code.visible = waiting
	_sign_in.visible = not waiting
	_again.visible = waiting
	_cancel.visible = waiting

	_room.visible = inside
	_show_projects()
	_show_sprites()
	if _keep.button_pressed and _pending.is_empty() and _trouble == "":
		var old := _names(true).filter(func(name: String) -> bool:
			return shelf.clashes(studio.project, name, studio.files[name]).is_empty())
		if old.size() > 0:
			take.call_deferred(old)

	_says.text = _trouble
	if studio.offline:
		_says.text = "No connection to pixelart.studio. " + (
			"It tries again by itself." if inside or waiting else "Try again in a moment.")
	elif _trouble == "":
		_says.text = studio.said
		if _says.text == "" and inside and studio.looked and studio.projects.is_empty():
			_says.text = "Ask your AI to draw you a knight, then open its page on pixelart.studio once. It comes here by itself."
	_says.visible = _says.text != ""


func _show_projects() -> void:
	if _menu.get_popup().visible: # (somebody is choosing)
		return
	_menu.clear()
	for row in studio.projects:
		_menu.add_item(str(row.get("name", "")))
		_menu.set_item_metadata(-1, str(row.id))
		if str(row.id) == studio.project:
			_menu.select(_menu.item_count - 1)
	_menu.disabled = studio.projects.is_empty()
	if _menu.disabled and studio.looked:
		_menu.text = "No sprites yet"


func _show_sprites() -> void:
	for name: String in _rows.keys():
		if not studio.files.has(name):
			_rows[name].box.queue_free()
			_rows.erase(name)
	for i in studio.sprites.size():
		var sprite := studio.sprites[i]
		var name := str(sprite.name)
		if not _rows.has(name):
			_rows[name] = _row(name)
			_list.add_child(_rows[name].box)
		var row: Dictionary = _rows[name]
		_list.move_child(row.box, i)
		var state := _state(name)
		var ready := state != "new" and not _pending.has(name)
		row.picture.show_sprite(sprite, studio.sheets[name])
		row.picture.scene = shelf.folder(studio.project, name).path_join(name + ".tscn") if ready else ""
		row.picture.tooltip_text = "Animations: " + ", ".join(sprite.anims.map(func(a: Dictionary) -> String: return a.name))
		row.name.text = str(sprite.get("title", name))
		row.button.visible = state != "here" or _pending.has(name)
		row.button.disabled = _pending.has(name)
		row.button.text = "Adding …" if _pending.has(name) else "Add" if state == "new" else "Update"
		row.added.visible = not row.button.visible
	_add_all.visible = _names(false).size() > 1
	_update_all.visible = _names(true).size() > 1
	_tip.visible = not studio.sprites.is_empty()
	_keep.visible = _tip.visible


func _row(name: String) -> Dictionary:
	var row := {"box": HBoxContainer.new(), "picture": Picture.new(), "name": Label.new(), "button": Button.new(), "added": Label.new()}
	row.name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.name.mouse_filter = Control.MOUSE_FILTER_PASS
	row.button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	row.button.pressed.connect(func() -> void: take([name]))
	row.picture.wanted.connect(func() -> void: take([name]))
	row.added.text = "Added"
	row.added.modulate.a = 0.6
	var beside := VBoxContainer.new()
	beside.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	beside.alignment = BoxContainer.ALIGNMENT_CENTER
	for part: Control in [row.name, row.button, row.added]:
		beside.add_child(part)
	row.box.add_child(row.picture)
	row.box.add_child(beside)
	return row
