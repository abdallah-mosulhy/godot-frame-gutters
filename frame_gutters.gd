# MIT license. Run godot --headless --script frame_gutters.gd -- --help
extends SceneTree

const HELP := """Frame Gutters | Bake an existing Godot SpriteFrames resource into a padded atlas.
  godot --headless --script frame_gutters.gd -- res://input.tres [res://new.res] [--level N] [--limit N]
Omit the output to plan only. Level 0..5 sets extrusion to 2^level pixels.
Limit 1..4096 bounds each sheet dimension. Input must belong to a trusted, imported project."""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or args.has("--help"):
		print(HELP)
		quit(0 if args.has("--help") else 2)
		return
	var result := command(args)
	if result.has("error"):
		printerr("Frame Gutters: ", result.error)
		quit(2)
		return
	print(JSON.stringify(result))
	quit(0)


static func command(args: PackedStringArray) -> Dictionary:
	var paths := PackedStringArray()
	var options := {"--level": 0, "--limit": 4096}
	var i := 0
	while i < args.size():
		var token := args[i]
		if options.has(token):
			i += 1
			if i >= args.size() or not args[i].is_valid_int():
				return {"error": "Expected an integer after " + token}
			options[token] = args[i].to_int()
		elif token.begins_with("res://"):
			paths.push_back(token)
		else:
			return {"error": "Use res:// paths and known options. See --help."}
		i += 1
	if paths.is_empty() or paths.size() > 2:
		return {"error": "Expected an input and optionally one new output file."}
	for path in paths:
		if "\\" in path or ":" in path.substr(6) or ".." in path.split("/") or path.begins_with("res:///"):
			return {"error": "Use simple project paths without parent traversal."}
	if paths[0].get_extension() not in ["tres", "res"] or not FileAccess.file_exists(paths[0]):
		return {"error": "Input must be an existing .tres or .res file."}
	var plan_only := paths.size() == 1
	if not plan_only:
		if not paths[1].ends_with(".res") or not DirAccess.dir_exists_absolute(paths[1].get_base_dir()):
			return {"error": "Output needs a .res extension and an existing folder."}
		if FileAccess.file_exists(paths[1]) or DirAccess.dir_exists_absolute(paths[1]):
			return {"error": "Output already exists. Choose a new filename."}
	var source := ResourceLoader.load(paths[0]) as SpriteFrames
	var result := bake(source, options["--level"], options["--limit"], plan_only)
	if result.has("error"):
		return result
	var report: Dictionary = result.report
	if not plan_only:
		var status := ResourceSaver.save(result.frames, paths[1], ResourceSaver.FLAG_COMPRESS)
		if status != OK:
			return {"error": "Could not save the resource: " + error_string(status)}
		report.output = paths[1]
	return report


# Return a copy of the animation bank with one embedded sheet. Planning only
# walks the frame references, so it can run without decoding the atlas pixels.
static func bake(source: SpriteFrames, level := 0, limit := 4096, plan_only := false) -> Dictionary:
	if source == null or source.get_script() != null:
		return {"error": "Expected a built-in SpriteFrames resource."}
	if level < 0 or level > 5 or limit < 1 or limit > 4096:
		return {"error": "Level must be 0..5 and limit must be 1..4096."}
	var step := 1 << level
	var layout := _collect(source, step)
	if layout.has("error"):
		return layout
	var cells: Array = layout.cells
	if cells.is_empty():
		return {"error": "No textured frames found."}
	var size := _pack(cells, limit, step)
	if size == Vector2i.ZERO:
		return {"error": "Could not fit one sheet within the limit. Try a smaller level or fewer frames."}
	var report := {
		"plan_only": plan_only, "level": level, "gutter": step,
		"width": size.x, "height": size.y, "rgba_base_bytes": size.x * size.y * 4,
		"animations": source.get_animation_names().size(), "frames": layout.count,
		"blank_frames": layout.count - layout.refs.size(), "unique_regions": cells.size(),
		"source_textures": layout.textures.size(), "content_pixels": layout.area
	}
	if plan_only:
		return {"report": report}

	var sheet := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	# Decode a source only once and let it go before moving to the next one.
	for texture in layout.textures:
		var image: Image = texture.get_image()
		if image == null or image.is_empty() or image.get_size() != Vector2i(texture.get_size()):
			return {"error": "Cannot read source pixels or texture has a size override."}
		# A headless renderer may hand back the same Image as the source.
		image = image.duplicate() as Image
		if image.is_compressed() and image.decompress() != OK:
			return {"error": "This compressed texture cannot be decoded. Try a lossless import."}
		if image.get_format() not in [Image.FORMAT_L8, Image.FORMAT_LA8, Image.FORMAT_RGB8, Image.FORMAT_RGBA8]:
			return {"error": "Expected an 8-bit grayscale, RGB or RGBA sprite texture."}
		if image.has_mipmaps():
			image.clear_mipmaps()
		image.convert(Image.FORMAT_RGBA8)
		for cell in layout.textures[texture].values():
			_blit(sheet, image, cell)
	if level > 0 and sheet.generate_mipmaps() != OK:
		return {"error": "Could not generate the mip chain."}
	var packed := ImageTexture.create_from_image(sheet)
	var output := source.duplicate(false) as SpriteFrames
	for ref in layout.refs:
		var original: Texture2D = source.get_frame_texture(ref.anim, ref.index)
		var wrapper := AtlasTexture.new()
		if original is AtlasTexture:
			wrapper = original.duplicate(false) as AtlasTexture
		wrapper.atlas = packed
		wrapper.region = Rect2(ref.cell.inner)
		var duration := source.get_frame_duration(ref.anim, ref.index)
		output.set_frame(ref.anim, ref.index, wrapper, duration)
	return {"report": report, "frames": output, "image": sheet}


