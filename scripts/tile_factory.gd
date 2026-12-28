class_name TileFactory
## Paints every 16x16 block texture in code and packs them in one texture array,
## so the whole world shares a single texture and there are no image files to load.

const NAMES := ["plain", "grass_top", "grass_side", "dirt", "stone", "cobble", "sand", "planks",
	"log_side", "log_top", "leaves", "brick", "stone_brick", "marble", "glass", "water", "ice",
	"snow", "roof", "asphalt", "gravel", "tnt_side", "tnt_top", "pad", "books", "hay", "pumpkin",
	"cactus", "metal", "checker", "blossom", "confetti",
	"crack1", "crack2", "crack3", "crack4"]

static var texture: Texture2DArray
static var _n: Array[float] = []


static func layer(tile: String) -> int:
	var i := NAMES.find(tile)
	assert(i >= 0, "Unknown tile " + tile)
	return i


static func build() -> Texture2DArray:
	if texture:
		return texture
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	_n.clear()
	for i in 256:
		_n.append(rng.randf())
	var images: Array[Image] = []
	for tile: String in NAMES:
		var img := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
		for y in 16:
			for x in 16:
				img.set_pixel(x, y, _pixel(tile, x, y, _n[y * 16 + x], _n[((y >> 1) * 16 + (x >> 1) + 90) % 256]))
		img.generate_mipmaps()
		images.append(img)
	texture = Texture2DArray.new()
	texture.create_from_images(images)
	return texture


static func _shade(hex: String, f: float) -> Color:
	var c := Color(hex)
	return Color(clampf(c.r * f, 0, 1), clampf(c.g * f, 0, 1), clampf(c.b * f, 0, 1))


