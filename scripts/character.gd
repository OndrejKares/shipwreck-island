extends Node3D
## A blocky low-poly person (used for the player and the crew).
## Its feet are at y = 0 and it faces -Z. About 5.5 units tall.

const Kit = preload("res://scripts/mesh_kit.gd")

const SKIN := Color8(234, 184, 146)

var _legs: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _phase := 0.0
var _wave_time := 0.0
var _pose_time := 0.0

## What the arms and legs do when not walking: "" (stand), "sit", "lie",
## "warm" (hands to the fire), "stretch", "hammer", "look" (telescope), "climb".
var pose := ""


## shirt/pants/hat: colors. stripe: a white stripe on the shirt like a sailor.
func build(shirt: Color, pants: Color, hat: Color, stripe: bool) -> void:
	var no := {"solid": false}
	for side in [-1, 1]:
		var hip := Node3D.new()
		hip.position = Vector3(0.45 * side, 2.0, 0)
		add_child(hip)
		Kit.part(hip, Vector3(0.8, 2.0, 0.85), Kit.at(0, -1.0, 0), pants, no)
		Kit.part(hip, Vector3(0.85, 0.35, 1.0), Kit.at(0, -1.85, -0.1), Color8(58, 50, 46), no) # shoe
		_legs.append(hip)

		var shoulder := Node3D.new()
		shoulder.position = Vector3(1.25 * side, 3.65, 0)
		add_child(shoulder)
		Kit.part(shoulder, Vector3(0.6, 1.5, 0.65), Kit.at(0, -0.7, 0), shirt, no)
		Kit.part(shoulder, Vector3(0.55, 0.4, 0.6), Kit.at(0, -1.6, 0), SKIN, no) # hand
		_arms.append(shoulder)

	Kit.part(self, Vector3(1.9, 1.8, 1.1), Kit.at(0, 2.9, 0), shirt, no)
	if stripe:
		Kit.part(self, Vector3(1.95, 0.25, 1.15), Kit.at(0, 2.6, 0), Color8(244, 238, 222), no)
	Kit.part(self, Vector3(1.3, 1.3, 1.3), Kit.at(0, 4.5, 0), SKIN, no) # head
	# Eyes and a smile, so the face shows which way they're looking
	for side in [-1, 1]:
		Kit.part(self, Vector3(0.18, 0.18, 0.05), Kit.at(0.28 * side, 4.62, -0.66), Color8(46, 42, 40), no)
	Kit.part(self, Vector3(0.45, 0.1, 0.05), Kit.at(0, 4.22, -0.66), Color8(150, 80, 70), no)
	# Cap
	Kit.part(self, Vector3(1.4, 0.45, 1.4), Kit.at(0, 5.3, 0), hat, no)
	Kit.part(self, Vector3(1.42, 0.15, 1.42), Kit.at(0, 5.12, 0), Color8(60, 90, 140), no)


## Swings arms and legs. speed_fraction: 0 = standing still, 1 = walking.
func animate(delta: float, speed_fraction: float) -> void:
	if speed_fraction > 0.05:
		_phase += delta * 10.0 * clampf(speed_fraction, 0.4, 1.2)
	else:
		_phase = lerpf(_phase, roundf(_phase / PI) * PI, clampf(delta * 10.0, 0, 1))
	var swing := sin(_phase) * 0.6 * clampf(speed_fraction * 2.0, 0, 1)
	_legs[0].rotation.x = swing
	_legs[1].rotation.x = -swing
	_pose_time += delta
	if pose != "" and _apply_pose():
		return
	if _wave_time > 0.0:
		_wave_time -= delta
		_arms[0].rotation.x = -swing
		_arms[1].rotation = Vector3(0, 0, 2.6 + sin(_wave_time * 12.0) * 0.35)
	else:
		_arms[0].rotation.x = -swing
		_arms[1].rotation = Vector3(swing, 0, 0)


## Puts arms and legs in the current pose. Returns false when the arms are
## free (so a wave still shows).
func _apply_pose() -> bool:
	var t := _pose_time
	match pose:
		"sit":
			for leg in _legs:
				leg.rotation.x = PI / 2.0
			if _wave_time > 0.0:
				return false
			_arms[0].rotation = Vector3(0.5, 0, 0)
			_arms[1].rotation = Vector3(0.5, 0, 0)
		"lie":
			for leg in _legs:
				leg.rotation.x = 0.0
			_arms[0].rotation = Vector3(0, 0, -0.15)
			_arms[1].rotation = Vector3(0, 0, 0.15)
		"warm":
			_arms[0].rotation = Vector3(1.2 + sin(t * 2.0) * 0.1, 0, 0)
			_arms[1].rotation = Vector3(1.2 - sin(t * 2.0) * 0.1, 0, 0)
		"stretch":
			var up := 2.7 + sin(t * 3.0) * 0.2
			_arms[0].rotation = Vector3(0, 0, -up)
			_arms[1].rotation = Vector3(0, 0, up)
		"hammer":
			_arms[0].rotation = Vector3(0.9, 0, 0)
			_arms[1].rotation = Vector3(1.2 + 1.3 * absf(sin(t * TAU * 1.2)), 0, 0)
		"look":
			_arms[0].rotation = Vector3(1.6, 0, 0.3)
			_arms[1].rotation = Vector3(1.9, 0, -0.2)
		"climb":
			var c := sin(t * 8.0) * 0.4
			_arms[0].rotation = Vector3(PI - 0.4 + c, 0, 0)
			_arms[1].rotation = Vector3(PI - 0.4 - c, 0, 0)
			_legs[0].rotation.x = c
			_legs[1].rotation.x = -c
		_:
			return false
	return true


## Waves the right arm for a few seconds.
func wave(seconds := 3.0) -> void:
	_wave_time = seconds


## Holds both arms forward (carrying something). angle: how high, in radians.
func hold_arms_out(holding: bool, angle := 1.3) -> void:
	if holding:
		for arm in _arms:
			arm.rotation = Vector3(angle, 0, 0)


## Swings the right arm up and down, like hammering. t counts down to 0.
func swing_arm(t: float) -> void:
	_arms[1].rotation = Vector3(1.2 + 1.3 * absf(sin(t * TAU * 2.0)), 0, 0)
