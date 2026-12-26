@tool
extends Control
## A sprite as a small moving picture. Under the mouse it plays all its animations in turn, else its first. It can be
## dragged into a scene, also when the sprite is not in the project yet: it is added while the mouse is on its way.

## Dragged, but not here yet: `scene` is to be set soon.
signal wanted

const SIZE := 80.0

var sprite: Dictionary ## as the site lists it
var sheet: Texture2D
var scene := "": ## the .tscn in this project, "" while there is none
	set(path):
		scene = path
		if path != "" and _carried.has("files"):
			_carried.files = PackedStringArray([path])

var _anim := 0
var _began := 0 # msec
var _frame := 0
var _drawn := Rect2() # the part of a frame that is ever drawn on
var _carried := {} # what the mouse carries


func _init() -> void:
	custom_minimum_size = Vector2.ONE * roundf(SIZE * EditorInterface.get_editor_scale())
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_exited.connect(func() -> void: _play(0))


func show_sprite(what: Dictionary, picture: Texture2D) -> void:
	if sheet != picture:
		sprite = what
		sheet = picture
		_measure()
		_play(0)


## Most frames have room around the figure. Left away, small ones are seen twice or three times as big.
func _measure() -> void:
	var image := sheet.get_image()
	var cell := Vector2i(sprite.cell[0], sprite.cell[1])
	var all := Rect2i()
	for anim: Dictionary in sprite.anims:
		for frame in int(anim.frames):
			var used := image.get_region(Rect2i(Vector2i(frame, int(anim.row)) * cell, cell)).get_used_rect()
			if used.has_area():
				all = all.merge(used) if all.has_area() else used
	_drawn = Rect2(all if all.has_area() else Rect2i(Vector2i.ZERO, cell))


func _play(anim: int) -> void:
	_anim = anim if anim < sprite.get("anims", []).size() else 0
	_began = Time.get_ticks_msec()
	_frame = 0
	queue_redraw()


func _process(_delta: float) -> void:
	if sheet == null or not is_visible_in_tree() or sprite.get("anims", []).is_empty():
		return
	var anim: Dictionary = sprite.anims[_anim]
	var frames := maxi(1, int(anim.frames))
	var at := int((Time.get_ticks_msec() - _began) / 1000.0 * float(anim.fps))
	# (one that plays once rests on its last frame for a moment, then it is shown again)
	var rest := 0 if anim.get("loop", true) else int(float(anim.fps) * 0.7)
	if at >= frames + rest and at >= float(anim.fps) and get_global_rect().has_point(get_global_mouse_position()):
		_play(_anim + 1)
		return
	var frame := mini(at % (frames + rest), frames - 1)
	if frame != _frame:
		_frame = frame
		queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.5, 0.5, 0.55, 0.22))
	if sheet == null or sprite.get("anims", []).is_empty():
		return
	# bigger in whole steps only, so that every pixel is as big as the next; a large one is mixed small
	var fits := minf(size.x / _drawn.size.x, size.y / _drawn.size.y)
	var on := _drawn.size * (floorf(fits) if fits >= 1 else fits)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if fits >= 1 else CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var cell := Vector2(sprite.cell[0], sprite.cell[1])
	draw_texture_rect_region(sheet, Rect2(((size - on) / 2).round(), on),
		Rect2(Vector2(_frame, int(sprite.anims[_anim].row)) * cell + _drawn.position, _drawn.size))


func _get_drag_data(_at: Vector2) -> Variant:
	if sheet == null:
		return null
	var small: Control = get_script().new()
	small.show_sprite(sprite, sheet)
	small.size = size
	small.modulate.a = 0.6
	set_drag_preview(small)
	# (as if the file came from the FileSystem dock. Godot asks what is carried at every step of the mouse, so the file
	# may come later)
	_carried = {"type": "files", "files": PackedStringArray([scene] if scene != "" else []), "from": self}
	if scene == "":
		wanted.emit()
	return _carried


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END:
		_carried = {}
