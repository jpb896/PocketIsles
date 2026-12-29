class_name TileFactory
## Paints every 16x16 block texture in code and packs them in one texture array,
## so the whole world shares a single texture and there are no image files to load.

const NAMES := ["plain", "grass_top", "grass_side", "dirt", "stone", "cobble", "sand", "planks",
	"log_side", "log_top", "leaves", "brick", "stone_brick", "marble", "glass", "water", "ice",
	"snow", "roof", "asphalt", "gravel", "tnt_side", "tnt_top", "pad", "books", "hay", "pumpkin",
	"cactus", "metal", "checker", "blossom", "confetti",
	"crack1", "crack2", "crack3", "crack4",
	"brick_plain", "planks_plain", "obsidian",
	"gem", "sandstone"]

static var texture: Texture2DArray
static var detailed: Texture2DArray
static var _n: Array[float] = []


static func layer(tile: String) -> int:
	var i := NAMES.find(tile)
	assert(i >= 0, "Unknown tile " + tile)
	return i


## The classic 16x16 set, or the opt-in 32x32 one. Both have the same layers.
static func build(detail := false) -> Texture2DArray:
	if detail and detailed:
		return detailed
	if texture and not detail:
		return texture
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	_n.clear()
	for i in 256:
		_n.append(rng.randf())
	var size := 32 if detail else 16
	var images: Array[Image] = []
	for tile: String in NAMES:
		var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
		for y in size:
			for x in size:
				img.set_pixel(x, y, _detail(tile, x, y) if detail else _classic(tile, x, y))
		img.generate_mipmaps()
		images.append(img)
	var out := Texture2DArray.new()
	out.create_from_images(images)
	if detail:
		detailed = out
	else:
		texture = out
	return out


static func _classic(tile: String, x: int, y: int) -> Color:
	return _pixel(tile, x, y, _n[y * 16 + x], _n[((y >> 1) * 16 + (x >> 1) + 90) % 256])


static func _rand(x: int, y: int, salt: int) -> float:
	return _n[posmod(x * 37 + y * 101 + salt * 53 + x * y * 7, 256)]


## Smooth noise that repeats every 32 pixels, so tiles join without seams.
static func _smooth(x: float, y: float, cell: int, salt: int) -> float:
	var across := 32 / cell
	var gx := x / cell
	var gy := y / cell
	var x0 := floori(gx)
	var y0 := floori(gy)
	var fx := smoothstep(0.0, 1.0, gx - x0)
	var fy := smoothstep(0.0, 1.0, gy - y0)
	var a := _rand(posmod(x0, across), posmod(y0, across), salt)
	var b := _rand(posmod(x0 + 1, across), posmod(y0, across), salt)
	var c := _rand(posmod(x0, across), posmod(y0 + 1, across), salt)
	var d := _rand(posmod(x0 + 1, across), posmod(y0 + 1, across), salt)
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fy)


## Scattered stones or leaves: [distance to nearest, gap to the next, its own random,
## how far the pixel lies down and right of its middle].
static func _cells(x: int, y: int, cell: int, salt: int) -> Array:
	var across := 32 / cell
	var best := 999.0
	var second := 999.0
	var id := 0.0
	var lean := 0.0
	for oy in range(-1, 2):
		for ox in range(-1, 2):
			var cx := x / cell + ox
			var cy := y / cell + oy
			var wx := posmod(cx, across)
			var wy := posmod(cy, across)
			var p := Vector2(cx + 0.15 + _rand(wx, wy, salt) * 0.7, cy + 0.15 + _rand(wx, wy, salt + 1) * 0.7) * cell
			var off := Vector2(x, y) - p
			if off.length() < best:
				second = best
				best = off.length()
				id = _rand(wx, wy, salt + 2)
				lean = (off.x + off.y) / cell
			elif off.length() < second:
				second = off.length()
	return [best, second - best, id, lean]


