class_name CharacterModel
extends Node3D
## Procedural stylised human. Origin at the feet, faces -Z, about 1.8 m tall.
##
## One Skeleton3D and four skinned meshes (limbs, torso, head, face details). Every part is a smooth
## loft, coloured per vertex, so that all characters share one material. Part geometry is cached by
## shape, finished meshes by look.
##
## Seating: with pose "sit" the origin is on the floor under the pelvis, and the seat surface is
## SIT_SEAT_Y above it. With pose "drive" the seat surface is DRIVE_SEAT_Y above the origin.
## `head` is at eye height in the skull. `hand_r` is in the right palm; its -Y axis points along the fingers.

const SIT_SEAT_Y := 0.45
const DRIVE_SEAT_Y := 0.28
const KINDS: Array[String] = ["player", "civilian", "junkie", "mugger", "police", "bouncer", "driver", "dancer"]
const POSES: Array[String] = ["normal", "sit", "drive", "downed", "dance", "cuffed"]

const ANIM_MAX_DIST := 80.0
const ANIM_HALF_DIST := 35.0
const VIS_END := 220.0
const BPM := 126.0
const PUNCH_TIME := 0.35
const WAVE_TIME := 1.7
const VOMIT_TIME := 1.2
const BLEND_TIME := 0.28

# Bones.
enum { HIPS, SPINE, CHEST, NECK, HEAD, UARM_L, FARM_L, HAND_L, UARM_R, FARM_R, HAND_R, THIGH_L, SHIN_L, FOOT_L, THIGH_R, SHIN_R, FOOT_R, BONES }
# Extra entries in a pose array, after the bone rotations.
const P_HIP := BONES          # pelvis offset (m)
const P_ROT := BONES + 1      # rotation of the whole body about the feet
const P_POS := BONES + 2      # offset of the whole body (m)
const P_COUNT := BONES + 3

const BONE_NAMES: Array[String] = ["hips", "spine", "chest", "neck", "head", "uarm_l", "farm_l", "hand_l", "uarm_r", "farm_r", "hand_r", "thigh_l", "shin_l", "foot_l", "thigh_r", "shin_r", "foot_r"]
const BONE_PARENT: Array[int] = [-1, 0, 1, 2, 3, 2, 5, 6, 2, 8, 9, 0, 11, 12, 0, 14, 15]

const Y_HIP := 0.92
const Y_KNEE := 0.50
const Y_ANKLE := 0.085
const Y_SHOULDER := 1.395
const Y_ELBOW := 1.145
const Y_WRIST := 0.89
const L_THIGH := Y_HIP - Y_KNEE
const L_SHIN := Y_KNEE - Y_ANKLE
const L_LEG := L_THIGH + L_SHIN

# Colour slots.
enum { SKIN, TOP, TOP2, BOT, BOT2, SHOE, SOLE, HAIR, HAT, HAT2, ACC, WHITE, BLACK, HIVIS, REFL, LIP, IRIS, LID, MASK, TIGHTS, TOPS, BOTS, SLOTS }

# Body builds.
enum { AVG, SLIM, BROAD, FEM, BELLY }
const SHOULDER_X: Array[float] = [0.180, 0.160, 0.222, 0.150, 0.187]
const HIP_X: Array[float] = [0.088, 0.080, 0.104, 0.090, 0.094]
const LIMB: Array[float] = [1.0, 0.86, 1.27, 0.86, 1.08]

# How vertices follow the bones.
enum { W_TORSO, W_NECK, W_HEAD, W_ARM_L, W_ARM_R, W_LEG_L, W_LEG_R, W_FOOT_L, W_FOOT_R, W_HAND_L, W_HAND_R, W_HIPS }

const SKIN_TONES: Array[Color] = [Color("efd3c2"), Color("e6bfa6"), Color("d8ab8c"), Color("bd9071"), Color("96694e"), Color("76503b"), Color("5a3c2d")]
const HAIR_TONES: Array[Color] = [Color("17110e"), Color("2b1a11"), Color("4a2c18"), Color("7a4a22"), Color("b98a45"), Color("dcc07c"), Color("9a3d18")]
const PARTY_HAIR: Array[Color] = [Color("e0308a"), Color("2f8fe0"), Color("30c070"), Color("8a3fd0")]

# --- public state ---
var speed: float = 0.0
var on_ground: bool = true
var drunk: float = 0.0
var pose: String = "normal"
var head: Node3D
var hand_r: Node3D

# --- static caches ---
static var _parts: Dictionary = {}
static var _meshes: Dictionary = {}
static var _skins: Dictionary = {}
static var _mat: ShaderMaterial
static var _sick_mesh: SphereMesh
static var _sick_ramp: Curve

# --- instance state ---
var _skel: Skeleton3D
var _mi_limbs: MeshInstance3D
var _mi_torso: MeshInstance3D
var _mi_head: MeshInstance3D
var _mi_face: MeshInstance3D
var _sick: CPUParticles3D
var _scale := 1.0
var _hunch := 0.0
var _arm_out := 0.10
var _dance_style := 0
var _first_person := false
var _tgt := PackedVector3Array()
var _cur := PackedVector3Array()
var _from := PackedVector3Array()
var _t := 0.0
var _phase := 0.0
var _spd := 0.0
var _acc := 0.0
var _odd := false
var _state := ""
var _blend := 1.0
var _punch_t := -1.0
var _punch_side := 1.0
var _wave_t := -1.0
var _vomit_t := -1.0
var _sick_wait := false


# ------------------------------------------------------------------ public API

func setup(look_seed: int, kind: String) -> void:
	if _skel != null:
		remove_child(_skel)
		_skel.queue_free()
		_sick = null
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(look_seed * 7919 + hash(kind))
	var look := _make_look(rng, kind, look_seed)
	_scale = look.scale
	_hunch = look.hunch
	_arm_out = 0.17 if look.build == BROAD else 0.10
	_dance_style = absi(look_seed) % 3
	_t = rng.randf() * 20.0
	_phase = rng.randf()
	_build_nodes(look)
	_tgt.resize(P_COUNT)
	_cur.resize(P_COUNT)
	_from.resize(P_COUNT)
	_state = pose
	_blend = 1.0
	_animate(0.0)
	set_first_person(_first_person)


func punch() -> void:
	_punch_t = 0.0
	_punch_side = -_punch_side


func wave() -> void:
	_wave_t = 0.0


func vomit() -> void:
	_vomit_t = 0.0
	if _skel == null:
		return
	if _sick == null:
		_make_sick()
	_sick_wait = true


func set_first_person(on: bool) -> void:
	_first_person = on
	if _skel == null:
		return
	var mode := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if on else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_mi_head.cast_shadow = mode
	_mi_torso.cast_shadow = mode
	_mi_face.visible = not on


# ------------------------------------------------------------------ nodes

func _build_nodes(look: Dictionary) -> void:
	var b: int = look.build
	_skel = Skeleton3D.new()
	_skel.name = "Skel"
	for i in BONES:
		_skel.add_bone(BONE_NAMES[i])
		_skel.set_bone_parent(i, BONE_PARENT[i])
		var p := _joint(i, b)
		if BONE_PARENT[i] >= 0:
			p -= _joint(BONE_PARENT[i], b)
		_skel.set_bone_rest(i, Transform3D(Basis.IDENTITY, p))
		_skel.set_bone_pose_position(i, p)
	_skel.scale = Vector3.ONE * _scale
	add_child(_skel)
	if not _skins.has(b):
		_skins[b] = _skel.create_skin_from_rest_transforms()
	var meshes := _get_meshes(look)
	_mi_limbs = _add_mesh(meshes[0], b, true)
	_mi_torso = _add_mesh(meshes[1], b, true)
	_mi_head = _add_mesh(meshes[2], b, true)
	_mi_face = _add_mesh(meshes[3], b, false)
	head = _attach(HEAD, Vector3(0, 0.135, -0.02))
	head.name = "Head"
	hand_r = _attach(HAND_R, Vector3(-0.012, -0.085, 0))
	hand_r.name = "HandR"


func _add_mesh(mesh: ArrayMesh, build: int, main: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.skin = _skins[build]
	_skel.add_child(mi)
	mi.skeleton = NodePath("..")
	mi.visibility_range_end = VIS_END if main else 70.0
	if not main:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _attach(bone: int, offset: Vector3) -> Node3D:
	var a := BoneAttachment3D.new()
	_skel.add_child(a)
	a.bone_idx = bone
	var n := Node3D.new()
	n.position = offset
	a.add_child(n)
	return n


static func _joint(i: int, b: int) -> Vector3:
	var sx := SHOULDER_X[b]
	var hx := HIP_X[b]
	match i:
		HIPS: return Vector3(0, 0.95, 0)
		SPINE: return Vector3(0, 1.05, 0)
		CHEST: return Vector3(0, 1.24, 0)
		NECK: return Vector3(0, 1.47, 0.012)
		HEAD: return Vector3(0, 1.555, 0.005)
		UARM_L: return Vector3(-sx, Y_SHOULDER, 0.005)
		FARM_L: return Vector3(-sx, Y_ELBOW, 0.005)
		HAND_L: return Vector3(-sx, Y_WRIST, 0.005)
		UARM_R: return Vector3(sx, Y_SHOULDER, 0.005)
		FARM_R: return Vector3(sx, Y_ELBOW, 0.005)
		HAND_R: return Vector3(sx, Y_WRIST, 0.005)
		THIGH_L: return Vector3(-hx, Y_HIP, 0)
		SHIN_L: return Vector3(-hx, Y_KNEE, 0)
		FOOT_L: return Vector3(-hx, Y_ANKLE, 0)
		THIGH_R: return Vector3(hx, Y_HIP, 0)
		SHIN_R: return Vector3(hx, Y_KNEE, 0)
		_: return Vector3(hx, Y_ANKLE, 0)


func _make_sick() -> void:
	if _sick_mesh == null:
		_sick_mesh = SphereMesh.new()
		_sick_mesh.radius = 0.022
		_sick_mesh.height = 0.044
		_sick_mesh.radial_segments = 6
		_sick_mesh.rings = 3
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.55, 0.62, 0.16)
		m.roughness = 0.3
		m.emission_enabled = true
		m.emission = Color(0.10, 0.12, 0.02)
		_sick_mesh.material = m
		_sick_ramp = Curve.new()
		_sick_ramp.add_point(Vector2(0, 0.6))
		_sick_ramp.add_point(Vector2(0.4, 1.0))
		_sick_ramp.add_point(Vector2(1, 0.5))
	_sick = CPUParticles3D.new()
	_sick.emitting = false
	_sick.one_shot = true
	_sick.amount = 90
	_sick.lifetime = 0.6
	_sick.explosiveness = 0.0
	_sick.local_coords = false
	_sick.mesh = _sick_mesh
	_sick.direction = Vector3(0, -0.7, -1)
	_sick.spread = 8.0
	_sick.initial_velocity_min = 0.6
	_sick.initial_velocity_max = 1.2
	_sick.gravity = Vector3(0, -7.5, 0)
	_sick.scale_amount_min = 0.5
	_sick.scale_amount_max = 1.4
	_sick.scale_amount_curve = _sick_ramp
	_sick.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sick.position = Vector3(0, -0.075, -0.10)
	head.add_child(_sick)


# ------------------------------------------------------------------ animation

func _process(delta: float) -> void:
	if _skel == null:
		return
	_acc += delta
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var d2 := cam.global_position.distance_squared_to(global_position)
		if d2 > ANIM_MAX_DIST * ANIM_MAX_DIST:
			_acc = 0.0
			return
		if d2 > ANIM_HALF_DIST * ANIM_HALF_DIST:
			_odd = not _odd
			if _odd:
				return
	var dt := minf(_acc, 0.1)
	_acc = 0.0
	_animate(dt)


func _animate(dt: float) -> void:
	_t += dt
	_spd = lerpf(_spd, speed, 1.0 - exp(-10.0 * dt))
	var state := pose
	if state == "normal" and not on_ground:
		state = "air"
	if state != _state:
		_state = state
		_blend = 0.0
		for i in P_COUNT:
			_from[i] = _cur[i]
	_tgt.fill(Vector3.ZERO)
	match state:
		"sit": _pose_sit()
		"drive": _pose_drive()
		"downed": _pose_downed()
		"dance": _pose_dance()
		"air": _pose_air()
		"cuffed":
			_pose_move(dt)
			_arm(-1.0, -0.62, -0.10, 0.0, 0.25, -0.85, 1.0)
			_arm(1.0, -0.62, -0.10, 0.0, 0.25, -0.85, 1.0)
			_tgt[CHEST].x -= 0.10
			_tgt[HEAD].x -= 0.15
		_: _pose_move(dt)
	_overlays(dt)

	# Cross-fade from the pose at the last change.
	if _blend < 1.0:
		_blend = minf(_blend + dt / BLEND_TIME, 1.0)
		var w := smoothstep(0.0, 1.0, _blend)
		for i in P_COUNT:
			_cur[i] = _from[i].lerp(_tgt[i], w)
	else:
		for i in P_COUNT:
			_cur[i] = _tgt[i]
	for i in BONES:
		_skel.set_bone_pose_rotation(i, Quaternion.from_euler(_cur[i]))
	_skel.set_bone_pose_position(HIPS, Vector3(0, 0.95, 0) + _cur[P_HIP])
	_skel.transform = Transform3D(Basis.from_euler(_cur[P_ROT]).scaled(Vector3.ONE * _scale), _cur[P_POS] * _scale)


## Arm target. s: -1 left, 1 right. fwd: swing to the front, out: away from the body,
## twist: turn about the vertical (+ = inwards), elbow: bend, side: forearm sideways (+ = outwards).
func _arm(s: float, fwd: float, out: float, twist: float, elbow: float, side: float, w: float) -> void:
	var u := UARM_R if s > 0.0 else UARM_L
	_tgt[u] = _tgt[u].lerp(Vector3(fwd, twist * s, out * s), w)
	_tgt[u + 1] = _tgt[u + 1].lerp(Vector3(elbow, 0.0, side * s), w)


## Leg by two-bone IK. fwd / lift / out: ankle position relative to standing. pitch: foot, + = toes up.
## The pelvis offset must be set first.
func _leg(s: float, fwd: float, lift: float, out: float, pitch: float) -> void:
	var th := THIGH_R if s > 0.0 else THIGH_L
	var hip := _tgt[P_HIP]
	var h := maxf(L_LEG + hip.y - lift, 0.05)
	var f := fwd + hip.z
	var d := clampf(sqrt(f * f + h * h), 0.25, L_LEG - 0.002)
	var knee := PI - acos(clampf((L_THIGH * L_THIGH + L_SHIN * L_SHIN - d * d) / (2.0 * L_THIGH * L_SHIN), -1.0, 1.0))
	var up := acos(clampf((L_THIGH * L_THIGH + d * d - L_SHIN * L_SHIN) / (2.0 * L_THIGH * d), -1.0, 1.0))
	var thigh := atan2(f, h) + up
	var side := (out - s * hip.x) / maxf(h, 0.3)
	_tgt[th] = Vector3(thigh, 0.0, side * s) - _tgt[HIPS]
	_tgt[th + 1] = Vector3(-knee, 0.0, 0.0)
	_tgt[th + 2] = Vector3(pitch - thigh + knee, 0.0, -side * s)