static func _collect(source: SpriteFrames, step: int) -> Dictionary:
	var cells: Array = []
	var refs: Array = []
	var textures := {}
	var count := 0
	var area := 0
	for anim in source.get_animation_names():
		for index in source.get_frame_count(anim):
			count += 1
			var original := source.get_frame_texture(anim, index)
			if original == null:
				continue
			var label := "%s[%d]: " % [anim, index]
			var texture := original
			var region := Rect2()
			if original is AtlasTexture:
				texture = original.atlas
				region = original.region
			if texture == null or texture is AtlasTexture or original.get_script() or texture.get_script():
				return {"error": label + "Missing, nested or scripted atlas."}
			if not (texture is ImageTexture or texture is CompressedTexture2D or texture is PortableCompressedTexture2D):
				return {"error": label + "Use static image textures."}
			var bounds := Rect2i(Vector2i.ZERO, Vector2i(texture.get_size()))
			if region.size.x == 0:
				region.size.x = bounds.size.x
			if region.size.y == 0:
				region.size.y = bounds.size.y
			if not region.is_finite() or region.position != region.position.floor() or region.size != region.size.floor():
				return {"error": label + "Region must have finite integer coordinates."}
			if not region.has_area() or not Rect2(bounds).encloses(region):
				return {"error": label + "Empty or out-of-bounds region."}
			var rect := Rect2i(region)
			if not textures.has(texture):
				textures[texture] = {}
			var regions: Dictionary = textures[texture]
			if not regions.has(rect):
				var padded := Vector2i(_align(rect.size.x, step), _align(rect.size.y, step)) + Vector2i.ONE * (step * 2)
				var cell := {"src": rect, "size": padded, "order": cells.size()}
				regions[rect] = cell
				cells.append(cell)
				area += rect.get_area()
			refs.append({"anim": anim, "index": index, "cell": regions[rect]})
	return {"cells": cells, "refs": refs, "textures": textures, "count": count, "area": area}


static func _align(value: int, step: int) -> int:
	return (value + step - 1) & ~(step - 1)


static func _taller(a: Dictionary, b: Dictionary) -> bool:
	if a.size.y != b.size.y:
		return a.size.y > b.size.y
	if a.size.x != b.size.x:
		return a.size.x > b.size.x
	return a.order < b.order


# Try several shelf widths, including the widest allowed. Ties favor a
# smaller longest side, then a horizontal strip. A failed packing is not
# proof that no layout exists.
static func _pack(cells: Array, limit: int, step: int) -> Vector2i:
	cells.sort_custom(_taller)
	var width := 0
	for cell in cells:
		width = maxi(width, cell.size.x)
		if cell.size.y > limit or width > limit:
			return Vector2i.ZERO
	var best := Vector2i.ZERO
	var best_width := width
	while true:
		var size := _shelves(cells, width, step, false)
		var area := size.x * size.y
		if size.y <= limit and (best == Vector2i.ZERO or area < best.x * best.y or (
				area == best.x * best.y and maxi(size.x, size.y) <= maxi(best.x, best.y))):
			best = size
			best_width = width
		if width == limit:
			break
		width = mini(limit, _align(width + maxi(step, width >> 3), step))
	if best != Vector2i.ZERO:
		_shelves(cells, best_width, step, true)
	return best


static func _shelves(cells: Array, width: int, step: int, place: bool) -> Vector2i:
	var cursor := Vector2i.ZERO
	var used := Vector2i.ZERO
	for cell in cells:
		if cursor.x + cell.size.x > width:
			cursor = Vector2i(0, used.y)
		if place:
			cell.outer = Rect2i(cursor, cell.size)
			cell.inner = Rect2i(cursor + Vector2i.ONE * step, cell.src.size)
		used.x = maxi(used.x, cursor.x + cell.size.x)
		used.y = maxi(used.y, cursor.y + cell.size.y)
		cursor.x += cell.size.x
	return used


# Extend the left/right edges first. Repeating entire rows then fills all
# four corners as well as the asymmetric alignment slack on the far edges.
static func _blit(sheet: Image, image: Image, cell: Dictionary) -> void:
	var src: Rect2i = cell.src
	var dst: Rect2i = cell.inner
	var outer: Rect2i = cell.outer
	sheet.blit_rect(image, src, dst.position)
	var strip := Rect2i(src.position, Vector2i(1, src.size.y))
	for x in range(outer.position.x, dst.position.x):
		sheet.blit_rect(image, strip, Vector2i(x, dst.position.y))
	strip.position.x = src.end.x - 1
	for x in range(dst.end.x, outer.end.x):
		sheet.blit_rect(image, strip, Vector2i(x, dst.position.y))
	var row := Rect2i(outer.position.x, dst.position.y, outer.size.x, 1)
	for y in range(outer.position.y, dst.position.y):
		sheet.blit_rect(sheet, row, Vector2i(outer.position.x, y))
	row.position.y = dst.end.y - 1
	for y in range(dst.end.y, outer.end.y):
		sheet.blit_rect(sheet, row, Vector2i(outer.position.x, y))
