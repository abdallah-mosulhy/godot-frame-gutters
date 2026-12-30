extends SceneTree

const TOOL := preload("res://frame_gutters.gd")
const DEMO := preload("res://demo.gd")
var errors := 0
var completed := 0


func _initialize() -> void:
	# A script error must not leave a successful process behind.
	quit(1)
	var tests := [
		plan, animation_state, margins_and_clip, null_slots, partial_zero_region,
		direct_texture, pixel_reference, mip_footprints, invalid_coordinates,
		empty_input, bad_atlas, packing_limits, deterministic_layout,
		serialization, cli_validation, no_overwrite, rgb_conversion, repeated_bake
	]
	for test in tests:
		var before := errors
		var done = test.call()
		if done != true:
			check(false, "test interrupted")
		print("ok " if errors == before else "FAIL ", test.get_method())
		completed += 1
	print(completed, " cases, ", errors, " failed checks")
	quit(1 if errors else 0)


func check(condition: bool, label: String) -> void:
	if not condition:
		printerr("Failed: ", label)
		errors += 1


func texture(w: int, h: int, color: Color = Color.WHITE) -> ImageTexture:
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return ImageTexture.create_from_image(img)


func region(atlas: Texture2D, rect: Rect2) -> AtlasTexture:
	var tile := AtlasTexture.new()
	tile.atlas = atlas
	tile.region = rect
	return tile


func bank(tile: Texture2D) -> SpriteFrames:
	var frames := SpriteFrames.new()
	frames.add_frame("default", tile)
	return frames


func plan() -> bool:
	var info := TOOL.bake(DEMO.make_source(), 2, 4096, true)
	check(not info.has("image") and not info.has("frames"), "no bake")
	check(info.report.gutter == 4 and info.report.unique_regions == 3, "plan counts")
	check(info.report.frames == 5 and info.report.rgba_base_bytes == 3 * 20 * 20 * 4, "plan bytes")
	return true


func animation_state() -> bool:
	var source := DEMO.make_source()
	source.add_animation("empty")
	source.resource_name = "faces"
	source.set_meta("version", 3)
	if source.has_method("set_animation_loop_mode"):
		source.call("set_animation_loop_mode", "blink", 2)
	var old: AtlasTexture = source.get_frame_texture("blink", 0)
	var copy: SpriteFrames = TOOL.bake(source, 1).frames
	check(source != copy and copy.resource_name == "faces" and copy.get_meta("version") == 3, "resource copy")
	check(copy.get_animation_names() == source.get_animation_names(), "names")
	for anim in source.get_animation_names():
		check(copy.get_animation_speed(anim) == source.get_animation_speed(anim), "speed")
		check(copy.get_animation_loop(anim) == source.get_animation_loop(anim), "loop")
		if source.has_method("get_animation_loop_mode"):
			check(copy.call("get_animation_loop_mode", anim) == source.call("get_animation_loop_mode", anim), "loop mode")
		check(copy.get_frame_count(anim) == source.get_frame_count(anim), "count")
		for index in source.get_frame_count(anim):
			check(copy.get_frame_duration(anim, index) == source.get_frame_duration(anim, index), "duration")
	check(source.get_frame_texture("blink", 0) == old and old.region == Rect2(0, 0, 12, 12), "original unchanged")
	check(old.atlas.get_width() == 36, "old sheet")
	return true


func margins_and_clip() -> bool:
	var src := texture(7, 11)
	var a := region(src, Rect2(1, 1, 4, 5))
	var b := region(src, a.region)
	a.margin = Rect2(1, 2, 3, 4)
	a.filter_clip = true
	var frames := bank(a)
	frames.add_frame("default", b)
	var out := TOOL.bake(frames)
	var first: AtlasTexture = out.frames.get_frame_texture("default", 0)
	var second: AtlasTexture = out.frames.get_frame_texture("default", 1)
	check(first.get_size() == a.get_size() and first.margin == a.margin and first.filter_clip, "margin")
	check(second.margin == Rect2() and not second.filter_clip, "wrappers independent")
	check(out.report.unique_regions == 1 and first.region == second.region, "rect reuse")
	check(first.atlas == second.atlas and first != second, "shared atlas")
	return true


