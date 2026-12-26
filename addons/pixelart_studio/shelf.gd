@tool
extends RefCounted
## The sprites that lie in this Godot project: a folder for each, its files as the site made them, and beside them a small
## pixelart.json that says where they are from and what they were like. So we know what is there, what is old, and which
## file the person changed since: that one is theirs.

const HOME := "res://pixelart"
const NOTE := "pixelart.json"

var _folders := {} # with a note of ours: folder -> what the note says


## Looks where they are. Wherever a folder was moved to, it is found by its note.
func look() -> void:
	var there := _folders.keys()
	_walk(EditorInterface.get_resource_filesystem().get_filesystem(), there)
	_folders = {}
	for folder: String in there:
		var note: Variant = null
		if FileAccess.file_exists(folder.path_join(NOTE)):
			note = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join(NOTE)))
		if note is Dictionary and note.get("files") is Dictionary:
			_folders[folder] = note


func _walk(dir: EditorFileSystemDirectory, there: Array) -> void:
	if dir == null:
		return
	for i in dir.get_file_count():
		if dir.get_file(i) == NOTE and not there.has(dir.get_path().trim_suffix("/")):
			there.append(dir.get_path().trim_suffix("/"))
	for i in dir.get_subdir_count():
		_walk(dir.get_subdir(i), there)


## The folder of a sprite, "" if it is not here.
func folder(project: String, name: String) -> String:
	for path: String in _folders:
		if _folders[path].get("project") == project and _folders[path].get("name") == name:
			return path
	return ""


## The projects on the site that something here is from.
func projects() -> Array:
	return _folders.values().map(func(note: Dictionary) -> String: return str(note.get("project")))


## Whether all of it is here.
func has(project: String, name: String, files: Dictionary) -> bool:
	var at := folder(project, name)
	return at != "" and files.keys().all(func(file: String) -> bool: return FileAccess.file_exists(at.path_join(file)))


## Whether the site has something else than when it was put here.
func old(project: String, sprite: Dictionary, files: Dictionary) -> bool:
	var note: Dictionary = _folders.get(folder(project, sprite.name), {})
	if note.get("stamp") != sprite.stamp:
		for file: String in files:
			if note.get("files", {}).get(file) != _mark(file, files[file]):
				return true
	return false


## The files the person changed and the site as well: only for these there is something to ask. What only one side
## changed is clear without a question.
func clashes(project: String, name: String, files: Dictionary) -> PackedStringArray:
	var at := _place(project, name)
	var known: Dictionary = _folders.get(at, {}).get("files", {})
	var out := PackedStringArray()
	for file: String in files:
		var here := _mark_at(at.path_join(file))
		var new := _mark(file, files[file])
		if here != "" and here != new and here != known.get(file) and new != known.get(file):
			out.append(file)
	return out


## Puts a sprite here or brings it up to date, under the paths it had. A file the person changed stays theirs, unless `replace`.
## Answers what was written, or a sentence that says why nothing could be.
func put(project: String, sprite: Dictionary, files: Dictionary, replace := false) -> Variant:
	var at := _place(project, sprite.name)
	var known: Dictionary = _folders.get(at, {}).get("files", {})
	var kept := clashes(project, sprite.name, files)
	var written := PackedStringArray()
	var marks := {}
	if DirAccess.make_dir_recursive_absolute(at) != OK:
		return "The folder %s cannot be made." % at
	for file: String in files:
		var path := at.path_join(file)
		var here := _mark_at(path)
		var new := _mark(file, files[file])
		marks[file] = new
		if here == new or (here != "" and new == known.get(file)) or (kept.has(file) and not replace):
			continue
		if not _write(path, files[file]):
			return "%s cannot be written." % path
		written.append(path)
	var note := {"from": "pixelart.studio", "project": project, "name": sprite.name, "stamp": sprite.stamp, "files": marks}
	if not _write(at.path_join(NOTE), (JSON.stringify(note, "\t") + "\n").to_utf8_buffer()):
		return "%s cannot be written." % at.path_join(NOTE)
	_folders[at] = note
	return written


# Where a sprite lies or will lie: not in the folder of another project's sprite of the same name.
func _place(project: String, name: String) -> String:
	var at := folder(project, name)
	var n := 1
	while at == "" or (_folders.has(at) and folder(project, name) != at):
		at = HOME.path_join(name if n == 1 else "%s_%d" % [name, n])
		n += 1
	return at


static func _write(path: String, data: PackedByteArray) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(data)
	return file.get_error() == OK


static func _mark_at(path: String) -> String:
	return _mark(path, FileAccess.get_file_as_bytes(path)) if FileAccess.file_exists(path) else ""


# (a text is the same with other line ends: git writes those of the computer)
static func _mark(file: String, data: PackedByteArray) -> String:
	if not file.ends_with(".png"):
		data = data.get_string_from_utf8().replace("\r\n", "\n").to_utf8_buffer()
	var sum := HashingContext.new()
	sum.start(HashingContext.HASH_MD5)
	sum.update(data)
	return sum.finish().hex_encode()