func _pose_move(dt: float) -> void:
	var v := absf(_spd)
	var move := smoothstep(0.05, 0.9, v)
	var run := smoothstep(2.0, 4.6, v)
	var stride := minf(0.58 + 0.49 * v, 3.5)
	_phase = fposmod(_phase + _spd / stride * dt, 1.0)
	var duty := lerpf(0.60, 0.32, run)
	var reach := minf(stride * duty * 0.5, 0.47) * move
	var sway := sin(_t * 0.9)
	var breathe := sin(_t * 1.9)
	var ph := _phase * TAU
	# Pelvis: low enough for the planted foot to reach, with a bob at twice the step rate.
	var low := (L_LEG - sqrt(L_LEG * L_LEG - reach * reach * 0.72)) * lerpf(0.58, 0.62, run)
	var bob := lerpf(low * 0.60, 0.040, run) * move * -cos(2.0 * ph - lerpf(0.15, -0.9, run))
	var crouch := _hunch * 0.05 + drunk * 0.03
	_tgt[P_HIP] = Vector3(sway * 0.014 * (1.0 - move) + sin(ph) * 0.018 * move * (1.0 - run),
		-0.008 - low - crouch - run * 0.02 + bob, 0.0)
	var twist := cos(ph) * lerpf(0.10, 0.16, run) * move
	_tgt[HIPS] = Vector3(0.0, -twist, sin(ph) * 0.035 * move)
	var width := 0.022 + drunk * 0.075 - run * 0.03
	_step(-1.0, _phase, duty, reach, run, move, width)
	_step(1.0, fposmod(_phase + 0.5, 1.0), duty, reach, run, move, width)
	# Upper body.
	var lean := 0.03 * move + 0.17 * run
	_tgt[SPINE] = Vector3(-lean - _hunch * 0.26 + breathe * 0.006, twist * 1.2, -sin(ph) * 0.03 * move)
	_tgt[CHEST] = Vector3(-lean * 0.4 - _hunch * 0.34 + breathe * 0.012, twist * 1.1, sway * -0.012)
	_tgt[NECK] = Vector3(lean * 0.4 - _hunch * 0.16, -twist * 0.7, 0.0)
	_tgt[HEAD] = Vector3(lean * 0.7 + _hunch * 0.44 + breathe * 0.008, -twist * 0.7 + sin(_t * 0.37) * 0.22 * (1.0 - move), sway * 0.02)
	# Arms counter-swing. The left leg is in front at phase 0.
	var c := cos(ph)
	var amp := lerpf(0.42, 0.85, run) * move
	var bend := lerpf(0.18 + 0.16 * move, 1.55, run) + _hunch * 0.45
	var out := _arm_out + run * 0.10 + drunk * (0.14 + 0.10 * sin(_t * 2.1))
	var base := 0.03 + run * 0.02 + _hunch * 0.28
	_arm(-1.0, base - c * amp, out, run * 0.25, bend - c * amp * 0.35, 0.0, 1.0)
	_arm(1.0, base + c * amp, out, run * 0.25, bend + c * amp * 0.35, 0.0, 1.0)
	_sway(1.0)


func _step(s: float, p: float, duty: float, reach: float, run: float, move: float, width: float) -> void:
	var f: float
	var lift := 0.0
	var pitch: float
	var toe := lerpf(-0.62, -0.95, run)
	var strike := lerpf(0.30, 0.02, run)
	if p < duty:
		var u := p / duty
		f = reach * (1.0 - 2.0 * u)
		pitch = strike * (1.0 - smoothstep(0.0, 0.22, u)) + toe * smoothstep(0.55, 1.0, u)
	else:
		var u := (p - duty) / (1.0 - duty)
		f = -reach * cos(PI * u)
		lift = sin(PI * u) * lerpf(0.045, 0.10, run) + sin(PI * minf(u * 1.45, 1.0)) * run * 0.24
		pitch = lerpf(toe, strike, smoothstep(0.0, 0.85, u))
	pitch *= move
	# The foot rolls over the toes or the heel, so the ankle goes up.
	if pitch < 0.0:
		lift += sin(-pitch) * 0.125
		f += (1.0 - cos(pitch)) * 0.125
	else:
		lift += sin(pitch) * 0.05
	_leg(s, f, lift * move, width, pitch)


## Drunk lean and wobble of the whole body about the feet.
func _sway(k: float) -> void:
	if drunk <= 0.001:
		return
	var a := drunk * k
	var side := sin(_t * 1.25) * 0.6 + sin(_t * 2.17 + 1.3) * 0.4
	var fore := sin(_t * 0.93 + 0.6) * 0.6 + sin(_t * 1.71) * 0.4
	_tgt[P_ROT] += Vector3(fore * 0.10 - 0.03, 0.0, side * 0.15) * a
	_tgt[SPINE] += Vector3(-0.08 - fore * 0.10, 0.0, -side * 0.16) * a
	_tgt[CHEST] += Vector3(-0.07, sin(_t * 0.8) * 0.12, side * 0.10) * a
	_tgt[HEAD] += Vector3(-0.10 + fore * 0.14, 0.0, sin(_t * 1.25 - 0.9) * 0.26) * a


func _pose_air() -> void:
	var k := sin(_t * 9.0) * 0.08
	_tgt[P_HIP] = Vector3(0, -0.02, 0)
	_leg(-1.0, 0.20, 0.26, 0.05, -0.45)
	_leg(1.0, -0.20, 0.16, 0.05, -0.75)
	_tgt[SPINE].x = -0.12 - _hunch * 0.2
	_tgt[HEAD].x = 0.08
	_arm(-1.0, 0.35 + k, 1.05, 0.0, 0.55, 0.0, 1.0)
	_arm(1.0, -0.15 - k, 1.10, 0.0, 0.55, 0.0, 1.0)


func _pose_sit() -> void:
	var breathe := sin(_t * 1.7)
	_tgt[P_HIP] = Vector3(0, SIT_SEAT_Y + 0.085 - Y_HIP, 0)
	_leg(-1.0, 0.43, 0.0, 0.05, 0.0)
	_leg(1.0, 0.39, 0.0, 0.06, 0.0)
	_tgt[SPINE].x = 0.04 - _hunch * 0.2 + breathe * 0.006
	_tgt[CHEST].x = -0.06 - _hunch * 0.3 + breathe * 0.012
	_tgt[HEAD] = Vector3(_hunch * 0.3 - drunk * 0.35, sin(_t * 0.31) * 0.35, sin(_t * 0.8) * 0.25 * drunk)
	# Hands on the thighs.
	_arm(-1.0, 0.20, 0.10, 0.12, 0.86, 0.0, 1.0)
	_arm(1.0, 0.20, 0.10, 0.12, 0.86, 0.0, 1.0)
	_tgt[HAND_L] = Vector3(0.25, -1.3, 0)
	_tgt[HAND_R] = Vector3(0.25, 1.3, 0)


func _pose_drive() -> void:
	var turn := sin(_t * 0.7) * 0.05
	_tgt[P_HIP] = Vector3(0, DRIVE_SEAT_Y + 0.085 - Y_HIP, 0)
	_leg(-1.0, 0.64, 0.02, 0.03, 0.45)
	_leg(1.0, 0.68, 0.02, 0.01, 0.40)
	_tgt[SPINE].x = 0.14
	_tgt[CHEST].x = 0.02 + sin(_t * 1.7) * 0.01
	_tgt[HEAD] = Vector3(-0.12, turn * 2.0, sin(_t * 0.8) * 0.2 * drunk)
	_arm(-1.0, 0.72 + turn, 0.04, 0.10, 0.74, 0.0, 1.0)
	_arm(1.0, 0.72 - turn, 0.04, 0.10, 0.74, 0.0, 1.0)
	_tgt[HAND_L] = Vector3(0, -0.6, 0)
	_tgt[HAND_R] = Vector3(0, 0.6, 0)


func _pose_downed() -> void:
	# On the back, pelvis at the origin, face up.
	var a := sin(_t * 0.8)
	var b := sin(_t * 0.55 + 1.0)
	_tgt[P_ROT] = Vector3(PI * 0.5, 0.0, 0.0)
	_tgt[P_POS] = Vector3(0, 0.125, -0.92)
	_tgt[HIPS] = Vector3(0, a * 0.04, 0)
	_tgt[SPINE] = Vector3(-0.03, a * 0.05, b * 0.05)
	_tgt[CHEST] = Vector3(-0.02, a * 0.05, b * 0.04)
	_tgt[NECK] = Vector3(-0.10, 0, 0)
	_tgt[HEAD] = Vector3(-0.08, b * 0.55, 0)
	# One knee up, one leg flat.
	var k := 0.62 + a * 0.16
	_tgt[THIGH_L] = Vector3(k, 0, -0.12)
	_tgt[SHIN_L] = Vector3(-k * 2.0, 0, 0)
	_tgt[FOOT_L] = Vector3(k - 0.12, 0, 0)
	_tgt[THIGH_R] = Vector3(0.05, 0, 0.26)
	_tgt[SHIN_R] = Vector3(-0.08, 0, 0)
	_tgt[FOOT_R] = Vector3(-0.35, -0.3, 0)
	# One arm out on the ground, one on the belly.
	_arm(-1.0, 0.02, 1.15 + b * 0.10, 0.0, 0.35 + b * 0.10, 0.0, 1.0)
	_arm(1.0, 0.22 + a * 0.05, 0.42, 0.0, 0.95 + a * 0.12, -0.72, 1.0)


func _pose_dance() -> void:
	var beat := _t * BPM / 60.0
	var hit := absf(sin(PI * beat))              # 0 on the beat
	var half := sin(PI * beat)                   # one full cycle in two beats
	var bar := sin(PI * beat * 0.5)              # one full cycle in four beats
	match _dance_style:
		0:
			# Fist pump, step touch.
			_tgt[P_HIP] = Vector3(half * 0.07, -0.05 - 0.05 * (1.0 - hit), 0)
			_tgt[HIPS] = Vector3(0, half * 0.12, half * 0.05)
			_leg(-1.0, 0.04, maxf(half, 0.0) * 0.09, 0.07, -maxf(half, 0.0) * 0.5)
			_leg(1.0, 0.04, maxf(-half, 0.0) * 0.09, 0.07, -maxf(-half, 0.0) * 0.5)
			_tgt[SPINE] = Vector3(-0.08, -half * 0.10, -half * 0.09)
			_tgt[CHEST] = Vector3(-0.06 - 0.08 * (1.0 - hit), -half * 0.10, -half * 0.05)
			_tgt[HEAD] = Vector3(0.10 - 0.20 * (1.0 - hit), 0, half * 0.08)
			_arm(1.0, 2.35 + 0.30 * hit, 0.25, 0.0, 0.95 - 0.55 * hit, 0.0, 1.0)
			_arm(-1.0, 0.35 + half * 0.15, 0.25, 0.3, 1.55, 0.0, 1.0)
		1:
			# Dad dance: elbows in, arms pump in turn, twist.
			_tgt[P_HIP] = Vector3(bar * 0.05, -0.07 - 0.04 * (1.0 - hit), 0)
			_tgt[HIPS] = Vector3(0, half * 0.22, bar * 0.05)
			_leg(-1.0, 0.07 * half, 0.0, 0.10, 0.0)
			_leg(1.0, -0.07 * half, 0.0, 0.10, 0.0)
			_tgt[SPINE] = Vector3(-0.12, -half * 0.25, -bar * 0.08)
			_tgt[CHEST] = Vector3(-0.05, -half * 0.22, 0)
			_tgt[HEAD] = Vector3(0.12 - 0.12 * (1.0 - hit), half * 0.2, bar * 0.12)
			_arm(1.0, 0.25 + half * 0.50, 0.32, 0.35, 1.65, 0.0, 1.0)
			_arm(-1.0, 0.25 - half * 0.50, 0.32, 0.35, 1.65, 0.0, 1.0)
		_:
			# Hands in the air, hips from side to side.
			_tgt[P_HIP] = Vector3(half * 0.075, -0.045 - 0.03 * (1.0 - hit), 0)
			_tgt[HIPS] = Vector3(0, bar * 0.10, half * 0.12)
			_leg(-1.0, 0.03, 0.0, 0.05, 0.0)
			_leg(1.0, -0.03, 0.0, 0.05, 0.0)
			_tgt[SPINE] = Vector3(0.02, 0, -half * 0.18)
			_tgt[CHEST] = Vector3(0.05, 0, -half * 0.10)
			_tgt[HEAD] = Vector3(0.10, bar * 0.15, half * 0.14)
			_arm(1.0, 2.60, 0.30 + half * 0.22, 0.0, 0.35 + 0.15 * hit, half * 0.25, 1.0)
			_arm(-1.0, 2.60, 0.30 - half * 0.22, 0.0, 0.35 + 0.15 * hit, -half * 0.25, 1.0)
	_sway(0.5)


## One-shot actions on top of the pose.
func _overlays(dt: float) -> void:
	if _punch_t >= 0.0:
		var p := _punch_t / PUNCH_TIME
		_punch_t += dt
		if p >= 1.0:
			_punch_t = -1.0
		else:
			var w := smoothstep(0.0, 0.12, p) * (1.0 - smoothstep(0.75, 1.0, p))
			var e := smoothstep(0.10, 0.42, p) * (1.0 - smoothstep(0.55, 0.95, p))
			var s := _punch_side
			_arm(s, lerpf(0.55, 1.52, e), 0.12 * (1.0 - e), 0.12 * e, lerpf(2.1, 0.06, e), 0.0, w)
			_arm(-s, 0.75, 0.10, 0.25, 2.0, 0.0, w)
			_tgt[HAND_R if s > 0.0 else HAND_L] = Vector3(0, s * 1.3 * w, 0)
			_tgt[SPINE] += Vector3(-0.10 * e, s * lerpf(-0.12, 0.28, e), 0) * w
			_tgt[CHEST] += Vector3(-0.05 * e, s * lerpf(-0.12, 0.30, e), 0) * w
			_tgt[HEAD].y -= s * lerpf(-0.20, 0.50, e) * w
	if _wave_t >= 0.0:
		var p := _wave_t / WAVE_TIME
		_wave_t += dt
		if p >= 1.0:
			_wave_t = -1.0
		else:
			var w := smoothstep(0.0, 0.16, p) * (1.0 - smoothstep(0.82, 1.0, p))
			_arm(1.0, 2.35, 0.55, 0.0, 0.45, sin(_wave_t * 13.0) * 0.42 + 0.05, w)
			_tgt[CHEST].z += -0.06 * w
	if _vomit_t >= 0.0:
		var p := _vomit_t / VOMIT_TIME
		_vomit_t += dt
		if _sick_wait and p > 0.14:
			_sick_wait = false
			_sick.restart()
		if p >= 1.0:
			_vomit_t = -1.0
		else:
			var w := smoothstep(0.0, 0.16, p) * (1.0 - smoothstep(0.80, 1.0, p))
			if _state == "downed":
				w *= 0.25
			var heave := sin(_vomit_t * 17.0) * 0.05
			_tgt[SPINE].x += (-0.48 + heave) * w
			_tgt[CHEST].x += (-0.42 + heave) * w
			_tgt[NECK].x += 0.10 * w
			_tgt[HEAD].x += 0.22 * w
			if _state == "normal":
				_tgt[P_HIP] += Vector3(0, -0.07, 0.09) * w
				_leg(-1.0, 0.0, 0.0, 0.05, 0.0)
				_leg(1.0, 0.0, 0.0, 0.05, 0.0)
			if _state != "cuffed":
				_arm(-1.0, 1.05, 0.05, 0.15, 0.35, 0.0, w)
				_arm(1.0, 1.05, 0.05, 0.15, 0.35, 0.0, w)


# ------------------------------------------------------------------ looks

static func _pick(rng: RandomNumberGenerator, a: Array) -> Variant:
	return a[rng.randi() % a.size()]


