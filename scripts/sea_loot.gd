extends Node3D
## Barrels, crates and bundles floating in the sea near the beach. They bob on
## the waves and drift slowly to the shore, where they break open into the
## things inside. With the fishing rod you can hook one and reel it in.
##
## They aren't saved: new ones keep floating in, so there is always more to
## build with, even when the wreck is all taken apart.

signal washed_ashore(contents: Array, where: Vector3)

const Config = preload("res://scripts/config.gd")
const Kit = preload("res://scripts/mesh_kit.gd")
const IslandBuilder = preload("res://scripts/island_builder.gd")

const X_RANGE := [-110.0, 120.0] # along the beach, around the wreck and the pier

var floats: Array = [] # {node, contents, x, out, phase}
var _timer := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	name = "SeaLoot"
	_rng.randomize()
	for i in 3:
		_spawn(_rng.randf_range(18.0, 50.0))


func _process(delta: float) -> void:
	_timer += delta
	if _timer >= Config.SEA_LOOT_EVERY:
		_timer = 0.0
		if floats.size() < Config.SEA_LOOT_MAX:
			_spawn(_rng.randf_range(45.0, 70.0))

	var time := Time.get_ticks_msec() / 1000.0
	for f in floats.duplicate():
		if f.get("hooked", false):
			continue
		f.out -= Config.SEA_LOOT_DRIFT_SPEED * delta
		var node: Node3D = f.node
		var shore := IslandBuilder.coast_z(f.x)
		node.position = Vector3(f.x, IslandBuilder.WATER_LEVEL - 0.2 + sin(time * 1.6 + f.phase) * 0.35, shore + f.out)
		node.rotation = Vector3(sin(time * 1.1 + f.phase) * 0.15, f.phase, cos(time * 1.3 + f.phase) * 0.12)
		if f.out <= 4.0:
			floats.erase(f)
			var land := Vector3(f.x, 0, shore - 7.0)
			node.queue_free()
			washed_ashore.emit(f.contents, land)


## The floating thing closest to `from` within `reach`, or {}.
func nearest(from: Vector3, reach: float) -> Dictionary:
	var best := {}
	var best_d := reach
	for f in floats:
		if f.get("hooked", false):
			continue
		var d := Vector2(from.x - f.node.position.x, from.z - f.node.position.z).length()
		if d < best_d:
			best = f
			best_d = d
	return best


## Reels a floating thing in to `to`, then calls done(contents).
func reel_in(f: Dictionary, to: Vector3, done: Callable) -> void:
	f["hooked"] = true
	var node: Node3D = f.node
	var tween := create_tween()
	tween.tween_property(node, "position", to + Vector3(0, 1.5, 0), 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(node, "scale", Vector3(0.1, 0.1, 0.1), 0.2)
	await tween.finished
	floats.erase(f)
	node.queue_free()
	done.call(f.contents)


func _spawn(out: float) -> void:
	var loot: Dictionary = Config.SEA_LOOT[_rng.randi_range(0, Config.SEA_LOOT.size() - 1)]
	var node := Node3D.new()
	add_child(node)
	var wood := Color8(150, 105, 65)
	match loot.kind:
		"barrel":
			Kit.part(node, Vector3(2.8, 2.2, 2.2), Transform3D.IDENTITY, wood, {"solid": false, "shape": "cylinder"})
			for x in [-0.9, 0.9]:
				Kit.part(node, Vector3(0.25, 2.3, 2.3), Kit.at(x, 0, 0), Color8(92, 100, 108), {"solid": false, "shape": "cylinder"})
		"crate":
			Kit.part(node, Vector3(2.6, 2.6, 2.6), Transform3D.IDENTITY, Color8(196, 148, 98), {"solid": false})
			Kit.part(node, Vector3(2.7, 0.4, 2.7), Transform3D.IDENTITY, Color8(138, 92, 58), {"solid": false})
			Kit.part(node, Vector3(0.4, 2.7, 2.7), Transform3D.IDENTITY, Color8(138, 92, 58), {"solid": false})
		_:
			Kit.part(node, Vector3(2.4, 2.0, 2.4), Transform3D.IDENTITY, Config.MATERIALS.Cloth.color, {"solid": false, "shape": "ball"})
			Kit.part(node, Vector3(0.4, 2.1, 2.5), Transform3D.IDENTITY, Config.MATERIALS.Rope.color, {"solid": false})
	var x := _rng.randf_range(X_RANGE[0], X_RANGE[1])
	floats.append({"node": node, "contents": loot.contents, "x": x, "out": out, "phase": _rng.randf_range(0, TAU)})
	node.position = Vector3(x, IslandBuilder.WATER_LEVEL, IslandBuilder.coast_z(x) + out)
