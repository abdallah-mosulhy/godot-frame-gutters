# Godot Frame Gutters · Godot 4 sprite atlas padding

Repack an existing **Godot 4 SpriteFrames** resource with extruded edges. Keep the animations, frame timing, atlas margins and blank slots you already set up. Get a separate `.res` ready to drop on an `AnimatedSprite2D`.

[**Try the browser example ↗**](https://abdallah-mosulhy.github.io/kitfold-html/examples.html#godot-frame-gutters) · [Downloads](https://github.com/abdallah-mosulhy/godot-frame-gutters/releases/latest) · No sign-in

[Download frame_gutters.gd](https://github.com/abdallah-mosulhy/godot-frame-gutters/releases/latest/download/frame_gutters.gd) · [العربية](README_AR.md) · [MIT](LICENSE)

[![16 × 16 frame → Extrude 2 px per edge → 20 × 20 footprint](walkthrough.gif)](https://abdallah-mosulhy.github.io/kitfold-html/examples.html#godot-frame-gutters)

<details>
<summary>View the original still image</summary>

![Three tightly packed robot tiles before and after extending their edges by two pixels](preview.svg)

</details>

When the camera zooms out, linear filtering and mipmaps can pick up pixels from adjacent frames. Each tile here gets copies of its own edges, including the corners. The dashed lines mark the rectangles used by your animations.

## Use your own SpriteFrames

1. In the Godot Inspector, save a built-in SpriteFrames resource as a separate `.tres` if it lives inside a scene. Let Godot finish importing your textures. Only load projects and resources you trust.
2. Copy **frame_gutters.gd** to your project root. Run the following there with the same Godot version you use for the project. Replace `godot` with the path to your Godot executable if necessary.

```sh
# Estimate the atlas size without saving an asset
godot --headless --script frame_gutters.gd -- res://hero.tres --level 1

# Produce a new compressed binary resource with an embedded image
godot --headless --script frame_gutters.gd -- res://hero.tres res://hero_padded.res --level 1
```

3. Drag `hero_padded.res` onto the **Sprite Frames** property of a test AnimatedSprite2D. Compare at your actual camera scales and texture filter settings.

The command refuses existing output paths. No scenes are edited. Keep the source as your editable master and bake a fresh snapshot when artwork or timing changes. On a clean checkout, run `godot --headless --import` first if your project's images have not yet been imported.

## Pick a level

| Option | Edge copies per side | Intended sampling |
| --- | ---: | --- |
| `--level 0` (default) | 1 px | Bilinear at base resolution, no mip chain |
| `--level 1` | 2 px | Through mip 1, about half scale |
| `--level 2` | 4 px | Through mip 2, about quarter scale |
| `--level 3` | 8 px | Through mip 3, about one eighth scale |

Levels 0–5 are accepted. For level **L**, the packer aligns cell boundaries to multiples of **2ᴸ** and reserves a full block around each frame. The frame's top-left corner starts on the same grid. Extra space on the right or bottom repeats the last column or row. This puts a border of at least one mip texel around each region through L under ordinary 2×2 downsampling.

Positive levels generate Godot's **whole mip chain**. Deeper levels can still mix tiles. Trilinear filtering may sample the next level, so allow a level of headroom if needed. The tool does not cap GPU LOD, simulate anisotropic filtering, repair transparent colors inside the source or fix gaps caused by geometry. For crisp pixel art, try nearest filtering first. Godot's [filter_clip](https://docs.godotengine.org/en/stable/classes/class_atlastexture.html#class-atlastexture-property-filter-clip) may also help.

## See a working example

Clone or unzip this repository. Run these commands once in a fresh copy.

```sh
godot --headless --script demo.gd
godot --headless --script frame_gutters.gd -- res://demo_source.tres res://blink.res --level 1
godot --headless --script test.gd
```

The demo generates an editable resource plus before and after PNGs. Five animation slots reuse three source rectangles. The new atlas measures **48 × 16** with 3,072 base-level RGBA bytes. Only the `.res` is required for these example animations. Try planning at another level to see the cost change.

## Automate a build

Use `--limit 2048` to cap both dimensions. The default and maximum are 4096. The tool tries several deterministic shelf layouts on **one sheet**. Failure to fit does not exclude a better layout. A planning run checks geometry and packing only. A full bake also decodes the input images.

The CLI prints a JSON summary on success. Use Godot's `--no-header` before `--script` to suppress the engine banner. Check for engine diagnostics separately. The reported byte count excludes mips, temporary copies and resource overhead. Argument, validation and save errors return code 2.

A GDScript build tool can also call the same functions without saving anything.

```gdscript
const Gutters = preload("res://frame_gutters.gd")

func padded_copy(source: SpriteFrames) -> SpriteFrames:
    var result := Gutters.bake(source, 1, 2048)
    if result.has("error"):
        push_error(result.error)
        return null
    print(result.report)
    return result.frames
```

## Boundaries and checks

- Supports built-in SpriteFrames with standalone static image textures or one AtlasTexture layer. Reuses regions by source texture object and rectangle across animations. Different wrappers keep separate margin and filter settings.
- Uses decoded, imported pixels. Supported formats are 8-bit L, LA, RGB and RGBA, plus textures Godot can decompress to them. Output is an RGBA8 ImageTexture. Custom scripts on frames or textures, nested atlases, fractional regions and size overrides are outside scope.
- Ordinary image data is embedded. Custom resource metadata can still refer to external files. The new region coordinates affect shaders that read absolute atlas UVs. Texture object identity and source image import settings are not preserved.
- Tested headlessly with Godot 4.5.1 and 4.8. The suite covers timing, blank frames, shared regions, margin and clip flags, 72 seeded pixel comparisons, mip footprints, saving and reloading, size limits and overwrite refusal. Validate in your renderer before shipping.

See [SpriteFrames](https://docs.godotengine.org/en/stable/classes/class_spriteframes.html) and the [Godot padding proposal](https://github.com/godotengine/godot-proposals/issues/7139) for background.

## Related tools

- [Stride Ticks](https://github.com/abdallah-mosulhy/stride-ticks) — Reduce foot sliding while preserving the length of a walk cycle.
- [Screenshot Lanes](https://github.com/abdallah-mosulhy/screenshot-lanes) — Find the tiny visual change hidden by a large layout shift.