func null_slots() -> bool:
	var source := bank(null)
	source.add_frame("default", texture(3, 2))
	var out := TOOL.bake(source)
	check(out.report.blank_frames == 1 and out.frames.get_frame_texture("default", 0) == null, "blank frame")
	return true


func partial_zero_region() -> bool:
	var src := region(texture(8, 9), Rect2(0, 2, 0, 3))
	var out := TOOL.bake(bank(src))
	check(out.frames.get_frame_texture("default", 0).region.size == Vector2(8, 3), "expand zero axis")
	return true


func direct_texture() -> bool:
	var src := texture(3, 2, Color(0.4, 0.2, 1, 0))
	var out := TOOL.bake(bank(src))
	check(out.image.get_size() == Vector2i(5, 4), "direct size")
	check(not out.image.has_mipmaps(), "level zero")
	check(out.image.get_pixel(0, 0).to_rgba32() == src.get_image().get_pixel(0, 0).to_rgba32(), "hidden RGB")
	return true


func pixel_reference() -> bool:
	# Compare every interior, edge, corner and slack pixel with clamped coordinates.
	var rng := RandomNumberGenerator.new()
	rng.seed = 4334
	for trial in 72:
		var img := Image.create_empty(14, 13, false, Image.FORMAT_RGBA8)
		for y in img.get_height():
			for x in img.get_width():
				img.set_pixel(x, y, Color8(x * 11, y * 14, trial, rng.randi_range(0, 255)))
		var r := Rect2i(2, 1, rng.randi_range(1, 12), rng.randi_range(1, 12))
		var src := region(ImageTexture.create_from_image(img), Rect2(r))
		var pad := 1 << (trial % 4)
		var out: Image = TOOL.bake(bank(src), trial % 4).image
		for y in out.get_height():
			for x in out.get_width():
				var px := r.position.x + clampi(x - pad, 0, r.size.x - 1)
				var py := r.position.y + clampi(y - pad, 0, r.size.y - 1)
				if out.get_pixel(x, y).to_rgba32() != img.get_pixel(px, py).to_rgba32():
					check(false, "extrusion on trial %s at %s,%s" % [trial, x, y])
					return false
	return true


func mip_footprints() -> bool:
	# For every rectangle check the full bilinear sampling footprint at each
	# protected mip, including the extra texel left and right of the edges.
	var source := SpriteFrames.new()
	for i in 21:
		var color := Color8(5 + i * 11, 253 - 7 * i, 5 + i, 255)
		source.add_frame("default", texture(1 + (i * 3) % 11, 1 + (i * 7) % 13, color))
	var result := TOOL.bake(source, 3)
	var atlas: Image = result.image
	var bytes := atlas.get_data()
	for index in 21:
		var tile: AtlasTexture = result.frames.get_frame_texture("default", index)
		var r := Rect2i(tile.region)
		var expected := source.get_frame_texture("default", index).get_image().get_pixel(0, 0)
		check(r.position.x % 8 == 0 and r.position.y % 8 == 0, "mip grid")
		for level in 4:
			var step := float(1 << level)
			var offset := atlas.get_mipmap_offset(level)
			var width := atlas.get_width() >> level
			var start := (Vector2(r.position) / step - Vector2(0.5, 0.5)).floor()
			var end := (Vector2(r.end) / step - Vector2(0.5, 0.5)).ceil()
			for y in range(int(start.y), int(end.y) + 1):
				for x in range(int(start.x), int(end.x) + 1):
					var p := offset + (y * width + x) * 4
					var value := Color8(bytes[p], bytes[p + 1], bytes[p + 2], bytes[p + 3])
					if value.to_rgba32() != expected.to_rgba32():
						check(false, "neighbor mixed at mip %d on frame %d" % [level, index])
						return false
	return true


