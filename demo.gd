# Build an original, synthetic animation bank with three tightly packed tiles.
# This example needs no downloaded assets and no editor import.
extends SceneTree

const TOOL := preload("res://frame_gutters.gd")
const SOURCE := "res://demo_source.tres"
const BEFORE := "res://sample_sheet.png"
const AFTER := "res://padded_sheet.png"


static func make_source() -> SpriteFrames:
	var image := Image.create_empty(36, 12, false, Image.FORMAT_RGBA8)
	var paints := [
		[Color("235053"), Color("57dab9"), Color("bcffe3")],
		[Color("662c37"), Color("ff7745"), Color("ffe1a1")],
		[Color("35375b"), Color("8981eb"), Color("edeaff")]
	]
	for tile in 3:
		var palette: Array = paints[tile]
		var start := tile * 12
		image.fill_rect(Rect2i(start, 0, 12, 12), palette[1])
		image.fill_rect(Rect2i(start, 0, 12, 2), palette[2])
		image.fill_rect(Rect2i(start, 10, 12, 2), palette[0])
		image.fill_rect(Rect2i(start + 1, 3, 10, 5), palette[0])
		for x in [3, 7]:
			image.fill_rect(Rect2i(start + x, 5, 2, 1 if tile == 1 else 2), palette[2])
		image.fill_rect(Rect2i(start + 4 + tile, 9, 2, 1), palette[0])
	var atlas := ImageTexture.create_from_image(image)
	var frames := SpriteFrames.new()
	frames.rename_animation("default", "blink")
	frames.set_animation_speed("blink", 8.0)
	frames.add_animation("signal")
	frames.set_animation_loop("signal", false)
	var tiles: Array[AtlasTexture] = []
	for k in 3:
		var region := AtlasTexture.new()
		region.atlas = atlas
		region.region = Rect2(k * 12, 0, 12, 12)
		tiles.append(region)
	frames.add_frame("blink", tiles[0], 4.0)
	frames.add_frame("blink", tiles[1], 0.75)
	frames.add_frame("blink", tiles[0], 2.0)
	frames.add_frame("signal", tiles[1], 1.25)
	frames.add_frame("signal", tiles[2], 3.0)
	return frames


func _initialize() -> void:
	for path in [SOURCE, BEFORE, AFTER]:
		if FileAccess.file_exists(path):
			printerr("Demo would overwrite ", path, ". Run in a clean copy.")
			quit(2)
			return
	var frames := make_source()
	var result := TOOL.bake(frames, 1)
	if result.has("error"):
		printerr(result.error)
		quit(2)
		return
	var first := frames.get_frame_texture("blink", 0) as AtlasTexture
	if ResourceSaver.save(frames, SOURCE) != OK or first.atlas.get_image().save_png(BEFORE) != OK or result.image.save_png(AFTER) != OK:
		printerr("Could not save demo files.")
		quit(2)
		return
	print("Created demo_source.tres, sample_sheet.png and padded_sheet.png. Try:")
	print("godot --headless --script frame_gutters.gd -- res://demo_source.tres res://blink.res --level 1")
	quit(0)