## Richer 32x32 versions. Anything not repainted here gets finer grain and relief
## on top of its classic pattern, so it stays recognisable.
static func _detail(tile: String, x: int, y: int) -> Color:
	var fine := _rand(x, y, 3)
	var soft := _smooth(x, y, 8, 5)
	var blot := _smooth(x, y, 4, 9)
	match tile:
		"grass_top":
			var blade := _rand(x, (y + int(_rand(x, 0, 2) * 8.0)) / 3, 4)
			return _shade("6cc04a", 0.76 + blade * 0.24 + soft * 0.2)
		"grass_side":
			var drip := 7 + int(_rand(x / 2, 0, 6) * 6.0)
			if y < drip:
				return _shade("6cc04a", 1.08 if y < 2 else 0.8 + fine * 0.14 + soft * 0.14)
			return _detail("dirt", x, y) * (Color(0.72, 0.72, 0.72) if y < drip + 2 else Color.WHITE)
		"dirt":
			var c := _cells(x, y, 8, 11)
			if c[0] < 1.4 + c[2] * 1.4:
				return _shade("b08a66", 1.0 - c[3] * 0.5)
			return _shade("93653f", 0.78 + soft * 0.26 + fine * 0.14)
		"stone":
			var crack := absf(_smooth(x, y, 8, 13) - 0.5) < 0.035 and soft > 0.45
			return _shade("9599a0", 0.68 if crack else 0.84 + soft * 0.18 + blot * 0.1 + fine * 0.05)
		"cobble", "gravel":
			var c := _cells(x, y, 8 if tile == "cobble" else 4, 17)
			var base := "8d9198" if tile == "cobble" else "b3a48e"
			if c[1] < (2.0 if tile == "cobble" else 0.9):
				return _shade(base, 0.52)
			return _shade(base, 0.82 + c[2] * 0.34 - c[3] * 0.32 + fine * 0.07)
		"leaves", "blossom":
			var c := _cells(x, y, 8, 23)
			var near := _cells((x + 4) % 32, (y + 4) % 32, 8, 29)
			var base := "4c9a3c" if tile == "leaves" else "f7a8c9"
			var lift := (0.72 if tile == "leaves" else 0.9)
			if c[1] < 1.2 and near[1] < 1.6:
				return _shade(base, lift - 0.24)
			return _shade(base, lift + c[2] * 0.36 - c[3] * 0.3 + fine * 0.1)
		"planks":
			var board := y / 8
			var joint := posmod(x - (10 if board % 2 == 0 else 24), 32)
			if y % 8 == 7 or joint == 0:
				return _shade("c8965a", 0.62)
			var grain := _smooth(x / 4.0, y * 4.0 + _smooth(x, y, 8, 31) * 6.0, 4, 33 + board)
			var f := 0.86 + grain * 0.22 + _rand(board, 0, 7) * 0.08 + (0.1 if y % 8 == 0 else 0.0)
			if (joint == 2 or joint == 30) and y % 8 == 3:
				return _shade("6b4a2c", 1.0)
			return _shade("c8965a", f)
		"log_side":
			var ridge := _smooth(x * 1.0, y / 4.0, 4, 37)
			return _shade("7a5434", 0.56 if ridge < 0.32 else 0.78 + ridge * 0.34 + fine * 0.1)
		"log_top":
			var r := Vector2(x - 15.5, y - 15.5).length() + soft * 2.0
			if r >= 15.0:
				return _shade("7a5434", 0.8 + fine * 0.2)
			return _shade("d3a673", (0.8 if int(r) % 4 == 0 else 1.0) + fine * 0.05)
		"sand":
			var ripple := sin((y + _smooth(x, y, 16, 41) * 9.0) * TAU / 8.0)
			return _shade("f0dba0", 0.93 + ripple * 0.04 + fine * 0.07)
		"snow":
			return Color.WHITE if fine > 0.95 else _shade("f6f9ff", 0.93 + soft * 0.07)
		"brick":
			var row := y / 8
			var bx := posmod(x + (row % 2) * 8, 32)
			if y % 8 >= 6 or bx % 16 >= 14:
				return _shade("d9cfc4", 0.84 + fine * 0.14)
			var edge := 0.14 if y % 8 == 0 or bx % 16 == 0 else (-0.14 if y % 8 == 5 or bx % 16 == 13 else 0.0)
			return _shade("b9513f", 0.84 + _rand(row, bx / 16, 8) * 0.22 + edge + blot * 0.1)
		"stone_brick":
			var row := y / 16
			var bx := posmod(x + row * 16, 32)
			if y % 16 >= 14 or bx >= 30:
				return _shade("8f939b", 0.62)
			var edge := 0.14 if y % 16 < 2 or bx < 2 else (-0.14 if y % 16 > 11 or bx > 27 else 0.0)
			return _shade("9ca1a9", 0.86 + soft * 0.14 + fine * 0.08 + edge)
		"roof":
			var row := y / 8
			var sx := posmod(x + (row % 2) * 4, 8)
			var drop := 7.0 - (sx - 3.5) * (sx - 3.5) * 0.22
			if y % 8 > drop or sx == 0:
				return _shade("ffffff", 0.6)
			return _shade("ffffff", 1.0 - (y % 8) * 0.035 - fine * 0.05)
		"marble":
			var vein := absf(_smooth(x + soft * 10.0, y, 8, 43) - 0.5) < 0.04
			return _shade("f2f1ee", 0.84 if vein else 0.95 + blot * 0.05)
		"water":
			var w := _shade("2f8fd8", 0.9 + soft * 0.14 + blot * 0.07)
			w.a = 0.68
			return w
		"glass":
			var rim := mini(mini(x, y), mini(31 - x, 31 - y))
			if rim < 2:
				return Color(0.88, 0.96, 1.0, 0.9)
			var glint := x + y
			if (glint >= 18 and glint <= 20 or glint == 23) and x > 3 and y > 3:
				return Color(1, 1, 1, 0.55)
			return Color(0.75, 0.92, 1.0, 0.14)
		"crack1", "crack2", "crack3", "crack4", "checker", "pad", "tnt_side", "tnt_top":
			return _classic(tile, x / 2, y / 2) # flat patterns stay crisp
	var base_color := _classic(tile, x / 2, y / 2)
	var here := base_color.get_luminance()
	var above := _classic(tile, x / 2, posmod(y - 1, 32) / 2).get_luminance()
	var f := 0.95 + fine * 0.07 + (soft - 0.5) * 0.08 + clampf((here - above) * 0.5, -0.12, 0.12)
	return Color(clampf(base_color.r * f, 0, 1), clampf(base_color.g * f, 0, 1), clampf(base_color.b * f, 0, 1), base_color.a)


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
		"brick_plain":
			var row := y / 4
			if y % 4 == 3 or (x + (row % 2) * 4) % 8 == 7:
				return _shade("ffffff", 0.66)
			return _shade("ffffff", 0.82 + _n[row * 16 + ((x + (row % 2) * 4) / 8)] * 0.18)
		"planks_plain":
			if y % 4 == 3 or (x == (5 if (y / 4) % 2 == 0 else 12)):
				return _shade("ffffff", 0.68)
			return _shade("ffffff", 0.88 + _n[(y / 4) * 16 + (x / 4)] * 0.1 + n * 0.03)
		"obsidian":
			return _shade("6a4a8c", 0.9) if m > 0.86 else _shade("2a1f3a", 0.8 + n * 0.3 + m * 0.2)
		"gem": # cut facets, tinted per gem
			var rim := mini(mini(x, y), mini(15 - x, 15 - y))
			if rim < 3: # bevel: lit from the top left
				return _shade("ffffff", 0.98 if mini(x, y) == rim else 0.62)
			if (x == 5 and y >= 4 and y <= 7) or (y == 4 and x >= 5 and x <= 8):
				return Color.WHITE
			return _shade("ffffff", 0.9 if x + y < 15 else 0.76)
		"sandstone":
			if y == 0 or y == 15:
				return _shade("e2c684", 1.06)
			return _shade("e2c684", (0.82 if y % 5 == 4 else 0.94) + n * 0.07)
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
