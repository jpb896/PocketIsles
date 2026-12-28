class_name IconBaker
extends Node
## Photographs every item once at start-up into a single picture for the menus.

const CELL := 96
const COLS := 12

static var texture: Texture2D


static func region(index: int) -> Rect2:
	return Rect2((index % COLS) * CELL, (index / COLS) * CELL, CELL, CELL)


static func icon(index: int) -> AtlasTexture:
	var t := AtlasTexture.new()
	t.atlas = texture
	t.region = region(index)
	return t


func bake(block_mats: Array[ShaderMaterial], mob_mat: ShaderMaterial) -> void:
	if texture:
		return
	var mats: Array[ShaderMaterial] = []
	for m in [block_mats[0], block_mats[1], mob_mat]:
		var copy: ShaderMaterial = m.duplicate()
		copy.set_shader_parameter("fog_end", 100000.0)
		copy.set_shader_parameter("day", Color.WHITE)
		mats.append(copy)
	var rows := ceili(BlockDB.items.size() / float(COLS))
	var vp := SubViewport.new()
	vp.size = Vector2i(COLS * CELL, rows * CELL)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.size = rows
	cam.position = Vector3(COLS * 0.5, -rows * 0.5, 50)
	cam.far = 100.0
	vp.add_child(cam)
	cam.make_current()
	var turn := Basis(Vector3.RIGHT, 0.5) * Basis(Vector3.UP, -0.65)
	var rng := RandomNumberGenerator.new()
	for it in BlockDB.items:
		var node := MeshInstance3D.new()
		if it.type == "mob":
			node.mesh = Mobs.build_mesh(it.key.trim_prefix("mob_"), mats[2])
		else:
			var m := Mesher.new()
			if it.type == "tree":
				rng.seed = 5
				for c: Array in Terrain.tree(it.key.trim_prefix("tree_"), rng):
					m.block(c[1], Vector3(c[0]))
			else:
				m.block(it.id)
			node.mesh = Mesher.to_mesh([m.solid.arrays(), m.clear.arrays()], mats)
		var box := (Transform3D(turn, Vector3.ZERO) * node.mesh.get_aabb())
		var tight := AABB()
		var first := true
		for s in node.mesh.get_surface_count():
			for v: Vector3 in node.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
				var p := turn * v
				tight = AABB(p, Vector3.ZERO) if first else tight.expand(p)
				first = false
		box = tight
		var fit := 0.86 / maxf(box.size.x, box.size.y)
		var slot := Vector3(it.index % COLS + 0.5, -(it.index / COLS) - 0.5, 0)
		node.transform = Transform3D(turn.scaled(Vector3.ONE * fit), slot - box.get_center() * fit)
		vp.add_child(node)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	texture = ImageTexture.create_from_image(img)
	vp.queue_free()
