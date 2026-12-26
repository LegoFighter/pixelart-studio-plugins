@tool
extends EditorPlugin
## Puts the dock "pixelart.studio" into the editor. The three parts behind it: studio.gd (what the site knows),
## shelf.gd (what lies in this Godot project) and dock.gd (what the person sees and presses).

const Dock := preload("dock.gd")

var _dock: Dock
var _frame: Control # what the editor holds: since Godot 4.6 an EditorDock around ours, before that ours


func _enter_tree() -> void:
	_dock = Dock.new()
	# (asked for by name: the class is not there before Godot 4.6, and a script that names it would not load)
	if ClassDB.class_exists(&"EditorDock"):
		_frame = ClassDB.instantiate(&"EditorDock")
		_frame.name = "PixelartStudio"
		_frame.set("title", "pixelart.studio")
		_frame.set("dock_icon", _icon())
		_frame.set("default_slot", DOCK_SLOT_RIGHT_UL)
		_frame.add_child(_dock)
		call(&"add_dock", _frame)
	else:
		_dock.name = "pixelart\u2024studio" # (the tab's title. A node's name has no dot; this one looks like it)
		_frame = _dock
		add_control_to_dock(DOCK_SLOT_RIGHT_UL, _dock)


func _exit_tree() -> void:
	if _frame != _dock:
		call(&"remove_dock", _frame)
	else:
		remove_control_from_docks(_dock)
	_frame.queue_free()


## Only when the person switches the plugin on, not whenever the editor starts: then they are looking for it.
func _enable_plugin() -> void:
	if _frame == _dock:
		var tabs := _dock.get_parent() as TabContainer
		if tabs != null:
			tabs.current_tab = _dock.get_index()
	else:
		_frame.call(&"make_visible")


func _get_plugin_name() -> String:
	return "pixelart.studio"


func _get_plugin_icon() -> Texture2D:
	return _icon()


## The logo, nine squares. Drawn here: a picture of our own would first have to be imported.
static func _icon() -> Texture2D:
	var one := roundi(4 * EditorInterface.get_editor_scale())
	var gap := maxi(1, one / 4)
	var logo := Image.create(3 * one + 2 * gap, 3 * one + 2 * gap, false, Image.FORMAT_RGBA8)
	for i in 9:
		var color := Color("ff9ecb") if i % 4 == 0 else Color("ffc46a") if i == 2 or i == 6 else Color("8a7bab")
		logo.fill_rect(Rect2i((i % 3) * (one + gap), (i / 3) * (one + gap), one, one), color)
	return ImageTexture.create_from_image(logo)