static func _make_look(rng: RandomNumberGenerator, kind: String, look_seed: int) -> Dictionary:
	var fem := rng.randf() < 0.5
	var tone := rng.randi() % SKIN_TONES.size()
	var skin := SKIN_TONES[tone]
	var hair := HAIR_TONES[rng.randi() % (HAIR_TONES.size() if tone < 3 else 3)]
	# top: tee, shirt, hoodie, jacket, suit, dress, vest_top. bottom: trousers, shorts, skirt, none.
	var L := {
		build = AVG, scale = rng.randf_range(0.965, 1.03), hunch = 0.0,
		top = "tee", bottom = "trousers", shoes = "trainer", hair = "short", hat = "", extra = "",
		stripes = false, beard = false, mask = "",
	}
	var c: Array[Color] = []
	c.resize(SLOTS)
	c.fill(Color.WHITE)
	c[WHITE] = Color(0.93, 0.93, 0.92)
	c[BLACK] = Color(0.035, 0.035, 0.04)
	c[HIVIS] = Color(0.78, 1.0, 0.08, 0.60)
	c[REFL] = Color(0.92, 0.95, 1.0, 0.66)
	c[IRIS] = Color(0.05, 0.035, 0.03, 0.08)
	c[SOLE] = Color(0.90, 0.90, 0.88)
	c[TOP] = Color("3b4a66")
	c[TOP2] = Color("d8d8d8")
	c[BOT] = _pick(rng, [Color("1d2536"), Color("2b3a55"), Color("17181c"), Color("4b4234"), Color("3a3d42")])
	c[BOT2] = c[BOT]
	c[SHOE] = _pick(rng, [Color("e9e9e9"), Color("1b1b1f"), Color("8c2f2f"), Color("3a2a1e")])
	c[ACC] = Color("e8c04a")
	c[HAT] = Color("20242e")
	c[HAT2] = Color("e6e6e6")
	c[MASK] = Color("101114")
	if fem:
		L.build = FEM
		L.scale = rng.randf_range(0.93, 0.99)
		L.hair = _pick(rng, ["long", "long", "bun", "bob", "pony", "afro"])
	else:
		L.build = _pick(rng, [AVG, AVG, AVG, SLIM, BELLY])
		L.hair = _pick(rng, ["short", "short", "quiff", "bald", "afro", "short"])
		L.beard = rng.randf() < 0.3

	match kind:
		"police":
			L.build = FEM if fem else AVG
			L.scale = 0.99 if fem else 1.03
			L.top = "shirt"
			L.extra = "police"
			L.shoes = "boot"
			L.beard = false
			L.hair = "bun" if fem else "short"
			# Custodian helmet for most of them, flat cap with a chequered band for the rest.
			L.hat = "peaked" if fem else "custodian"
			c[TOP] = Color("10141f")
			c[BOT] = Color("0c0e15")
			c[SHOE] = Color("08080a")
			c[SOLE] = Color("08080a")
			c[HAT] = Color("0d1120")
			c[HAT2] = Color(0.92, 0.95, 1.0, 0.58)
			c[ACC] = Color("dfe4ee")
		"bouncer":
			fem = false
			L.build = BROAD
			L.scale = rng.randf_range(1.05, 1.09)
			L.top = "suit"
			L.extra = "bouncer"
			L.shoes = "boot"
			L.hair = _pick(rng, ["bald", "bald", "short"])
			L.beard = rng.randf() < 0.6
			c[TOP] = Color("0b0b0e")
			c[TOP2] = Color("050506")
			c[BOT] = Color("0b0b0e")
			c[SHOE] = Color(0.02, 0.02, 0.02, 0.12)
			c[SOLE] = Color("050505")
			c[ACC] = Color("08080a")
		"driver":
			L.build = FEM if fem else (_pick(rng, [AVG, BELLY]) as int)
			L.top = "shirt"
			L.extra = "driver"
			L.shoes = "boot"
			L.hat = "peaked"
			L.hair = "bun" if fem else "short"
			c[TOP] = Color("b9d3ea")
			c[BOT] = Color("1a2030")
			c[SHOE] = Color("0d0d10")
			c[SOLE] = Color("0d0d10")
			c[HAT] = Color("1b2540")
			c[HAT2] = Color("c22f3a")
			c[ACC] = Color("9c1f33")
		"junkie":
			L.build = SLIM
			L.scale = rng.randf_range(0.95, 1.01)
			L.hunch = rng.randf_range(0.8, 1.0)
			L.top = "hoodie"
			L.shoes = "trainer"
			L.hair = "short"
			L.hat = "hood"
			L.beard = not fem
			L.extra = "scruffy"
			skin = (_pick(rng, [Color("d9d2c2"), Color("cfc9bb"), Color("ddd0c0")]) as Color)
			c[TOP] = _pick(rng, [Color("6d705f"), Color("7d7468"), Color("5e6b72")])
			c[TOP2] = Color("b9b5a6")
			c[BOT] = _pick(rng, [Color("55585c"), Color("4a4f5e")])
			c[SHOE] = Color("9b968a")
			c[SOLE] = Color("b8b2a2")
		"mugger":
			L.build = _pick(rng, [AVG, AVG, BROAD, SLIM])
			L.scale = rng.randf_range(0.98, 1.04)
			L.hunch = 0.22
			L.top = "hoodie"
			L.hair = "none"
			L.beard = false
			L.mask = "balaclava"
			L.hat = "hood" if rng.randf() < 0.45 else ""
			c[TOP] = _pick(rng, [Color("15161b"), Color("1b2028"), Color("231618")])
			c[TOP2] = Color("2b2d33")
			c[BOT] = Color("101115")
			c[SHOE] = Color("0f0f12")
			c[SOLE] = Color("c8c8c8")
			c[MASK] = Color("08080a")
		"player":
			_player_look(rng, L, c, look_seed, fem)
			if rng.randf() < 0.25:
				hair = _pick(rng, PARTY_HAIR)
		"dancer":
			var glow: Color = _pick(rng, [Color("ff3fa4"), Color("35d6ff"), Color("b04cff"), Color("ffd23a"), Color("ff6a2b"), Color("38e08a")])
			var dark := glow.darkened(0.72)
			if fem:
				L.top = _pick(rng, ["dress", "vest_top", "dress"])
				L.bottom = "none" if L.top == "dress" else "skirt"
				L.shoes = "pump"
				c[BOT] = dark
				c[TIGHTS] = skin
			else:
				L.top = _pick(rng, ["shirt", "tee"])
				L.shoes = "boot"
			c[TOP] = Color(glow, 0.14)
			c[TOP2] = Color("f4f4f4")
			c[SHOE] = Color(0.05, 0.05, 0.06, 0.12)
			c[SOLE] = Color("111114")
			if rng.randf() < 0.35:
				hair = _pick(rng, PARTY_HAIR)
		_:
			_civilian_look(rng, L, c, fem)

	if c[TIGHTS] == Color.WHITE:
		c[TIGHTS] = skin
	c[SKIN] = skin
	c[LID] = skin.darkened(0.34 if kind == "junkie" else 0.12)
	c[LIP] = skin.lerp(Color("a8323c"), 0.62 if fem else 0.30).darkened(0.08)
	if kind == "junkie":
		c[LIP] = Color("a48a88")
	c[HAIR] = hair
	c[TOPS] = c[TOP].darkened(0.24) if c[TOP].get_luminance() > 0.10 else c[TOP].lightened(0.09)
	c[BOTS] = c[BOT].darkened(0.24) if c[BOT].get_luminance() > 0.10 else c[BOT].lightened(0.09)
	# Alpha carries the surface type: below 0.5 = roughness / 2, above = self-light.
	for i in SLOTS:
		if c[i].a >= 0.999:
			c[i].a = 0.27 if i == SKIN or i == LID or i == LIP else (0.30 if i == HAIR else 0.42)
	L.colors = c
	return L


static func _civilian_look(rng: RandomNumberGenerator, L: Dictionary, c: Array[Color], fem: bool) -> void:
	var cloth: Array[Color] = [Color("8d2b34"), Color("2f5d8a"), Color("3f6b4a"), Color("c79a3e"), Color("5b3f72"), Color("b9b2a4"), Color("30343c"), Color("bd6a4b"), Color("6f8fa3"), Color("d9d4c8")]
	c[TOP] = _pick(rng, cloth)
	c[TOP2] = _pick(rng, [Color("e4e0d6"), Color("23262d"), Color("c9a34a")])
	c[HAT] = _pick(rng, cloth)
	if fem:
		L.top = _pick(rng, ["dress", "jacket", "tee", "vest_top", "hoodie"])
		match L.top:
			"dress": L.bottom = "none"
			"vest_top": L.bottom = _pick(rng, ["skirt", "trousers"])
			"tee", "jacket": L.bottom = _pick(rng, ["trousers", "trousers", "skirt"])
		if L.bottom == "none" or L.bottom == "skirt":
			L.shoes = _pick(rng, ["pump", "boot"])
			if rng.randf() < 0.6:
				c[TIGHTS] = Color("1a171c")
	else:
		L.top = _pick(rng, ["tee", "shirt", "jacket", "hoodie", "suit", "shirt"])
		L.stripes = L.top == "tee" and rng.randf() < 0.4
		if L.top == "suit":
			c[TOP] = _pick(rng, [Color("2a3145"), Color("3b3b41"), Color("4a3a30")])
			c[BOT] = c[TOP]
			c[TOP2] = c[TOP].darkened(0.35)
			c[ACC] = _pick(rng, [Color("8c1f2b"), Color("27508a"), Color("c0a040")])
			L.shoes = "boot"
			c[SHOE] = Color("241a14")
			c[SOLE] = Color("120d0a")
		elif L.hair != "afro" and rng.randf() < 0.22:
			L.hat = "cap"


static func _player_look(rng: RandomNumberGenerator, L: Dictionary, c: Array[Color], look_seed: int, fem: bool) -> void:
	var hot: Array[Color] = [Color("ff2f92"), Color("ff7a1a"), Color("ffe02e"), Color("29d3ff"), Color("4be35a"), Color("a04bff"), Color("ff3b3b")]
	var i := absi(look_seed) % 8
	var a := hot[rng.randi() % hot.size()]
	c[SHOE] = Color("f4f4f4")
	c[TOP2] = Color("fafafa")
	match i:
		0:
			# Hen or stag night: pink outfit, sash, cowboy hat.
			L.top = "dress" if fem else "shirt"
			L.bottom = "none" if fem else "trousers"
			L.shoes = "pump" if fem else "trainer"
			L.extra = "sash"
			L.hat = "cowboy"
			c[TOP] = Color("ff3f9e")
			c[BOT] = Color("f2eef0")
			c[HAT] = Color("ff8cc8")
			c[HAT2] = Color("fff2fa")
			c[ACC] = Color("fbfbfb")
			c[SHOE] = Color(1.0, 0.45, 0.75, 0.12)
		1:
			# Neon tracksuit and a borrowed traffic cone.
			L.top = "hoodie"
			L.extra = "tracksuit"
			L.hat = "cone"
			c[TOP] = Color("18c7d8")
			c[BOT] = c[TOP]
			c[TOP2] = Color("fdfdfd")
			c[HAT] = Color(1.0, 0.33, 0.04, 0.53)
			c[HAT2] = Color(0.95, 0.97, 1.0, 0.60)
		2:
			# Striped football shirt and shorts.
			L.top = "tee"
			L.stripes = true
			L.bottom = "shorts"
			L.extra = "scarf"
			c[TOP] = _pick(rng, [Color("e02222"), Color("2060e0"), Color("16a34a")])
			c[BOT] = Color("f5f5f5")
			c[ACC] = Color("ffd52e")
		3:
			# Loud dinner jacket, bow tie, party hat.
			L.top = "suit"
			L.extra = "bow"
			L.hat = "party"
			L.shoes = "boot"
			c[TOP] = Color(a, 0.13)
			c[TOP2] = Color("121216")
			c[BOT] = Color("141419")
			c[ACC] = Color("121216")
			c[SHOE] = Color(0.04, 0.04, 0.05, 0.10)
			c[SOLE] = Color("08080a")
			c[HAT] = Color("ffe02e")
			c[HAT2] = Color("ff2f92")
		4:
			# Gold disco.
			L.top = "dress" if fem else "shirt"
			L.bottom = "none" if fem else "trousers"
			L.hair = "afro"
			L.extra = "medallion"
			L.shoes = "boot"
			c[TOP] = Color(1.0, 0.74, 0.16, 0.10)
			c[BOT] = Color("f6f0e0")
			c[ACC] = Color(1.0, 0.85, 0.35, 0.10)
			c[SOLE] = Color("d8a020")
		5:
			# Holiday shirt, shorts, cap.
			L.top = "tee"
			L.bottom = "shorts"
			L.hat = "cap"
			L.extra = "garland"
			c[TOP] = Color("ff6f3c")
			c[BOT] = Color("2ab7c9")
			c[ACC] = Color("ffe23f")
			c[HAT] = Color("4be35a")
		6:
			# Purple puffer jacket and lime trousers.
			L.top = "jacket"
			L.extra = "puffer"
			L.hat = "" if fem else "cap"
			c[TOP] = Color(0.60, 0.22, 1.0, 0.16)
			c[TOP2] = Color("ffe53b")
			c[BOT] = Color("2b2d3a")
			c[HAT] = Color("ffe53b")
		_:
			# Birthday: crown, tee with a big print, tutu.
			L.top = "tee"
			L.bottom = "tutu"
			L.hat = "crown"
			L.extra = "print"
			c[TOP] = Color("fdfdfd")
			c[TOP2] = a
			c[BOT] = a
			c[BOT2] = Color("22242e")
			c[TIGHTS] = Color("22242e")
			c[HAT] = Color(1.0, 0.80, 0.25, 0.10)


# ------------------------------------------------------------------ mesh assembly

## Geometry with colour slots in place of colours.
class Geo:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var b := PackedInt32Array()
	var w := PackedFloat32Array()
	var i := PackedInt32Array()
	var run_slot := PackedInt32Array()
	var run_len := PackedInt32Array()


static func _get_meshes(L: Dictionary) -> Array:
	var key := str(L.build, L.top, L.bottom, L.shoes, L.hair, L.hat, L.extra, L.stripes, L.beard, L.mask, L.colors)
	if _meshes.has(key):
		return _meshes[key]
	var b: int = L.build
	var limbs: Array[Geo] = []
	var torso: Array[Geo] = []
	var hd: Array[Geo] = []
	var face: Array[Geo] = []
	var legs := "bare" if L.bottom in ["skirt", "none", "shorts", "tutu"] else "trousers"
	var sleeve: String = {tee = "short", dress = "none", vest_top = "none", shirt = "long"}.get(L.top, "wide")
	if L.top == "shirt" and L.extra == "driver":
		sleeve = "short"
	if L.extra == "puffer":
		sleeve = "puffer"
	for s: int in [-1, 1]:
		limbs.append(_part("leg", [legs, b, s, L.extra == "tracksuit"]))
		if L.bottom == "shorts":
			limbs.append(_part("shorts", [b, s]))
		limbs.append(_part("shoe", [L.shoes, b, s]))
		limbs.append(_part("arm", [sleeve, b, s, L.extra]))
		limbs.append(_part("hand", [b, s]))
	torso.append(_part("torso", [L.top, b, L.stripes, L.extra]))
	torso.append(_part("bottom", [L.bottom, b, L.top == "dress"]))
	if L.extra != "":
		torso.append(_part("extra", [L.extra, b, L.top]))
	hd.append(_part("head", [L.mask]))
	hd.append(_part("hair", [L.hair, L.hat, L.beard]))
	if L.hat != "":
		hd.append(_part("hat", [L.hat]))
	face.append(_part("face", [L.mask, b == FEM]))
	if L.extra == "bouncer":
		face.append(_part("earpiece", []))
	var out := [_assemble(limbs, L.colors), _assemble(torso, L.colors), _assemble(hd, L.colors), _assemble(face, L.colors)]
	_meshes[key] = out
	return out