static func _pixel(tile: String, x: int, y: int, n: float, m: float) -> Color:
	match tile:
		"plain":
			return _shade("ffffff", 0.95 + n * 0.05)
		"grass_top":
			return _shade("6cc04a", 0.86 + n * 0.12 + m * 0.1)
		"grass_side":
			if y < 4 or (y < 6 and m > 0.5):
				return _shade("6cc04a", 0.84 + n * 0.18)
			return _shade("9a6b43", 0.82 + n * 0.12 + m * 0.12)
		"dirt":
			return _shade("9a6b43", 0.82 + n * 0.12 + m * 0.12)
		"stone":
			return _shade("9599a0", 0.86 + n * 0.08 + m * 0.12)
		"cobble":
			var e := (x + (y / 5) * 3) % 6 == 0 or y % 5 == 0
			return _shade("8d9198", 0.62 if e else 0.88 + m * 0.2)
		"sand":
			return _shade("f0dba0", 0.92 + n * 0.08)
		"planks":
			if y % 4 == 3 or (x == (5 if (y / 4) % 2 == 0 else 12)):
				return _shade("c8965a", 0.72)
			return _shade("c8965a", 0.94 + _n[(y / 4) * 16 + (x / 4)] * 0.1 + n * 0.04)
		"log_side":
			return _shade("7a5434", (0.74 if x % 4 == 0 else 0.95) + m * 0.12)
		"log_top":
			var r := int(Vector2(x - 7.5, y - 7.5).length())
			return _shade("7a5434", 0.9) if r >= 7 else _shade("d3a673", 0.82 if r % 2 == 0 else 1.0)
		"leaves":
			return _shade("4c9a3c", 0.68 + n * 0.28 + m * 0.2)
		"blossom":
			return _shade("f7a8c9", 0.8 + n * 0.16 + m * 0.1)
		"brick":
			var row := y / 4
			if y % 4 == 3 or (x + (row % 2) * 4) % 8 == 7:
				return _shade("d9cfc4", 0.95)
			return _shade("b9513f", 0.88 + _n[row * 16 + ((x + (row % 2) * 4) / 8)] * 0.22)
		"stone_brick":
			if y % 8 == 7 or (x + (y / 8) * 8) % 16 == 15:
				return _shade("8f939b", 0.68)
			return _shade("9ca1a9", 0.94 + n * 0.08)
		"marble":
			return _shade("f2f1ee", 0.86 if (x + y + int(m * 5.0)) % 11 == 0 else 0.98)
		"glass":
			if x == 0 or y == 0 or x == 15 or y == 15:
				return Color(0.88, 0.96, 1.0, 0.85)
			if (x + y == 9 or x + y == 10) and x > 1 and y > 1:
				return Color(1, 1, 1, 0.55)
			return Color(0.75, 0.92, 1.0, 0.16)
		"water":
			var w := _shade("2f8fd8", 0.94 + m * 0.12)
			w.a = 0.68
			return w
		"ice":
			return _shade("b8e4f7", 0.94 + (0.08 if (x * 2 + y) % 13 == 0 else 0.0))
		"snow":
			return _shade("fbfdff", 0.95 + n * 0.05)
		"roof":
			var o := (y / 4 % 2) * 4
			return _shade("ffffff", 0.66 if y % 4 == 3 or (x + o) % 8 == 0 else 0.9 + float(3 - y % 4) * 0.03)
		"asphalt":
			return _shade("4a4d55", 0.9 + n * 0.16)
		"gravel":
			return _shade("b3a48e", 0.7 + m * 0.38)
		"tnt_side":
			if y >= 5 and y <= 10:
				var on := [0, 0, 1, 1, 1, 0, 1, 0, 1, 0, 1, 1, 1, 0, 0, 0]
				var mid := [0, 0, 0, 1, 0, 0, 1, 1, 1, 0, 0, 1, 0, 0, 0, 0]
				var lit: bool = (y == 6 and on[x] == 1) or (y > 6 and y < 10 and mid[x] == 1) \
					or (y > 6 and y < 10 and (x == 6 or x == 8))
				return Color("33343a") if lit else Color("f5f1e8")
			return _shade("dc3b34", 0.78 if x % 4 == 3 else 1.0)
		"tnt_top":
			return Color("33343a") if Vector2(x - 7.5, y - 7.5).length() < 2.5 else _shade("dc3b34", 0.78 if x % 4 == 3 or y % 4 == 3 else 1.0)
		"pad":
			var d := maxf(absf(x - 7.5), absf(y - 7.5))
			return Color("ffffff") if d < 2.0 or (d > 4.0 and d < 6.0) else _shade("ffffff", 0.55)
		"books":
			if y % 8 == 7 or y == 0:
				return _shade("8a5d38", 1.0)
			if y % 8 < 2:
				return _shade("5a3b24", 0.8)
			var cols := ["c94a4a", "4a7fc9", "4aa866", "d9a441", "8a5fc0", "e8e0d0"]
			return _shade(cols[int(_n[(x / 2) + (y / 8) * 16] * 5.99)], 0.8 if x % 2 == 0 else 1.0)
		"hay":
			return _shade("c0392b", 1.0) if x == 3 or x == 12 else _shade("e3bf4f", 0.8 + n * 0.24)
		"pumpkin":
			return _shade("ee8a2a", 0.78 if x % 5 == 0 else 0.98)
		"cactus":
			return _shade("e8f0c0", 1.0) if x % 4 == 1 and y % 5 == 2 else _shade("4fa050", 0.76 if x % 4 == 3 else 1.0)
		"metal":
			return _shade("ffffff", 0.8 if x == 0 or y == 0 or x == 15 or y == 15 else 0.96)
		"checker":
			return _shade("ffffff", 1.0) if ((x / 8) + (y / 8)) % 2 == 0 else _shade("ffffff", 0.3)
		"confetti":
			if n > 0.72:
				return Color.from_hsv(m, 0.7, 1.0)
			return Color("f7f4ff")
		"crack1", "crack2", "crack3", "crack4":
			return Color(0.05, 0.03, 0.02, 0.8) if _cracked(x, y, tile.right(1).to_int()) else Color(0, 0, 0, 0)
	return Color.MAGENTA


## Jagged lines that reach further from the middle with each stage.
static func _cracked(x: int, y: int, stage: int) -> bool:
	var lines := [[8, 8, 3, 5], [8, 8, 13, 4], [8, 8, 10, 14], [8, 8, 2, 12], [3, 5, 1, 1],
		[13, 4, 15, 8], [10, 14, 14, 13], [5, 6, 7, 1]]
	var p := Vector2(x, y)
	for i in mini(stage * 2, lines.size()):
		var l: Array = lines[i]
		var a := Vector2(l[0], l[1])
		var b := Vector2(l[2], l[3])
		var bend := (a + b) * 0.5 + Vector2(1, -1) * (1.0 if i % 2 == 0 else -1.0)
		for s: Array in [[a, bend], [bend, b]]:
			if Geometry2D.get_closest_point_to_segment(p, s[0], s[1]).distance_to(p) < 0.55:
				return true
	return false