func invalid_coordinates() -> bool:
	var src := texture(5, 5)
	for rect in [Rect2(0.5, 0, 1, 1), Rect2(0, 0, 1, 1.5), Rect2(-1, 0, 3, 2),
			Rect2(0, 0, 6, 2), Rect2(3, 1, 0, 1), Rect2(0, 0, -1, 2)]:
		check(TOOL.bake(bank(region(src, rect))).has("error"), "bad rectangle")
	return true


func empty_input() -> bool:
	for empty in [null, SpriteFrames.new(), bank(null)]:
		check(TOOL.bake(empty).has("error"), "no frames")
	return true


func bad_atlas() -> bool:
	var nested := region(region(texture(8, 8), Rect2()), Rect2())
	for tile in [nested, AtlasTexture.new(), GradientTexture1D.new()]:
		check(TOOL.bake(bank(tile)).has("error"), "not static")
	return true


func packing_limits() -> bool:
	var src := bank(texture(3, 3))
	for pair in [[-1, 3], [6, 1024], [0, 0], [1, 4097], [0, 4], [1, 7]]:
		check(TOOL.bake(src, pair[0], pair[1]).has("error"), "limit")
	check(not TOOL.bake(src, 1, 8).has("error"), "exact fit")
	return true


func deterministic_layout() -> bool:
	var first := TOOL.bake(DEMO.make_source(), 1)
	var second := TOOL.bake(DEMO.make_source(), 1)
	check(first.image.get_data() == second.image.get_data() and first.report == second.report, "same bytes")
	return true


func serialization() -> bool:
	var out := TOOL.bake(DEMO.make_source(), 2)
	var path := "user://frame-gutter-test-%s-%s.res" % [OS.get_process_id(), Time.get_ticks_usec()]
	if FileAccess.file_exists(path):
		return false
	check(ResourceSaver.save(out.frames, path, ResourceSaver.FLAG_COMPRESS) == OK, "save")
	var copy := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as SpriteFrames
	check(DirAccess.remove_absolute(path) == OK, "temporary file")
	var frame := copy.get_frame_texture("blink", 0) as AtlasTexture
	check(copy.get_frame_texture("signal", 1).atlas == frame.atlas, "one atlas after reload")
	check(frame.atlas.get_image().get_data() == out.image.get_data(), "mips and bytes on disk")
	check(copy.get_frame_duration("blink", 1) == 0.75, "disk timing")
	return true


func cli_validation() -> bool:
	for args in [[], ["--level"], ["--limit", "1a"], ["--bad"], ["user://new.tres"],
			["res://../outside.tres"], ["res://demo.gd"], ["res://no-such-file.tres"]]:
		check(TOOL.command(PackedStringArray(args)).has("error"), "bad arguments")
	return true


func no_overwrite() -> bool:
	var path := "res://test-%s-%s.res" % [OS.get_process_id(), Time.get_ticks_usec()]
	if FileAccess.file_exists(path):
		return false
	check(ResourceSaver.save(DEMO.make_source(), path) == OK, "test input")
	var bytes := FileAccess.get_file_as_bytes(path)
	var result := TOOL.command(PackedStringArray([path, path]))
	check(result.has("error") and "exists" in result.error, "overwrite refused")
	check(FileAccess.get_file_as_bytes(path) == bytes, "input unchanged")
	check(DirAccess.remove_absolute(path) == OK, "temporary input")
	return true


func rgb_conversion() -> bool:
	var img := Image.create_empty(3, 3, false, Image.FORMAT_RGB8)
	img.fill(Color.GREEN)
	var source := ImageTexture.create_from_image(img)
	var out := TOOL.bake(bank(source))
	check(out.image.get_format() == Image.FORMAT_RGBA8 and out.image.get_pixel(1, 1) == Color.GREEN, "RGB8")
	check(source.get_image().get_format() == Image.FORMAT_RGB8, "source retained")
	return true


func repeated_bake() -> bool:
	var a := TOOL.bake(DEMO.make_source(), 2)
	var b := TOOL.bake(a.frames, 2)
	check(a.frames.get_frame_texture("blink", 0).atlas.get_image().has_mipmaps(), "original mips retained")
	check(b.image.get_data() == a.image.get_data(), "repack uses region interiors")
	return true