static func _part(what: String, a: Array) -> Geo:
	var key := what + str(a)
	if _parts.has(key):
		return _parts[key]
	var g := Geo.new()
	match what:
		"leg": _g_leg(g, a[0], a[1], a[2], a[3])
		"shorts": _g_shorts(g, a[0], a[1])
		"shoe": _g_shoe(g, a[0], a[1], a[2])
		"arm": _g_arm(g, a[0], a[1], a[2], a[3])
		"hand": _g_hand(g, a[0], a[1])
		"torso": _g_torso(g, a[0], a[1], a[2], a[3])
		"bottom": _g_bottom(g, a[0], a[1], a[2])
		"extra": _g_extra(g, a[0], a[1], a[2])
		"head": _g_head(g, a[0])
		"hair": _g_hair(g, a[0], a[1], a[2])
		"hat": _g_hat(g, a[0])
		"face": _g_face(g, a[0], a[1])
		"earpiece": _g_earpiece(g)
	_parts[key] = g
	return g


static func _assemble(parts: Array[Geo], colors: Array[Color]) -> ArrayMesh:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var b := PackedInt32Array()
	var w := PackedFloat32Array()
	var idx := PackedInt32Array()
	var col := PackedColorArray()
	for g in parts:
		var base := v.size()
		v.append_array(g.v)
		n.append_array(g.n)
		b.append_array(g.b)
		w.append_array(g.w)
		if base == 0:
			idx.append_array(g.i)
		else:
			var at := idx.size()
			idx.resize(at + g.i.size())
			for k in g.i:
				idx[at] = k + base
				at += 1
		for r in g.run_slot.size():
			var c := PackedColorArray()
			c.resize(g.run_len[r])
			c.fill(colors[g.run_slot[r]])
			col.append_array(c)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_COLOR] = col
	arr[Mesh.ARRAY_BONES] = b
	arr[Mesh.ARRAY_WEIGHTS] = w
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, _material())
	return m


static func _material() -> ShaderMaterial:
	if _mat == null:
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
void fragment() {
	vec3 c = pow(COLOR.rgb, vec3(2.2));
	float glow = max(COLOR.a - 0.5, 0.0) * 2.0;
	ALBEDO = c;
	ROUGHNESS = COLOR.a < 0.5 ? COLOR.a * 2.0 : 0.6;
	SPECULAR = 0.4;
	// A faint cool rim keeps dark clothes readable at night.
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = c * (glow * 1.6 + 0.02) + (c * 0.25 + vec3(0.010, 0.013, 0.022)) * rim;
}
"""
		_mat = ShaderMaterial.new()
		_mat.shader = sh
	return _mat


# ------------------------------------------------------------------ mesh tools
# A ring is [y, rx, rz_front, rz_back, cx, cz, slot]. Rings go from the bottom to the top.
# The slot colours the band above the ring.

static func _r(y: float, rx: float, rf: float, rb: float, cx: float, cz: float, slot: int) -> Array:
	return [y, rx, rf, rb, cx, cz, slot]


## Adds rings between the given ones on a Catmull-Rom curve.
static func _smooth(rings: Array, sub: int) -> Array:
	var out := []
	var last := rings.size() - 1
	for i in last:
		var p0: Array = rings[maxi(i - 1, 0)]
		var p1: Array = rings[i]
		var p2: Array = rings[i + 1]
		var p3: Array = rings[mini(i + 2, last)]
		for k in sub:
			var t := float(k) / sub
			var r := []
			for m in 6:
				var x := cubic_interpolate(p1[m], p2[m], p0[m], p3[m], t)
				r.append(maxf(x, 0.0) if m >= 1 and m <= 3 else x)
			r.append(p1[6])
			out.append(r)
	out.append(rings[last])
	return out


static func _spow(x: float, e: float) -> float:
	return signf(x) * pow(absf(x), e)


## Closed tube through the rings. n: 2 = ellipse, more = squarer.
static func _loft(g: Geo, rings: Array, seg: int, mode: int, n := 2.0, xf := Transform3D.IDENTITY) -> void:
	var rows: Array[PackedVector3Array] = []
	var slots := PackedInt32Array()
	var e := 2.0 / n
	for r: Array in rings:
		var row := PackedVector3Array()
		row.resize(seg)
		for j in seg:
			var a := TAU * j / seg
			var z := _spow(sin(a), e)
			row[j] = xf * Vector3(r[4] + r[1] * _spow(cos(a), e), r[0], r[5] + z * (r[2] if z < 0.0 else r[3]))
		rows.append(row)
		slots.append(r[6])
	_grid(g, rows, slots, true, mode)


## Emits a grid of points with smooth normals. rows go "up", points in a row go from +X to +Z.
static func _grid(g: Geo, rows: Array[PackedVector3Array], slots: PackedInt32Array, closed: bool, mode: int) -> void:
	var nr := rows.size()
	var nc := rows[0].size()
	var norms: Array[PackedVector3Array] = []
	for i in nr:
		var row := PackedVector3Array()
		row.resize(nc)
		var lo := rows[maxi(i - 1, 0)]
		var hi := rows[mini(i + 1, nr - 1)]
		var me := rows[i]
		# Pole direction, for a ring that has shrunk to a point.
		var axis := Vector3.ZERO
		for j in nc:
			axis += (hi[j] - lo[j])
		if i == 0:
			axis = -axis
		for j in nc:
			var ta: Vector3
			if closed:
				ta = me[(j + 1) % nc] - me[(j + nc - 1) % nc]
			else:
				ta = me[mini(j + 1, nc - 1)] - me[maxi(j - 1, 0)]
			var nn := (hi[j] - lo[j]).cross(ta)
			if ta.length_squared() < 1e-7 or nn.length_squared() < 1e-16:
				nn = axis
			row[j] = nn.normalized()
		norms.append(row)
	var i0 := 0
	while i0 < nr - 1:
		var slot := slots[i0]
		var i1 := i0 + 1
		while i1 < nr - 1 and slots[i1] == slot:
			i1 += 1
		var base := g.v.size()
		for i in range(i0, i1 + 1):
			g.v.append_array(rows[i])
			g.n.append_array(norms[i])
			for p in rows[i]:
				_weigh(g, mode, p)
		g.run_slot.append(slot)
		g.run_len.append((i1 - i0 + 1) * nc)
		for i in i1 - i0:
			for j in (nc if closed else nc - 1):
				var a := base + i * nc + j
				var b := base + i * nc + (j + 1) % nc
				g.i.append_array(PackedInt32Array([a, b, a + nc, b, b + nc, a + nc]))
		i0 = i1


static func _weigh(g: Geo, mode: int, p: Vector3) -> void:
	var b0 := 0
	var b1 := 0
	var b2 := 0
	var w1 := 0.0
	var w2 := 0.0
	match mode:
		W_TORSO:
			if p.y < 0.93:
				# Skirts and hems follow the thighs.
				var k := smoothstep(0.0, 0.11, 0.93 - p.y)
				var r := smoothstep(-0.08, 0.08, p.x)
				b1 = THIGH_L
				b2 = THIGH_R
				w1 = k * (1.0 - r)
				w2 = k * r
			elif p.y < 1.17:
				b1 = SPINE
				w1 = smoothstep(0.98, 1.13, p.y)
			else:
				b0 = SPINE
				b1 = CHEST
				w1 = smoothstep(1.17, 1.32, p.y)
		W_NECK:
			if p.y < 1.52:
				b0 = CHEST
				b1 = NECK
				w1 = smoothstep(1.45, 1.52, p.y)
			else:
				b0 = NECK
				b1 = HEAD
				w1 = smoothstep(1.52, 1.58, p.y)
		W_HEAD:
			b0 = HEAD
		W_ARM_L, W_ARM_R:
			b0 = UARM_L if mode == W_ARM_L else UARM_R
			if p.y < 1.0:
				b0 += 1
				b1 = b0 + 1
				w1 = 1.0 - smoothstep(Y_WRIST - 0.02, Y_WRIST + 0.02, p.y)
			else:
				b1 = b0 + 1
				w1 = 1.0 - smoothstep(Y_ELBOW - 0.045, Y_ELBOW + 0.045, p.y)
		W_LEG_L, W_LEG_R:
			b0 = THIGH_L if mode == W_LEG_L else THIGH_R
			if p.y > 0.75:
				b1 = HIPS
				w1 = smoothstep(0.84, 1.0, p.y) * 0.8
			elif p.y > 0.3:
				b1 = b0 + 1
				w1 = 1.0 - smoothstep(Y_KNEE - 0.065, Y_KNEE + 0.065, p.y)
			else:
				b0 += 1
				b1 = b0 + 1
				w1 = (1.0 - smoothstep(0.06, 0.13, p.y)) * 0.8
		W_FOOT_L: b0 = FOOT_L
		W_FOOT_R: b0 = FOOT_R
		W_HAND_L: b0 = HAND_L
		W_HAND_R: b0 = HAND_R
		W_HIPS: b0 = HIPS
	g.b.append_array(PackedInt32Array([b0, b1, b2, 0]))
	g.w.append_array(PackedFloat32Array([1.0 - w1 - w2, w1, w2, 0.0]))


## Ellipsoid.
static func _ball(g: Geo, xf: Transform3D, radii: Vector3, slot: int, mode: int, seg := 8, steps := 5) -> void:
	var rings := []
	for i in steps + 1:
		var a := PI * i / steps
		var s := sin(a) if i > 0 and i < steps else 0.0
		rings.append([-cos(a) * radii.y, s * radii.x, s * radii.z, s * radii.z, 0.0, 0.0, slot])
	_loft(g, rings, seg, mode, 2.0, xf)


static func _at(x: float, y: float, z: float, rot := Vector3.ZERO) -> Transform3D:
	return Transform3D(Basis.from_euler(rot), Vector3(x, y, z))


## Tapered tube between two points.
static func _tube(g: Geo, a: Vector3, b: Vector3, ra: float, rb: float, slot: int, mode: int, seg := 6) -> void:
	var y := b - a
	var l := y.length()
	y /= l
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.UP).normalized()
	var rings := [
		[-ra * 0.8, 0.0, 0.0, 0.0, 0.0, 0.0, slot], [-ra * 0.35, ra * 0.8, ra * 0.8, ra * 0.8, 0.0, 0.0, slot],
		[ra * 0.3, ra, ra, ra, 0.0, 0.0, slot], [l - rb * 0.3, rb, rb, rb, 0.0, 0.0, slot],
		[l + rb * 0.35, rb * 0.8, rb * 0.8, rb * 0.8, 0.0, 0.0, slot], [l + rb * 0.8, 0.0, 0.0, 0.0, 0.0, 0.0, slot]]
	_loft(g, rings, seg, mode, 2.0, Transform3D(Basis(x, y, x.cross(y)), a))


## Front (or back) surface of a ring stack at (x, y), moved out by off.
static func _surface(rings: Array, n: float, x: float, y: float, off: float, back: bool) -> Vector3:
	var i := 0
	while i < rings.size() - 2 and rings[i + 1][0] < y:
		i += 1
	var a: Array = rings[i]
	var b: Array = rings[i + 1]
	var t := clampf((y - a[0]) / maxf(b[0] - a[0], 1e-5), 0.0, 1.0)
	var rx := lerpf(a[1], b[1], t) + off
	var rz := (lerpf(a[3], b[3], t) if back else lerpf(a[2], b[2], t)) + off
	var cz := lerpf(a[5], b[5], t)
	x = clampf(x, -rx * 0.995, rx * 0.995)
	var z := rz * pow(1.0 - pow(absf(x) / rx, n), 1.0 / n)
	return Vector3(x, y, cz + (z if back else -z))


## A patch on the front or back of a ring stack. pts: [y, x_from, x_to], from the bottom to the top.
static func _patch(g: Geo, rings: Array, n: float, pts: Array, off: float, slot: int, mode: int, back := false, cols := 7, sub := 3) -> void:
	var rows: Array[PackedVector3Array] = []
	var slots := PackedInt32Array()
	for i in pts.size():
		for k in (sub if i < pts.size() - 1 else 1):
			var p: Array = pts[i]
			var q: Array = pts[mini(i + 1, pts.size() - 1)]
			var t := float(k) / sub
			var row := PackedVector3Array()
			row.resize(cols)
			for j in cols:
				var u := float(j) / (cols - 1)
				if back:
					u = 1.0 - u
				row[j] = _surface(rings, n, lerpf(lerpf(p[1], p[2], u), lerpf(q[1], q[2], u), t), lerpf(p[0], q[0], t), off, back)
			rows.append(row)
			slots.append(slot)
	_grid(g, rows, slots, false, mode)


## Part of an ellipsoid shell from the crown down. th_*: how far down it goes, in degrees from the top.
static func _shell(g: Geo, xf: Transform3D, radii: Vector3, th_front: float, th_side: float, th_back: float, slot: int, bump := 0.0, bumps := 7, sharp := 1.0) -> void:
	var seg := 22
	var steps := 7
	var rows: Array[PackedVector3Array] = []
	var slots := PackedInt32Array()
	for i in range(-1, steps + 1):
		var row := PackedVector3Array()
		row.resize(seg)
		for j in seg:
			var a := TAU * j / seg
			var f := -sin(a)
			var th := th_side
			if f > 0.0:
				th = lerpf(th_side, th_front, pow(f, sharp))
			else:
				th = lerpf(th_side, th_back, -f)
			th = deg_to_rad(th) * (1.0 - maxf(i, 0) / float(steps))
			var k := 1.0 + bump * sin(a * bumps) * sin(th) if i < steps else 1.0
			if i == -1:
				k *= 0.88
			row[j] = xf * (Vector3(sin(th) * cos(a), cos(th), sin(th) * sin(a)) * radii * k)
		rows.append(row)
		slots.append(slot)
	_grid(g, rows, slots, true, W_HEAD)


# ------------------------------------------------------------------ body parts

static func _torso_rings(b: int, extra: float, y0: float, slot: int) -> Array:
	# y, half width, front depth, back depth
	var t: Array
	match b:
		FEM:
			t = [[0.90, 0.162, 0.100, 0.122], [0.97, 0.150, 0.098, 0.112], [1.06, 0.122, 0.088, 0.086], [1.14, 0.121, 0.092, 0.084], [1.22, 0.133, 0.116, 0.092], [1.285, 0.142, 0.130, 0.097], [1.345, 0.148, 0.110, 0.099], [1.39, 0.151, 0.086, 0.095], [1.422, 0.137, 0.068, 0.083], [1.455, 0.086, 0.054, 0.068], [1.482, 0.052, 0.044, 0.054]]
		BROAD:
			t = [[0.90, 0.180, 0.128, 0.128], [0.97, 0.184, 0.134, 0.126], [1.06, 0.186, 0.136, 0.120], [1.15, 0.200, 0.138, 0.124], [1.25, 0.222, 0.148, 0.136], [1.33, 0.234, 0.148, 0.144], [1.39, 0.232, 0.128, 0.140], [1.432, 0.204, 0.102, 0.122], [1.472, 0.132, 0.080, 0.098], [1.505, 0.078, 0.064, 0.076]]
		SLIM:
			t = [[0.90, 0.136, 0.090, 0.100], [0.97, 0.136, 0.092, 0.096], [1.06, 0.128, 0.086, 0.084], [1.15, 0.130, 0.088, 0.086], [1.25, 0.146, 0.098, 0.096], [1.33, 0.158, 0.098, 0.102], [1.39, 0.162, 0.088, 0.098], [1.425, 0.145, 0.072, 0.088], [1.458, 0.094, 0.058, 0.074], [1.49, 0.056, 0.046, 0.058]]
		BELLY:
			t = [[0.90, 0.168, 0.128, 0.122], [0.97, 0.180, 0.162, 0.122], [1.06, 0.186, 0.182, 0.114], [1.15, 0.184, 0.172, 0.110], [1.25, 0.184, 0.146, 0.114], [1.33, 0.190, 0.130, 0.118], [1.39, 0.191, 0.110, 0.114], [1.425, 0.172, 0.088, 0.100], [1.458, 0.112, 0.070, 0.084], [1.49, 0.064, 0.056, 0.066]]
		_:
			t = [[0.90, 0.152, 0.104, 0.112], [0.97, 0.154, 0.106, 0.108], [1.06, 0.148, 0.103, 0.096], [1.15, 0.152, 0.107, 0.097], [1.25, 0.169, 0.118, 0.108], [1.33, 0.180, 0.120, 0.115], [1.39, 0.184, 0.104, 0.110], [1.425, 0.166, 0.084, 0.098], [1.458, 0.108, 0.066, 0.082], [1.49, 0.062, 0.053, 0.064]]
	var out := []
	var first: Array = t[0]
	if y0 < 0.895:
		out.append(_r(y0, first[1] + extra + 0.004, first[2] + extra + 0.004, first[3] + extra + 0.004, 0, 0, slot))
	for q: Array in t:
		if q[0] >= y0 - 0.005:
			var e := extra * (1.0 if q[0] < 1.40 else 0.7)
			out.append(_r(q[0], q[1] + e, q[2] + e, q[3] + e, 0, 0, slot))
	return _smooth(out, 3)


const TN := 2.4   # squareness of the torso


## Closes the bottom of a ring stack with a fold to the inside.
static func _hem(rings: Array, up := 0.02) -> Array:
	var f: Array = rings[0]
	return [_r(f[0] + up, 0, 0, 0, 0, 0, f[6]), _r(f[0] + up * 0.5, f[1] * 0.93, f[2] * 0.93, f[3] * 0.93, 0, 0, f[6])] + rings


static func _g_torso(g: Geo, top: String, b: int, stripes: bool, extra: String) -> void:
	# Neck, always.
	var nk: float = {BROAD: 1.28, FEM: 0.84, SLIM: 0.88}.get(b, 1.0)
	_loft(g, _smooth([_r(1.40, 0.075 * nk, 0.06 * nk, 0.07 * nk, 0, 0.005, SKIN), _r(1.46, 0.062 * nk, 0.056 * nk, 0.062 * nk, 0, 0.010, SKIN),
		_r(1.52, 0.053 * nk, 0.052 * nk, 0.056 * nk, 0, 0.004, SKIN), _r(1.60, 0.052 * nk, 0.050 * nk, 0.056 * nk, 0, 0.0, SKIN)], 2), 12, W_NECK)
	var off: float = {tee = 0.004, shirt = 0.004, hoodie = 0.018, jacket = 0.018, suit = 0.012, dress = 0.002, vest_top = 0.005}[top]
	if extra == "puffer":
		off = 0.034
	var y0: float = {tee = 0.90, shirt = 0.93, hoodie = 0.90, jacket = 0.89, suit = 0.83, dress = 0.90, vest_top = 0.90}[top]
	var rings := _torso_rings(b, off, y0, TOP)
	match top:
		"tee":
			if stripes:
				for i in rings.size():
					if rings[i][0] < 1.42 and (i / 2) % 2 == 1:
						rings[i][6] = TOP2
			_loft(g, _hem(rings), 20, W_TORSO, TN)
			_collar(g, b, 0.010, 0.012, TOPS)
		"shirt":
			_loft(g, _hem(rings), 20, W_TORSO, TN)
			if extra == "police" or extra == "driver":
				_collar(g, b, 0.010, 0.034, TOPS)
			else:
				# Open neck with collar wings.
				_collar(g, b, 0.012, 0.026, TOPS)
				_patch(g, rings, TN, [[1.340, -0.001, 0.001], [1.40, -0.024, 0.024], [1.455, -0.036, 0.036]], 0.006, SKIN, W_TORSO, false, 7, 4)
				for s: float in [-1.0, 1.0]:
					var pts := [[1.372, s * 0.052, s * 0.058], [1.405, s * 0.026, s * 0.074], [1.452, s * 0.032, s * 0.070]]
					if s < 0.0:
						for p: Array in pts:
							var x: float = p[1]
							p[1] = p[2]
							p[2] = x
					_patch(g, rings, TN, pts, 0.011, TOPS, W_TORSO, false, 5, 4)
			# Button line.
			_patch(g, rings, TN, [[0.965, -0.009, 0.009], [1.36, -0.009, 0.009]], 0.005, TOPS, W_TORSO, false, 3, 10)
			# Belt.
			_loft(g, _belt(b, 0.012, 0.925, 0.965, BLACK), 20, W_TORSO, TN)
			_ball(g, _at(0, 0.945, _surface(rings, TN, 0, 0.945, 0.012, false).z), Vector3(0.022, 0.017, 0.006), ACC, W_TORSO, 8, 4)
		"hoodie":
			_loft(g, _hem(rings), 20, W_TORSO, TN)
			_loft(g, _belt(b, off + 0.004, 0.89, 0.930, TOPS), 20, W_TORSO, TN)
			# Pouch pocket, zip, laces.
			_patch(g, rings, TN, [[0.965, -0.105, 0.105], [1.03, -0.105, 0.105], [1.09, -0.065, 0.065]], 0.007, TOPS, W_TORSO, false, 9, 4)
			for s: float in [-1.0, 1.0]:
				var p := _surface(rings, TN, s * 0.028, 1.41, 0.004, false)
				var q := _surface(rings, TN, s * 0.032, 1.29, 0.005, false)
				_tube(g, p, q, 0.004, 0.005, TOP2, W_TORSO, 5)
			# The hood, folded on the shoulders.
			_loft(g, _smooth([_r(1.425, 0.10, 0.075, 0.09, 0, 0.01, TOP), _r(1.455, 0.118, 0.088, 0.125, 0, 0.012, TOP), _r(1.49, 0.108, 0.080, 0.128, 0, 0.012, TOP),
				_r(1.505, 0.085, 0.062, 0.098, 0, 0.010, TOP), _r(1.48, 0.066, 0.05, 0.07, 0, 0.008, TOP)], 2), 16, W_TORSO)
		"jacket":
			if extra == "puffer":
				# Quilted tubes.
				for i in rings.size():
					if rings[i][0] < 1.38 and i % 3 == 0:
						for m in [1, 2, 3]:
							rings[i][m] -= 0.017
			_loft(g, _hem(rings), 20, W_TORSO, TN)
			var o := 0.006 if extra != "puffer" else 0.012
			_patch(g, rings, TN, [[0.90, -0.045, 0.045], [1.25, -0.045, 0.045], [1.42, -0.070, 0.070]], o, TOP2, W_TORSO, false, 7, 9)
			_collar(g, b, 0.026, 0.050, TOPS)
			_patch(g, rings, TN, [[0.90, -0.057, -0.043], [1.25, -0.057, -0.043], [1.42, -0.082, -0.066]], o + 0.003, BLACK, W_TORSO, false, 3, 9)
			_patch(g, rings, TN, [[0.90, 0.043, 0.057], [1.25, 0.043, 0.057], [1.42, 0.066, 0.082]], o + 0.003, BLACK, W_TORSO, false, 3, 9)
		"suit":
			_loft(g, _hem(rings), 20, W_TORSO, TN)
			var wv := 0.062 if b == BROAD else 0.052
			_patch(g, rings, TN, [[1.13, -0.003, 0.003], [1.30, -wv * 0.75, wv * 0.75], [1.44, -wv, wv]], 0.005, WHITE, W_TORSO, false, 7, 6)
			for s: float in [-1.0, 1.0]:
				var lo := [1.12, 0.0, s * 0.012]
				var mid := [1.29, s * wv * 0.72, s * (wv * 0.72 + 0.040)]
				var hi := [1.36, s * wv * 0.85, s * (wv * 0.85 + 0.034)]
				var tip := [1.445, s * wv * 0.98, s * (wv + 0.014)]
				var pts := [lo, mid, hi, tip]
				if s < 0.0:
					for p: Array in pts:
						var x: float = p[1]
						p[1] = p[2]
						p[2] = x
				_patch(g, rings, TN, pts, 0.010, TOP2, W_TORSO, false, 4, 5)
				# Pocket flaps.
				_patch(g, rings, TN, [[0.985, s * 0.10 - 0.032, s * 0.10 + 0.032], [1.005, s * 0.10 - 0.032, s * 0.10 + 0.032]], 0.006, TOP2, W_TORSO, false, 4, 1)
			if extra != "bow":
				_tie(g, rings)
			_collar(g, b, 0.008, 0.042, WHITE)
			for y: float in [1.02, 1.09]:
				_ball(g, _at(0.0, y, _surface(rings, TN, 0, y, 0.003, false).z), Vector3(0.009, 0.009, 0.004), TOP2, W_TORSO, 6, 4)
		"dress", "vest_top":
			# Scoop neck with straps; skin above.
			var skin := _torso_rings(b, 0.0, 1.25, SKIN)
			_loft(g, skin, 20, W_TORSO, TN)
			var cut := []
			for r: Array in rings:
				if r[0] < 1.345:
					cut.append(r)
			var l: Array = cut[-1]
			cut.append(_r(l[0] + 0.006, l[1] * 0.90, l[2] * 0.90, l[3] * 0.90, 0, 0, TOP))
			for r: Array in cut:
				r[1] += 0.004
				r[2] += 0.004
				r[3] += 0.004
			if top == "vest_top":
				cut = _hem(cut)
			_loft(g, cut, 20, W_TORSO, TN)
			for s: float in [-1.0, 1.0]:
				for back: bool in [false, true]:
					_patch(g, skin, TN, [[1.315, s * 0.072 - 0.013, s * 0.072 + 0.013], [1.40, s * 0.076 - 0.012, s * 0.076 + 0.012], [1.44, s * 0.076 - 0.012, s * 0.076 + 0.012]], 0.006, TOP, W_TORSO, back, 4, 4)
			if top == "dress":
				_loft(g, _belt(b, 0.008, 1.05, 1.08, TOP2), 20, W_TORSO, TN)


## A band around the torso.
static func _belt(b: int, off: float, y0: float, y1: float, slot: int) -> Array:
	var src := _torso_rings(b, 0.0, 0.90, slot)
	var out := []
	for k in 5:
		var y := lerpf(y0, y1, [0.0, 0.0, 0.5, 1.0, 1.0][k])
		var o: float = [-0.02, 0.0, 0.0, 0.0, -0.02][k] + off
		var i := 0
		while i < src.size() - 2 and src[i + 1][0] < y:
			i += 1
		var p: Array = src[i]
		var q: Array = src[i + 1]
		var t := clampf((y - p[0]) / (q[0] - p[0]), 0.0, 1.0)
		out.append(_r(y, lerpf(p[1], q[1], t) + o, lerpf(p[2], q[2], t) + o, lerpf(p[3], q[3], t) + o, 0, 0, slot))
	return out


static func _collar(g: Geo, b: int, off: float, h: float, slot: int) -> void:
	var k: float = {BROAD: 1.26, FEM: 0.86, SLIM: 0.90}.get(b, 1.0)
	var y := 1.462
	var r := 0.060 * k + off
	_loft(g, [_r(y - 0.022, r + 0.016, r + 0.004, r + 0.012, 0, 0.008, slot), _r(y, r + 0.008, r + 0.003, r + 0.008, 0, 0.008, slot), _r(y + h * 0.8, r + 0.001, r - 0.004, r + 0.001, 0, 0.007, slot),
		_r(y + h, r - 0.003, r - 0.007, r - 0.003, 0, 0.007, slot), _r(y + h * 0.5, r - 0.012, r - 0.012, r - 0.012, 0, 0.007, slot)], 16, W_TORSO)


static func _tie(g: Geo, rings: Array) -> void:
	_patch(g, rings, TN, [[1.055, -0.002, 0.002], [1.09, -0.028, 0.028], [1.40, -0.015, 0.015], [1.415, -0.012, 0.012]], 0.013, ACC, W_TORSO, false, 5, 6)
	var p := _surface(rings, TN, 0, 1.432, 0.008, false)
	_ball(g, _at(0, 1.437, p.z), Vector3(0.019, 0.019, 0.011), ACC, W_TORSO, 8, 4)


static func _g_bottom(g: Geo, kind: String, b: int, dress: bool) -> void:
	var t := _torso_rings(b, 0.0, 0.90, BOT)
	var f: Array = t[0]
	var g1: Array = t[3]   # at y = 0.97
	var hx := HIP_X[b]
	if kind == "trousers" or kind == "shorts" or kind == "tutu":
		var sl := BOT2 if kind == "tutu" else BOT
		var rings := [_r(0.815, 0, 0, 0, 0, 0, sl), _r(0.825, hx * 0.5, 0.045, 0.05, 0, 0, sl), _r(0.855, hx + 0.045, 0.085, 0.10, 0, 0, sl), _r(0.90, f[1] + 0.001, f[2] + 0.001, f[3] + 0.002, 0, 0, sl),
			_r(0.965, g1[1] - 0.004, g1[2] - 0.004, g1[3] - 0.005, 0, 0, sl), _r(1.0, g1[1] - 0.022, g1[2] - 0.02, g1[3] - 0.02, 0, 0, sl), _r(1.01, 0, 0, 0, 0, 0, sl)]
		_loft(g, _smooth(rings, 2), 20, W_TORSO, 2.2)
	if kind == "tutu":
		for k in 4:
			var y := 0.945 - k * 0.016
			var r0 := 0.17
			var r1 := 0.35 - k * 0.012
			var rows: Array[PackedVector3Array] = []
			var slots := PackedInt32Array()
			for i in 6:
				var row := PackedVector3Array()
				row.resize(72)
				# Underside out, then the top side back in.
				var u: float = [0.0, 0.6, 1.0, 1.0, 0.6, 0.0][i]
				for j in 72:
					var a := TAU * j / 72.0
					var r := lerpf(r0, r1, u)
					var wob := sin(a * 15.0 + k * 1.3) * 0.010 * u
					row[j] = Vector3(cos(a) * r, y - 0.028 * u * u * (1.0 + k * 0.9) + wob + (0.006 if i > 2 else 0.0), sin(a) * r * 0.86)
				rows.append(row)
				slots.append(BOT if k % 2 == 0 else BOTS)
			_grid(g, rows, slots, true, W_HIPS)
	elif kind == "skirt" or dress:
		var sl := TOP if dress else BOT
		var w: float = f[1]
		var d: float = f[3]
		var rings := [_r(0.70, 0, 0, 0, 0, 0, sl), _r(0.66, w * 0.95, d * 0.98, d * 0.98, 0, 0, sl), _r(0.635, w * 1.10, d * 1.12, d * 1.12, 0, 0, sl), _r(0.70, w * 1.12, d * 1.12, d * 1.14, 0, 0, sl),
			_r(0.80, w * 1.09, d * 1.04, d * 1.11, 0, 0, sl), _r(0.90, w * 1.03 + 0.004, f[2] + 0.010, d + 0.008, 0, 0, sl)]
		if dress:
			rings.append(_r(0.94, w * 0.98 + 0.004, f[2] + 0.004, d + 0.001, 0, 0, sl))
			_loft(g, _smooth(rings, 2), 20, W_TORSO, 2.2)
		else:
			rings.append_array([_r(0.975, g1[1] - 0.003, g1[2] - 0.003, g1[3] - 0.004, 0, 0, sl), _r(1.01, g1[1] - 0.024, g1[2] - 0.012, g1[3] - 0.02, 0, 0, sl), _r(1.02, 0, 0, 0, 0, 0, sl)])
			_loft(g, _smooth(rings, 2), 20, W_TORSO, 2.2)


static func _limb(y: float, r: float, rf: float, rb: float, cx: float, cz: float, slot: int, k: float, add := 0.0) -> Array:
	return _r(y, r * k + add, rf * k + add, rb * k + add, cx, cz, slot)


static func _g_leg(g: Geo, style: String, b: int, s: int, stripe: bool) -> void:
	var x := HIP_X[b] * s
	var k := LIMB[b]
	if b == FEM:
		k = 0.94
	var mode := W_LEG_R if s > 0 else W_LEG_L
	var rings: Array
	if style == "bare":
		var q := TIGHTS
		rings = [_limb(0.07, 0.032, 0.034, 0.036, x, 0.004, q, k), _limb(0.11, 0.033, 0.034, 0.038, x, 0.004, q, k), _limb(0.20, 0.040, 0.038, 0.050, x, 0.006, q, k), _limb(0.33, 0.051, 0.044, 0.066, x, 0.006, q, k),
			_limb(0.43, 0.048, 0.046, 0.052, x, 0.0, q, k), _limb(0.50, 0.050, 0.055, 0.046, x, 0.0, q, k), _limb(0.57, 0.056, 0.060, 0.054, x, 0.0, q, k), _limb(0.72, 0.071, 0.074, 0.074, x, 0.0, q, k),
			_limb(0.85, 0.078, 0.080, 0.088, x * 0.96, 0.0, q, k), _limb(0.94, 0.060, 0.070, 0.080, x * 0.9, 0.0, q, k), _limb(0.97, 0, 0, 0, x * 0.9, 0.0, q, k)]
	else:
		var q := BOT
		rings = [_r(0.075, 0, 0, 0, x, 0, q), _limb(0.055, 0.046, 0.046, 0.050, x, 0.002, q, k), _limb(0.050, 0.055, 0.056, 0.060, x, 0.002, q, k), _limb(0.075, 0.056, 0.056, 0.060, x, 0.002, q, k),
			_limb(0.20, 0.053, 0.052, 0.060, x, 0.004, q, k), _limb(0.33, 0.059, 0.055, 0.070, x, 0.004, q, k), _limb(0.43, 0.060, 0.059, 0.063, x, 0.0, q, k), _limb(0.50, 0.062, 0.066, 0.058, x, 0.0, q, k),
			_limb(0.58, 0.067, 0.071, 0.065, x, 0.0, q, k), _limb(0.72, 0.078, 0.082, 0.082, x, 0.0, q, k), _limb(0.85, 0.084, 0.088, 0.096, x * 0.97, 0.0, q, k), _limb(0.94, 0.064, 0.078, 0.088, x * 0.9, 0.0, q, k), _limb(0.98, 0, 0, 0, x * 0.9, 0, q, k)]
	rings = _smooth(rings, 2)
	_loft(g, rings, 12, mode)
	if stripe:
		_side_stripe(g, rings, s, 0.08, 0.86, mode)


## Two sports stripes on the outside of a limb.
static func _side_stripe(g: Geo, rings: Array, s: int, y0: float, y1: float, mode: int) -> void:
	for zc: float in [-0.013, 0.013]:
		var rows: Array[PackedVector3Array] = []
		var slots := PackedInt32Array()
		for r: Array in rings:
			if r[0] < y0 or r[0] > y1 or (not rows.is_empty() and r[0] <= rows[-1][0].y):
				continue
			var row := PackedVector3Array()
			for j in 3:
				var z := zc + (j - 1) * 0.007 * -s * -1.0
				var rz := maxf(r[3], 0.03)
				row.append(Vector3(r[4] + s * (r[1] * sqrt(maxf(1.0 - z * z / (rz * rz), 0.0)) + 0.004), r[0], r[5] + z))
			rows.append(row)
			slots.append(TOP2)
		_grid(g, rows, slots, false, mode)


static func _g_shorts(g: Geo, b: int, s: int) -> void:
	var x := HIP_X[b] * s
	var k := 0.94 if b == FEM else LIMB[b]
	var q := BOT
	_loft(g, _smooth([_r(0.60, 0, 0, 0, x, 0, q), _limb(0.575, 0.074, 0.078, 0.076, x, 0, q, k), _limb(0.565, 0.084, 0.088, 0.086, x, 0, q, k), _limb(0.70, 0.086, 0.090, 0.090, x, 0, q, k),
		_limb(0.85, 0.087, 0.091, 0.099, x * 0.97, 0, q, k), _limb(0.94, 0.066, 0.080, 0.090, x * 0.9, 0, q, k), _limb(0.98, 0, 0, 0, x * 0.9, 0, q, k)], 2), 12, W_LEG_R if s > 0 else W_LEG_L)


static func _g_shoe(g: Geo, style: String, b: int, s: int) -> void:
	var x := HIP_X[b] * s
	var k: float = {BROAD: 1.12, FEM: 0.86, SLIM: 0.95}.get(b, 1.0)
	var mode := W_FOOT_R if s > 0 else W_FOOT_L
	# Loft axis = forward. Local z- is down, z+ is up.
	var xf := Transform3D(Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP), Vector3(x, 0, 0))
	var y := 0.030
	var up := 1.0
	if style == "pump":
		up = 0.72
	var toe := 0.004 * s
	var upper := [_r(-0.078 * k, 0, 0, 0, 0, y + 0.01, SHOE), _r(-0.074 * k, 0.022, 0.014, 0.030 * up, 0, y, SHOE), _r(-0.055 * k, 0.034, 0.016, 0.062 * up, 0, y, SHOE), _r(-0.01, 0.036, 0.016, 0.078 * up, 0, y, SHOE),
		_r(0.04 * k, 0.038, 0.016, 0.066 * up, 0, y, SHOE), _r(0.09 * k, 0.043, 0.016, 0.044 * up, toe, y, SHOE), _r(0.135 * k, 0.043, 0.016, 0.032 * up, toe, y, SHOE), _r(0.168 * k, 0.032, 0.014, 0.022, toe, y, SHOE), _r(0.182 * k, 0, 0, 0, toe, y, SHOE)]
	_loft(g, _smooth(upper, 2), 12, mode, 2.2, xf)
	var h := 0.013 if style != "trainer" else 0.017
	var sole := [_r(-0.086 * k, 0, 0, 0, 0, h, SOLE), _r(-0.084 * k, 0.026, h, h, 0, h, SOLE), _r(-0.06 * k, 0.039, h, h, 0, h, SOLE), _r(0.02, 0.038, h, h, 0, h, SOLE),
		_r(0.10 * k, 0.047, h, h, toe, h, SOLE), _r(0.15 * k, 0.044, h, h, toe, h, SOLE), _r(0.180 * k, 0.028, h, h, toe, h, SOLE), _r(0.190 * k, 0, 0, 0, toe, h, SOLE)]
	_loft(g, sole, 12, mode, 3.5, xf)
	if style == "boot":
		_loft(g, _smooth([_r(0.05, 0.040, 0.044, 0.046, x, 0, SHOE), _r(0.10, 0.041 * k + 0.004, 0.044, 0.048, x, 0.002, SHOE), _r(0.155, 0.043 * k + 0.004, 0.044, 0.052, x, 0.004, SHOE), _r(0.15, 0.03, 0.03, 0.035, x, 0.004, SHOE)], 2), 12, W_LEG_R if s > 0 else W_LEG_L)
	elif style == "trainer":
		# Sock.
		_loft(g, [_r(0.06, 0.036, 0.038, 0.040, x, 0.002, WHITE), _r(0.125, 0.0365, 0.038, 0.042, x, 0.004, WHITE), _r(0.13, 0.028, 0.028, 0.03, x, 0.004, WHITE)], 12, W_LEG_R if s > 0 else W_LEG_L)


static func _g_arm(g: Geo, style: String, b: int, s: int, extra: String) -> void:
	var x := SHOULDER_X[b] * s
	var k := LIMB[b]
	var mode := W_ARM_R if s > 0 else W_ARM_L
	var z := 0.005
	var add := 0.0
	var q := SKIN
	if style == "long":
		q = TOP
		add = 0.005
	elif style == "wide":
		q = TOP
		add = 0.012
	elif style == "puffer":
		q = TOP
		add = 0.024
	var rings := []
	if q == TOP:
		rings.append_array([_r(Y_WRIST + 0.03, 0, 0, 0, x, z, q), _limb(Y_WRIST + 0.012, 0.024, 0.026, 0.026, x, z, q, k, add * 0.6)])
	else:
		rings.append(_limb(Y_WRIST - 0.015, 0.022, 0.027, 0.027, x, z, q, k))
	rings.append_array([_limb(Y_WRIST + 0.005, 0.025, 0.029, 0.029, x, z, q, k, add * 0.8), _limb(0.96, 0.030, 0.032, 0.033, x, z, q, k, add), _limb(1.05, 0.038, 0.039, 0.039, x, z, q, k, add), _limb(1.10, 0.040, 0.040, 0.040, x, z, q, k, add),
		_limb(Y_ELBOW, 0.038, 0.038, 0.041, x, z, q, k, add), _limb(1.20, 0.040, 0.043, 0.042, x, z, q, k, add), _limb(1.28, 0.045, 0.050, 0.047, x, z, q, k, add), _limb(1.345, 0.050, 0.054, 0.054, x, z, q, k, add * 0.8),
		_limb(1.390, 0.048, 0.054, 0.056, x - s * 0.002, z, q, k, add * 0.6), _limb(1.420, 0.039, 0.045, 0.048, x - s * 0.010, z, q, k, add * 0.4), _limb(1.440, 0.022, 0.026, 0.028, x - s * 0.020, z, q, k, add * 0.2), _limb(1.446, 0, 0, 0, x - s * 0.026, z, q, k)])
	rings = _smooth(rings, 2)
	if style == "puffer":
		for i in rings.size():
			if i > 4 and i % 3 == 0 and rings[i][0] < 1.36:
				for m in [1, 2, 3]:
					rings[i][m] -= 0.012
	_loft(g, rings, 12, mode)
	if q == TOP:
		var cz := 0.0265 * k + add
		_loft(g, [_r(Y_WRIST + 0.006, cz * 0.7, cz * 0.7, cz * 0.7, x, z, TOPS), _r(Y_WRIST + 0.004, cz + 0.001, cz + 0.004, cz + 0.004, x, z, TOPS), _r(Y_WRIST + 0.040, cz + 0.003, cz + 0.007, cz + 0.007, x, z, TOPS), _r(Y_WRIST + 0.042, cz * 0.8, cz * 0.8, cz * 0.8, x, z, TOPS)], 12, mode)
	if style == "short":
		_loft(g, _smooth([_r(1.27, 0, 0, 0, x, z, TOP), _limb(1.255, 0.050, 0.055, 0.052, x, z, TOP, k), _limb(1.245, 0.056, 0.062, 0.058, x, z, TOP, k), _limb(1.30, 0.056, 0.061, 0.058, x, z, TOP, k), _limb(1.345, 0.056, 0.060, 0.060, x, z, TOP, k),
			_limb(1.390, 0.053, 0.059, 0.061, x - s * 0.002, z, TOP, k), _limb(1.424, 0.042, 0.049, 0.052, x - s * 0.010, z, TOP, k), _limb(1.445, 0.023, 0.028, 0.030, x - s * 0.020, z, TOP, k), _limb(1.450, 0, 0, 0, x - s * 0.026, z, TOP, k)], 2), 12, mode)
	if extra == "tracksuit":
		_side_stripe(g, rings, s, 0.93, 1.41, mode)
	elif extra == "bouncer" and s < 0:
		# Hi-vis licence armband.
		var r := 0.049 * k + add + 0.005
		_loft(g, [_r(1.245, r - 0.02, r - 0.02, r - 0.02, x, z, HIVIS), _r(1.245, r, r + 0.003, r, x, z, HIVIS), _r(1.32, r + 0.002, r + 0.006, r + 0.005, x, z, HIVIS), _r(1.32, r - 0.02, r - 0.02, r - 0.02, x, z, HIVIS)], 12, mode)
		_ball(g, _at(x + s * (r + 0.003), 1.283, z), Vector3(0.004, 0.024, 0.018), WHITE, mode, 8, 4)
	elif extra == "driver":
		_ball(g, _at(x - s * 0.028, 1.448, z, Vector3(0, 0, -s * 0.42)), Vector3(0.045, 0.007, 0.026), HAT, mode, 8, 4)
	elif extra == "police":
		_ball(g, _at(x - s * 0.028, 1.448, z, Vector3(0, 0, -s * 0.42)), Vector3(0.045, 0.007, 0.024), WHITE, mode, 8, 4)


static func _g_hand(g: Geo, b: int, s: int) -> void:
	var x := SHOULDER_X[b] * s
	var k: float = {BROAD: 1.22, FEM: 0.90, SLIM: 0.96}.get(b, 1.06)
	var mode := W_HAND_R if s > 0 else W_HAND_L
	# Palm faces the thigh. Fingers curl a little to the inside.
	var o := Vector3(x, Y_WRIST, 0.005)
	_loft(g, _smooth([_r(-0.098 * k, 0, 0, 0, 0, 0, SKIN), _r(-0.094 * k, 0.010 * k, 0.032 * k, 0.030 * k, 0, 0, SKIN), _r(-0.070 * k, 0.015 * k, 0.041 * k, 0.038 * k, 0, 0, SKIN), _r(-0.035 * k, 0.018 * k, 0.038 * k, 0.034 * k, 0, 0, SKIN),
		_r(0.0, 0.020 * k, 0.026 * k, 0.026 * k, 0, 0, SKIN), _r(0.03, 0.021 * k, 0.026 * k, 0.026 * k, 0, 0, SKIN), _r(0.035, 0, 0, 0, 0, 0, SKIN)], 2), 10, mode, 2.3, Transform3D(Basis.IDENTITY, o))
	var inw := -float(s)
	var lens := [0.036, 0.042, 0.039, 0.030]
	for f in 4:
		var fz := (-0.030 + f * 0.0195) * k
		var l: float = lens[f] * k
		var p0 := o + Vector3(0, -0.086 * k, fz)
		var p1 := p0 + Vector3(inw * 0.010, -l, 0.0)
		var p2 := p1 + Vector3(inw * 0.021, -l * 0.66, 0.0)
		_tube(g, p0, p1, 0.0105 * k, 0.0098 * k, SKIN, mode, 6)
		_tube(g, p1, p2, 0.0098 * k, 0.0080 * k, SKIN, mode, 6)
	var t0 := o + Vector3(0, -0.028 * k, -0.024 * k)
	var t1 := t0 + Vector3(inw * 0.012, -0.036, -0.027) * k
	_tube(g, t0, t1, 0.0145 * k, 0.0115 * k, SKIN, mode, 6)
	_tube(g, t1, t1 + Vector3(inw * 0.006, -0.028, -0.004) * k, 0.0115 * k, 0.0088 * k, SKIN, mode, 6)


# ------------------------------------------------------------------ head. Local space: y from the chin up.

const HEAD_K := 1.21


static func _hx(offset := Vector3.ZERO, rot := Vector3.ZERO) -> Transform3D:
	return Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * HEAD_K), Vector3(0, 1.515, -0.012)) * Transform3D(Basis.from_euler(rot), offset)


static func _head_rings(mask: String) -> Array:
	var m := MASK if mask != "" else SKIN
	return _smooth([_r(-0.002, 0, 0, 0, 0, -0.040, m), _r(0.003, 0.022, 0.022, 0.030, 0, -0.038, m), _r(0.020, 0.042, 0.043, 0.055, 0, -0.030, m), _r(0.050, 0.062, 0.068, 0.070, 0, -0.013, m), _r(0.080, 0.0725, 0.082, 0.085, 0, 0, m),
		_r(0.108, 0.0765, 0.084, 0.095, 0, 0, m), _r(0.146, 0.0775, 0.085, 0.102, 0, 0, m), _r(0.185, 0.0745, 0.081, 0.099, 0, 0, m), _r(0.215, 0.061, 0.067, 0.083, 0, 0, m), _r(0.238, 0.037, 0.043, 0.054, 0, 0, m),
		_r(0.250, 0.014, 0.016, 0.022, 0, 0, m), _r(0.252, 0, 0, 0, 0, 0, m)], 2)


static func _g_head(g: Geo, mask: String) -> void:
	_loft(g, _head_rings(mask), 18, W_HEAD, 2.15, _hx())
	if mask == "":
		for s: float in [-1.0, 1.0]:
			_ball(g, _hx(Vector3(s * 0.0785, 0.105, 0.012), Vector3(0.12, s * -0.35, 0)), Vector3(0.008, 0.026, 0.016), SKIN, W_HEAD, 8, 5)
			_ball(g, _hx(Vector3(s * 0.0835, 0.106, 0.010), Vector3(0.12, s * -0.35, 0)), Vector3(0.004, 0.016, 0.009), LID, W_HEAD, 6, 4)
	else:
		# The eye slot.
		_patch_head(g, _head_rings(mask), [[0.106, -0.052, 0.052], [0.112, -0.057, 0.057], [0.142, -0.057, 0.057], [0.148, -0.050, 0.050]], 0.0012, SKIN)
		# Knitted roll at the neck.
		_loft(g, [_r(1.47, 0.066, 0.064, 0.072, 0, 0.004, MASK), _r(1.50, 0.064, 0.064, 0.070, 0, 0.002, MASK), _r(1.56, 0.060, 0.062, 0.070, 0, -0.004, MASK), _r(1.60, 0.055, 0.06, 0.066, 0, -0.006, MASK)], 14, W_NECK)


static func _g_face(g: Geo, mask: String, fem: bool) -> void:
	var rings := _head_rings("")
	var n := 2.15
	for s: float in [-1.0, 1.0]:
		var e := _surface(rings, n, s * 0.0300, 0.124, 0.0, false)
		_ball(g, _hx(e + Vector3(0, 0, 0.0035), Vector3(0, -s * 0.28, 0)), Vector3(0.0182, 0.0138, 0.0092), WHITE, W_HEAD, 10, 6)
		_ball(g, _hx(e + Vector3(-s * 0.0012, -0.0004, -0.0036), Vector3(0, -s * 0.16, 0)), Vector3(0.0092, 0.0104, 0.0040), IRIS, W_HEAD, 8, 5)
		_ball(g, _hx(e + Vector3(-s * 0.0036, 0.0038, -0.0072)), Vector3(0.0018, 0.0018, 0.0010), WHITE, W_HEAD, 5, 3)
		# Upper lid, lower lid.
		_ball(g, _hx(e + Vector3(0, 0.0108, 0.0015), Vector3(-0.35, -s * 0.28, -s * 0.05)), Vector3(0.0202, 0.0044, 0.0096), IRIS if fem else LID, W_HEAD, 8, 4)
		_ball(g, _hx(e + Vector3(0, -0.0136, 0.0030), Vector3(0.2, -s * 0.28, 0)), Vector3(0.0170, 0.0036, 0.0072), LID, W_HEAD, 8, 4)
		# Brow.
		var bw := _surface(rings, n, s * 0.032, 0.151, 0.0, false)
		var tilt := -0.09 if mask == "" else -0.30
		if mask == "":
			_ball(g, _hx(bw, Vector3(0, -s * 0.30, -s * tilt)), Vector3(0.0200, 0.0036 if fem else 0.0056, 0.0058), HAIR, W_HEAD, 8, 4)
		else:
			_ball(g, _hx(bw + Vector3(0, -0.006, 0), Vector3(0, -s * 0.30, -s * tilt)), Vector3(0.0230, 0.0068, 0.0065), MASK, W_HEAD, 8, 4)
	if mask != "":
		_ball(g, _hx(Vector3(0, 0.098, _surface(rings, n, 0, 0.098, 0.0, false).z)), Vector3(0.016, 0.020, 0.015), MASK, W_HEAD, 8, 5)
		return
	# Nose: bridge, tip, wings.
	var z := _surface(rings, n, 0, 0.10, 0.0, false).z
	_loft(g, _smooth([_r(0.078, 0, 0, 0, 0, z, SKIN), _r(0.081, 0.011, 0.012, 0.01, 0, z, SKIN), _r(0.090, 0.0135, 0.019, 0.01, 0, z, SKIN), _r(0.104, 0.0095, 0.013, 0.01, 0, z, SKIN), _r(0.122, 0.0070, 0.006, 0.01, 0, z, SKIN), _r(0.140, 0.0065, 0.001, 0.01, 0, z + 0.001, SKIN), _r(0.146, 0, 0, 0, 0, z + 0.003, SKIN)], 2), 8, W_HEAD, 2.0, _hx())
	for s: float in [-1.0, 1.0]:
		_ball(g, _hx(Vector3(s * 0.0100, 0.0855, z - 0.004)), Vector3(0.0065, 0.0062, 0.0085), SKIN, W_HEAD, 6, 4)
	# Mouth: two lips and a dark line that turns up at the corners.
	for q: Array in [[0.0565, 0.0205, 0.0044, LIP, 0.0], [0.0490, 0.0175, 0.0054, LIP, 0.0]]:
		var mz := _surface(rings, n, 0, q[0], 0.0, false).z
		_ball(g, _hx(Vector3(0, q[0], mz + 0.004)), Vector3(q[1], q[2], 0.0078), q[3], W_HEAD, 10, 4)
	var hx := _hx()
	var prev := Vector3.ZERO
	for i in 7:
		var u := (i - 3) / 3.0
		var p := hx * _surface(rings, n, u * 0.0285, 0.0528 + u * u * 0.0062, 0.0032 - u * u * 0.0032, false)
		if i > 0:
			_tube(g, prev, p, 0.0017, 0.0017, IRIS, W_HEAD, 4)
		prev = p


static func _g_hair(g: Geo, style: String, hat: String, beard: bool) -> void:
	var c := Vector3(0, 0.140, 0.008)
	var r := Vector3(0.0855, 0.1215, 0.1055)
	if hat == "hood":
		if style != "none":
			_shell(g, _hx(c), r * 0.985, 46, 74, 80, HAIR, 0.02, 9)
	elif hat in ["custodian", "peaked", "cap", "cowboy"]:
		# Only what shows under the hat.
		if style != "bald" and style != "none":
			_shell(g, _hx(c), Vector3(0.0825, 0.108, 0.1015), 40, 97, 122, HAIR, 0.0, 7, 0.5)
	else:
		match style:
			"short":
				_shell(g, _hx(c), r, 60, 98, 124, HAIR, 0.018, 9, 0.55)
			"quiff":
				_shell(g, _hx(c), r * Vector3(0.985, 0.99, 0.99), 58, 96, 122, HAIR, 0.0, 7, 0.55)
				for i in 5:
					var x := (i - 2) * 0.023
					_ball(g, _hx(Vector3(x, 0.246 - absf(x) * 0.35, -0.048), Vector3(-0.75, x * -3.0, x * -4.0)), Vector3(0.020, 0.024, 0.052), HAIR, W_HEAD, 8, 6)
			"afro":
				_shell(g, _hx(c), r, 58, 98, 124, HAIR, 0.0, 7, 0.55)
				_ball(g, _hx(Vector3(0, 0.186, 0.047)), Vector3(0.138, 0.122, 0.130), HAIR, W_HEAD, 22, 13)
			"long", "bob", "pony", "bun":
				_shell(g, _hx(c), r * Vector3(1.02, 1.01, 1.02), 58, 100, 128, HAIR, 0.012, 11, 0.6)
				# A second layer, swept over to one side.
				_shell(g, _hx(c + Vector3(0.004, 0.002, -0.002), Vector3(-0.05, 0, 0.30)), r * Vector3(1.05, 1.04, 1.035), 61, 84, 50, HAIR, 0.008, 9, 0.8)
	if hat != "hood" and style in ["long", "bob", "pony", "bun"]:
		match style:
			"long", "bob":
				var lo := -0.135 if style == "long" else -0.005
				# Curtain behind the ears.
				_loft(g, _smooth([_r(lo, 0, 0, 0, 0, 0.070, HAIR), _r(lo + 0.006, 0.052, 0.012, 0.018, 0, 0.074, HAIR), _r(lo + 0.05, 0.076, 0.024, 0.032, 0, 0.066, HAIR), _r(0.055, 0.084, 0.040, 0.050, 0, 0.056, HAIR),
					_r(0.11, 0.086, 0.052, 0.068, 0, 0.044, HAIR), _r(0.17, 0.078, 0.05, 0.072, 0, 0.034, HAIR), _r(0.21, 0, 0, 0, 0, 0.03, HAIR)], 2), 16, W_HEAD, 2.4, _hx())
				for s: float in [-1.0, 1.0]:
					var e := 0.020 if style == "bob" else -0.045
					_loft(g, _smooth([_r(e, 0, 0, 0, s * 0.068, 0.004, HAIR), _r(e + 0.012, 0.010, 0.014, 0.022, s * 0.071, 0.004, HAIR), _r(0.075, 0.014, 0.022, 0.034, s * 0.078, 0.006, HAIR), _r(0.13, 0.012, 0.030, 0.040, s * 0.077, 0.004, HAIR), _r(0.185, 0.008, 0.02, 0.03, s * 0.062, 0.0, HAIR), _r(0.20, 0, 0, 0, s * 0.055, 0, HAIR)], 2), 8, W_HEAD, 2.0, _hx())
			"pony":
				_ball(g, _hx(Vector3(0, 0.178, 0.112)), Vector3(0.020, 0.020, 0.020), ACC, W_HEAD, 8, 5)
				_loft(g, _smooth([_r(-0.060, 0, 0, 0, 0, 0.128, HAIR), _r(-0.045, 0.012, 0.012, 0.012, 0, 0.130, HAIR), _r(0.03, 0.026, 0.020, 0.022, 0, 0.142, HAIR), _r(0.11, 0.030, 0.022, 0.024, 0, 0.146, HAIR), _r(0.165, 0.022, 0.020, 0.016, 0, 0.134, HAIR), _r(0.185, 0, 0, 0, 0, 0.122, HAIR)], 2), 10, W_HEAD, 2.0, _hx())
			"bun":
				var low := hat != ""
				_ball(g, _hx(Vector3(0, 0.075 if low else 0.245, 0.108 if low else 0.052)), Vector3(0.036, 0.034, 0.034), HAIR, W_HEAD, 10, 7)
	if beard:
		var h := _head_rings("")
		var pts := [[0.004, -0.018, 0.018], [0.014, -0.034, 0.034], [0.030, -0.050, 0.050], [0.043, -0.0575, 0.0575]]
		_patch_head(g, h, pts, 0.0055)
		for s: float in [-1.0, 1.0]:
			var a := s * 0.030
			var e := s * 0.0675
			_patch_head(g, h, [[0.040, minf(a, s * 0.0595), maxf(a, s * 0.0595)], [0.060, minf(s * 0.036, s * 0.0645), maxf(s * 0.036, s * 0.0645)], [0.085, minf(s * 0.058, e), maxf(s * 0.058, e)], [0.115, minf(s * 0.066, s * 0.071), maxf(s * 0.066, s * 0.071)]], 0.0050)
		_patch_head(g, h, [[0.0625, -0.030, 0.030], [0.071, -0.020, 0.020]], 0.0060)


static func _patch_head(g: Geo, rings: Array, pts: Array, off: float, slot := HAIR) -> void:
	var t := Geo.new()
	_patch(t, rings, 2.15, pts, off, slot, W_HEAD, false, 13, 3)
	var xf := _hx()
	var base := g.v.size()
	for p in t.v:
		g.v.append(xf * p)
	g.n.append_array(t.n)
	g.b.append_array(t.b)
	g.w.append_array(t.w)
	for k in t.i:
		g.i.append(k + base)
	g.run_slot.append_array(t.run_slot)
	g.run_len.append_array(t.run_len)


static func _g_hat(g: Geo, hat: String) -> void:
	match hat:
		"hood":
			# A cup around the head, open to the front. Loft axis = forward; z+ = up.
			var xf := _hx() * Transform3D(Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP), Vector3.ZERO)
			_loft(g, _smooth([_r(-0.150, 0, 0, 0, 0, 0.115, TOP), _r(-0.142, 0.048, 0.055, 0.050, 0, 0.115, TOP), _r(-0.110, 0.082, 0.110, 0.095, 0, 0.115, TOP), _r(-0.050, 0.099, 0.145, 0.132, 0, 0.120, TOP), _r(0.010, 0.100, 0.140, 0.146, 0, 0.122, TOP),
				_r(0.060, 0.094, 0.130, 0.142, 0, 0.120, TOP), _r(0.088, 0.086, 0.122, 0.132, 0, 0.118, TOP), _r(0.092, 0.078, 0.114, 0.122, 0, 0.118, TOP), _r(0.070, 0.074, 0.105, 0.114, 0, 0.118, TOP2), _r(0.0, 0.074, 0.10, 0.112, 0, 0.12, TOP2)], 2), 18, W_HEAD, 2.1, xf)
			# Cloth between the hood and the shoulders.
			_loft(g, _smooth([_r(1.44, 0.118, 0.080, 0.118, 0, 0.012, TOP), _r(1.49, 0.100, 0.070, 0.112, 0, 0.012, TOP), _r(1.55, 0.092, 0.066, 0.112, 0, 0.012, TOP), _r(1.60, 0.088, 0.050, 0.110, 0, 0.018, TOP)], 2), 16, W_NECK)
		"custodian":
			_loft(g, _smooth([_r(0.178, 0.066, 0.078, 0.088, 0, 0.004, HAT), _r(0.163, 0.092, 0.118, 0.118, 0, 0.002, HAT), _r(0.168, 0.095, 0.123, 0.122, 0, 0.002, HAT), _r(0.182, 0.086, 0.100, 0.108, 0, 0.002, HAT), _r(0.205, 0.0855, 0.098, 0.107, 0, 0.002, HAT),
				_r(0.260, 0.082, 0.093, 0.100, 0, 0.003, HAT), _r(0.310, 0.067, 0.074, 0.080, 0, 0.004, HAT), _r(0.345, 0.040, 0.043, 0.046, 0, 0.005, HAT), _r(0.358, 0.012, 0.012, 0.012, 0, 0.005, HAT), _r(0.360, 0, 0, 0, 0, 0.005, HAT)], 2), 20, W_HEAD, 2.0, _hx())
			_loft(g, [_r(0.186, 0.080, 0.09, 0.10, 0, 0.002, BLACK), _r(0.186, 0.0885, 0.102, 0.110, 0, 0.002, BLACK), _r(0.199, 0.0882, 0.101, 0.110, 0, 0.002, BLACK), _r(0.199, 0.080, 0.09, 0.10, 0, 0.002, BLACK)], 20, W_HEAD, 2.0, _hx())
			_ball(g, _hx(Vector3(0, 0.362, 0.005)), Vector3(0.013, 0.013, 0.013), HAT2, W_HEAD, 8, 5)
			# Brunswick star.
			for i in 4:
				_ball(g, _hx(Vector3(0, 0.243, -0.092), Vector3(-0.10, 0, PI * 0.25 * i)), Vector3(0.010, 0.036, 0.006), HAT2, W_HEAD, 6, 4)
			_ball(g, _hx(Vector3(0, 0.243, -0.097)), Vector3(0.012, 0.012, 0.005), HAT, W_HEAD, 8, 4)
			# Chin strap.
			for s: float in [-1.0, 1.0]:
				_tube(g, _hx() * Vector3(s * 0.079, 0.175, -0.018), _hx() * Vector3(s * 0.066, 0.045, -0.040), 0.0045, 0.0045, BLACK, W_HEAD, 5)
				_tube(g, _hx() * Vector3(s * 0.066, 0.045, -0.040), _hx() * Vector3(0, -0.006, -0.052), 0.0045, 0.0045, BLACK, W_HEAD, 5)
		"peaked":
			_loft(g, [_r(0.180, 0.07, 0.08, 0.09, 0, 0.004, HAT2), _r(0.166, 0.082, 0.093, 0.107, 0, 0.004, HAT2), _r(0.182, 0.084, 0.096, 0.109, 0, 0.004, HAT2), _r(0.198, 0.085, 0.098, 0.109, 0, 0.004, HAT2), _r(0.202, 0.088, 0.103, 0.110, 0, 0.002, HAT),
				_r(0.236, 0.116, 0.136, 0.124, 0, -0.002, HAT), _r(0.250, 0.114, 0.136, 0.120, 0, -0.002, HAT), _r(0.257, 0.098, 0.118, 0.100, 0, -0.002, HAT), _r(0.254, 0, 0, 0, 0, -0.002, HAT)], 20, W_HEAD, 2.0, _hx())
			_ball(g, _hx(Vector3(0, 0.163, -0.100), Vector3(-0.42, 0, 0)), Vector3(0.074, 0.006, 0.046), BLACK, W_HEAD, 14, 5)
			_ball(g, _hx(Vector3(0, 0.212, -0.110), Vector3(0.2, 0, 0)), Vector3(0.017, 0.020, 0.007), REFL, W_HEAD, 8, 5)
		"cap":
			_shell(g, _hx(Vector3(0, 0.150, 0.006)), Vector3(0.0865, 0.120, 0.1090), 78, 84, 92, HAT)
			_ball(g, _hx(Vector3(0, 0.172, -0.128), Vector3(-0.18, 0, 0)), Vector3(0.066, 0.007, 0.060), HAT, W_HEAD, 14, 5)
			_ball(g, _hx(Vector3(0, 0.271, 0.006)), Vector3(0.009, 0.006, 0.009), HAT2, W_HEAD, 6, 4)
			_ball(g, _hx(Vector3(0, 0.205, -0.0945), Vector3(0.42, 0, 0)), Vector3(0.020, 0.018, 0.005), HAT2, W_HEAD, 8, 4)
		"cowboy":
			# Brim curls up at the sides.
			var rows: Array[PackedVector3Array] = []
			var slots := PackedInt32Array()
			for i in 6:
				var row := PackedVector3Array()
				row.resize(24)
				var u: float = [0.0, 0.55, 1.0, 1.0, 0.55, 0.0][i]
				for j in 24:
					var a := TAU * j / 24.0
					var cx := cos(a)
					row[j] = _hx() * Vector3(cx * lerpf(0.080, 0.165, u), 0.186 + absf(cx * cx * cx) * u * u * 0.075 - absf(sin(a)) * u * 0.012 + (0.006 if i > 2 else 0.0), 0.004 + sin(a) * lerpf(0.095, 0.185, u))
				rows.append(row)
				slots.append(HAT)
			_grid(g, rows, slots, true, W_HEAD)
			_loft(g, _smooth([_r(0.182, 0.083, 0.098, 0.108, 0, 0.004, HAT2), _r(0.208, 0.082, 0.097, 0.107, 0, 0.004, HAT), _r(0.250, 0.077, 0.094, 0.102, 0, 0.004, HAT), _r(0.300, 0.062, 0.086, 0.094, 0, 0.004, HAT), _r(0.316, 0.040, 0.066, 0.074, 0, 0.004, HAT), _r(0.300, 0, 0, 0, 0, 0.004, HAT)], 2), 18, W_HEAD, 2.0, _hx())
		"cone":
			var xf := _hx(Vector3(0.006, 0.208, 0.010), Vector3(0.05, 0.4, -0.09))
			_loft(g, [_r(0.0, 0, 0, 0, 0, 0, HAT), _r(0.0, 0.135, 0.135, 0.135, 0, 0, HAT), _r(0.022, 0.135, 0.135, 0.135, 0, 0, HAT), _r(0.024, 0.10, 0.10, 0.10, 0, 0, HAT)], 24, W_HEAD, 7.0, xf)
			_loft(g, [_r(0.015, 0.100, 0.100, 0.100, 0, 0, HAT), _r(0.105, 0.080, 0.080, 0.080, 0, 0, HAT2), _r(0.225, 0.053, 0.053, 0.053, 0, 0, HAT), _r(0.370, 0.022, 0.022, 0.022, 0, 0, HAT), _r(0.376, 0.016, 0.016, 0.016, 0, 0, HAT), _r(0.376, 0, 0, 0, 0, 0, HAT)], 18, W_HEAD, 2.0, xf)
		"party":
			var xf := _hx(Vector3(0.020, 0.238, 0.0), Vector3(0.10, 0, -0.20))
			var rings := []
			for i in 9:
				var r := 0.062 * (1.0 - i / 8.6)
				rings.append(_r(i * 0.021, r, r, r, 0, 0, HAT if i % 2 == 0 else HAT2))
			_loft(g, rings, 14, W_HEAD, 2.0, xf)
			_ball(g, xf * _at(0, 0.172, 0), Vector3(0.019, 0.019, 0.019), HAT2, W_HEAD, 8, 6)
		"crown":
			var xf := _hx(Vector3(0, 0.200, 0.004), Vector3(0.06, 0, 0.05))
			_loft(g, [_r(0.004, 0.070, 0.080, 0.088, 0, 0, HAT), _r(0.0, 0.080, 0.092, 0.101, 0, 0, HAT), _r(0.032, 0.084, 0.096, 0.105, 0, 0, HAT), _r(0.030, 0.077, 0.088, 0.096, 0, 0, HAT), _r(0.004, 0.070, 0.080, 0.088, 0, 0, HAT)], 20, W_HEAD, 2.0, xf)
			for i in 8:
				var a := TAU * i / 8.0 - PI * 0.5
				var p := Vector3(cos(a) * 0.082, 0.028, sin(a) * (0.094 if sin(a) < 0.0 else 0.102))
				var top := p * Vector3(1.10, 1, 1.10) + Vector3(0, 0.048, 0)
				_tube(g, xf * p, xf * top, 0.018, 0.005, HAT, W_HEAD, 6)
				_ball(g, xf * _at(top.x, top.y + 0.008, top.z), Vector3(0.010, 0.010, 0.010), LIP, W_HEAD, 6, 4)


static func _g_earpiece(g: Geo) -> void:
	# Coil from the ear to the collar.
	var prev := _hx() * Vector3(0.083, 0.100, 0.006)
	_ball(g, Transform3D(Basis.IDENTITY, prev), Vector3(0.008, 0.012, 0.010), WHITE, W_HEAD, 6, 4)
	for i in range(1, 11):
		var u := i / 10.0
		var p := prev.lerp(_hx() * Vector3(0.066, -0.040, 0.050), 0.0)
		p = (_hx() * Vector3(lerpf(0.083, 0.060, u), lerpf(0.100, -0.030, u), lerpf(0.022, 0.050, u))) + Vector3(cos(i * 1.6), 0, sin(i * 1.6)) * 0.005
		_tube(g, prev, p, 0.0032, 0.0032, WHITE, W_HEAD, 5)
		prev = p


static func _g_extra(g: Geo, extra: String, b: int, top: String) -> void:
	var off: float = {tee = 0.004, shirt = 0.004, hoodie = 0.018, suit = 0.012, dress = 0.006, vest_top = 0.006}.get(top, 0.018)
	var rings := _torso_rings(b, off, 0.90, TOP)
	match extra:
		"police":
			# Hi-vis vest with reflective bands, radio, badge, kit belt.
			var vest := []
			for r: Array in _torso_rings(b, 0.020, 0.97, HIVIS):
				if r[0] < 1.452:
					vest.append(r)
			for r: Array in vest:
				var y: float = r[0]
				if (y > 1.03 and y < 1.075) or (y > 1.17 and y < 1.215):
					r[6] = REFL
			var l: Array = vest[-1]
			vest.append(_r(l[0] + 0.004, l[1] * 0.86, l[2] * 0.86, l[3] * 0.86, 0, 0, HIVIS))
			_loft(g, _hem(vest), 20, W_TORSO, TN)
			for s: float in [-1.0, 1.0]:
				for back: bool in [false, true]:
					_patch(g, vest, TN, [[1.215, s * 0.088 - 0.020, s * 0.088 + 0.020], [1.41, s * 0.088 - 0.020, s * 0.088 + 0.020]], 0.004, REFL, W_TORSO, back, 4, 6)
			_patch(g, vest, TN, [[0.975, -0.004, 0.004], [1.43, -0.004, 0.004]], 0.005, BLACK, W_TORSO, false, 3, 10)
			# Dark name panel on the back.
			_patch(g, vest, TN, [[1.275, -0.085, 0.085], [1.345, -0.085, 0.085]], 0.007, HAT, W_TORSO, true, 9, 3)
			for i in 6:
				var x := -0.0625 + i * 0.025
				_patch(g, vest, TN, [[1.292, x - 0.0085, x + 0.0085], [1.328, x - 0.0085, x + 0.0085]], 0.010, HAT2, W_TORSO, true, 3, 2)
			var p := _surface(vest, TN, -0.088, 1.33, 0.012, false)
			_ball(g, _at(p.x, p.y, p.z), Vector3(0.021, 0.040, 0.015), BLACK, W_TORSO, 8, 6)
			_tube(g, p + Vector3(-0.010, 0.030, 0), p + Vector3(-0.010, 0.085, 0.006), 0.005, 0.004, BLACK, W_TORSO, 5)
			for k in 5:
				var q: Array = [[-0.13, 0.03], [0.13, 0.035], [-0.07, 0.022], [0.075, 0.025], [0.155, 0.028]][k]
				var z := _surface(rings, TN, q[0], 0.94, 0.012, k == 4).z
				_ball(g, _at(q[0], 0.925, z), Vector3(0.020, q[1], 0.018), BLACK, W_TORSO, 8, 5)
		"bouncer":
			# Licence on a lanyard.
			for s: float in [-1.0, 1.0]:
				_tube(g, _surface(rings, TN, s * 0.062, 1.44, 0.014, false), _surface(rings, TN, s * 0.012, 1.185, 0.016, false), 0.0035, 0.0035, HIVIS, W_TORSO, 5)
			_patch(g, rings, TN, [[1.105, -0.027, 0.027], [1.185, -0.027, 0.027]], 0.018, WHITE, W_TORSO, false, 4, 2)
			_patch(g, rings, TN, [[1.165, -0.027, 0.027], [1.180, -0.027, 0.027]], 0.020, HIVIS, W_TORSO, false, 4, 1)
		"driver":
			_tie(g, rings)
			_patch(g, rings, TN, [[1.29, -0.105, -0.055], [1.302, -0.105, -0.055]], 0.007, HAT, W_TORSO, false, 4, 1)
			_patch(g, rings, TN, [[1.24, 0.055, 0.110], [1.305, 0.055, 0.110]], 0.006, TOPS, W_TORSO, false, 4, 2)
		"sash":
			var pts := []
			for i in 9:
				var u := i / 8.0
				var cx := lerpf(0.115, -0.105, u)
				pts.append([lerpf(0.985, 1.425, u), cx - 0.042, cx + 0.042])
			_patch(g, rings, TN, pts, 0.010, ACC, W_TORSO, false, 6, 3)
			for p: Array in pts:
				var a: float = p[1]
				p[1] = -p[2]
				p[2] = -a
			_patch(g, rings, TN, pts, 0.010, ACC, W_TORSO, true, 6, 3)
			# Print on the sash.
			for i in 6:
				var u := 0.30 + i * 0.075
				var cx := lerpf(0.115, -0.105, u)
				var y := lerpf(0.985, 1.425, u)
				_patch(g, rings, TN, [[y - 0.010, cx - 0.016, cx + 0.016], [y + 0.010, cx - 0.022, cx + 0.010]], 0.014, TOP, W_TORSO, false, 3, 1)
		"scarf":
			var cols := [ACC, TOP]
			var rr := []
			for i in 7:
				var a := PI * i / 6.0
				rr.append(_r(1.462 - cos(a) * 0.034, 0.078 + sin(a) * 0.026, 0.066 + sin(a) * 0.026, 0.074 + sin(a) * 0.026, 0, 0.006, ACC))
			_loft(g, rr, 16, W_TORSO)
			for i in 5:
				var y := 1.40 - i * 0.055
				_patch(g, rings, TN, [[y - 0.055, 0.030, 0.092], [y, 0.030, 0.092]], 0.014, cols[i % 2], W_TORSO, false, 5, 3)
		"bow":
			var z := _surface(rings, TN, 0, 1.44, 0.004, false).z - 0.006
			for s: float in [-1.0, 1.0]:
				_ball(g, _at(s * 0.027, 1.447, z, Vector3(0, 0, s * 0.12)), Vector3(0.026, 0.017, 0.010), ACC, W_TORSO, 8, 5)
			_ball(g, _at(0, 1.447, z - 0.004), Vector3(0.009, 0.011, 0.010), ACC, W_TORSO, 6, 4)
			_patch(g, rings, TN, [[1.31, 0.080, 0.125], [1.335, 0.085, 0.120]], 0.010, WHITE, W_TORSO, false, 4, 1)
		"medallion":
			for s: float in [-1.0, 1.0]:
				_tube(g, _surface(rings, TN, s * 0.050, 1.445, 0.006, false), _surface(rings, TN, s * 0.004, 1.275, 0.010, false), 0.004, 0.004, ACC, W_TORSO, 5)
			_ball(g, _at(0, 1.258, _surface(rings, TN, 0, 1.258, 0.012, false).z), Vector3(0.028, 0.028, 0.007), ACC, W_TORSO, 12, 5)
		"garland":
			for i in 18:
				var a := TAU * i / 18.0
				var front := -sin(a)
				var y := 1.375 - front * 0.085
				var p := _surface(rings, TN, cos(a) * 0.098, y, 0.014, front < 0.0)
				_ball(g, _at(p.x, p.y, p.z, Vector3(a, a * 2.0, 0)), Vector3(0.024, 0.020, 0.018), [ACC, LIP, WHITE][i % 3], W_TORSO, 7, 4)
			# Big spots on the shirt.
			for q: Array in [[-0.09, 1.10], [0.05, 1.02], [0.10, 1.17], [-0.03, 1.19], [-0.10, 0.98], [0.12, 0.96]]:
				for back: bool in [false, true]:
					var pts := []
					for i in 5:
						var a := PI * i / 4.0
						var w := maxf(sin(a) * 0.024, 0.001)
						pts.append([q[1] - cos(a) * 0.024, q[0] - w, q[0] + w])
					_patch(g, rings, TN, pts, 0.006, ACC, W_TORSO, back, 4, 1)
		"print":
			# A heart.
			for s: float in [-1.0, 1.0]:
				var pts := [[1.175, 0.0, 0.002], [1.22, 0.0, 0.040], [1.265, 0.0, 0.068], [1.295, 0.0, 0.066], [1.315, 0.012, 0.048]]
				if s < 0.0:
					for p: Array in pts:
						var x: float = p[1]
						p[1] = -p[2]
						p[2] = -x
				_patch(g, rings, TN, pts, 0.006, TOP2, W_TORSO, false, 5, 3)
		"scruffy":
			# Stains and a patch.
			_patch(g, rings, TN, [[1.13, -0.10, -0.045], [1.19, -0.095, -0.050]], 0.005, TOP2, W_TORSO, false, 4, 2)
