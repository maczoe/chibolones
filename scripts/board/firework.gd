class_name SingleFirework
extends Node2D
## One reusable firework shell (vertical slice W4, user-supplied look):
## soft-circle sparks núcleo-blanco → color → fade, a single expanding
## flash particle, and a drawn shockwave ring (fast start, soft decel).
## Reuse the same node: trigger_explosion() cancels any shell in flight
## with restart() + emitting = true, so shows never stack. With the
## board's WorldEnvironment glow enabled, the palette runs above 1.0 RGB
## so the flash and sparks bloom.

enum ExplosionSize {
	PEQUENA,
	MEDIANA,
	GRANDE,
	MEGA,
}

@export var current_size: ExplosionSize = ExplosionSize.MEDIANA
@export var base_palette: Array[Color] = [
	Color(1.4, 0.49, 0.49),
	Color(1.4, 1.09, 0.35),
	Color(0.49, 1.34, 0.91),
	Color(0.49, 1.01, 1.4),
	Color(1.15, 0.63, 1.4),
	Color(1.4, 0.73, 1.15),
]

const SIZE_CONFIGS := {
	ExplosionSize.PEQUENA:
	{
		"amount": 55,
		"speed_min": 90.0,
		"speed_max": 220.0,
		"scale_min": 0.7,
		"scale_max": 1.3,
		"lifetime": 0.9,
		"ring_max_radius": 75.0,
		"ring_width": 3.0,
		"flash_scale": 1.4,
	},
	ExplosionSize.MEDIANA:
	{
		"amount": 120,
		"speed_min": 160.0,
		"speed_max": 390.0,
		"scale_min": 1.0,
		"scale_max": 1.9,
		"lifetime": 1.25,
		"ring_max_radius": 145.0,
		"ring_width": 4.5,
		"flash_scale": 2.3,
	},
	ExplosionSize.GRANDE:
	{
		"amount": 220,
		"speed_min": 240.0,
		"speed_max": 580.0,
		"scale_min": 1.3,
		"scale_max": 2.6,
		"lifetime": 1.6,
		"ring_max_radius": 240.0,
		"ring_width": 6.5,
		"flash_scale": 3.4,
	},
	ExplosionSize.MEGA:
	{
		"amount": 380,
		"speed_min": 320.0,
		"speed_max": 820.0,
		"scale_min": 1.6,
		"scale_max": 3.4,
		"lifetime": 2.05,
		"ring_max_radius": 370.0,
		"ring_width": 9.0,
		"flash_scale": 4.8,
	},
}

var _sparks: GPUParticles2D
var _flash: GPUParticles2D
var _particle_texture: Texture2D

# State of the only explosion in flight.
var _active_color: Color = Color.WHITE
var _explosion_elapsed: float = 0.0
var _explosion_duration: float = 0.0
var _is_exploding: bool = false

# Shockwave ring parameters.
var _ring_radius: float = 0.0
var _ring_max_radius: float = 145.0
var _ring_width: float = 4.5
var _ring_alpha: float = 0.0


func _ready() -> void:
	_particle_texture = _create_soft_circle_texture(32)
	_setup_sparks_node()
	_setup_flash_node()


func _process(delta: float) -> void:
	if not _is_exploding:
		return

	_explosion_elapsed += delta
	var progress: float = clampf(_explosion_elapsed / maxf(_explosion_duration, 0.001), 0.0, 1.0)

	# Fast expansion at the start with a soft deceleration.
	var eased_ring: float = 1.0 - pow(1.0 - minf(progress * 1.45, 1.0), 3.0)
	_ring_radius = lerpf(6.0, _ring_max_radius, eased_ring)
	_ring_alpha = (1.0 - progress) * 0.85

	queue_redraw()

	if progress >= 1.0:
		_is_exploding = false
		_ring_alpha = 0.0
		queue_redraw()


func _draw() -> void:
	if not _is_exploding or _ring_alpha <= 0.01:
		return

	var ring_color := Color(
		lerpf(_active_color.r, 1.0, 0.35),
		lerpf(_active_color.g, 1.0, 0.35),
		lerpf(_active_color.b, 1.0, 0.35),
		_ring_alpha
	)
	# Bright outer ring.
	draw_arc(Vector2.ZERO, _ring_radius, 0.0, TAU, 64, ring_color, _ring_width, true)

	# Fainter secondary ring for depth.
	if _ring_radius > 16.0:
		var inner_color := Color(
			_active_color.r, _active_color.g, _active_color.b, _ring_alpha * 0.4
		)
		draw_arc(
			Vector2.ZERO,
			_ring_radius * 0.72,
			0.0,
			TAU,
			48,
			inner_color,
			maxf(1.5, _ring_width * 0.5),
			true
		)


## Fire ONE explosion at `world_pos` (or at the node's position when not
## given). A shell already in flight is cancelled and restarted cleanly.
func trigger_explosion(
	world_pos: Vector2 = global_position,
	size: ExplosionSize = current_size,
	custom_color: Color = Color(0, 0, 0, 0)
) -> void:
	current_size = size
	global_position = world_pos

	var cfg: Dictionary = SIZE_CONFIGS[current_size]
	if custom_color.a > 0.0:
		_active_color = custom_color
	else:
		_active_color = base_palette[randi() % base_palette.size()]

	# Cut any previous emission before restarting.
	_sparks.emitting = false
	_flash.emitting = false

	_configure_sparks(cfg, _active_color)
	_configure_flash(cfg, _active_color)

	_explosion_duration = cfg["lifetime"]
	_explosion_elapsed = 0.0
	_ring_radius = 6.0
	_ring_max_radius = cfg["ring_max_radius"]
	_ring_width = cfg["ring_width"]
	_ring_alpha = 0.85
	_is_exploding = true

	# Reset the emitters so only this burst exists.
	_sparks.restart()
	_sparks.emitting = true

	_flash.restart()
	_flash.emitting = true

	queue_redraw()


func set_size(size: ExplosionSize) -> void:
	current_size = size


## Lifetime of one tier's shell, for callers scheduling around a burst.
func shell_lifetime(size: ExplosionSize = current_size) -> float:
	return SIZE_CONFIGS[size]["lifetime"]


func _setup_sparks_node() -> void:
	_sparks = get_node_or_null("SparksParticles")
	if _sparks == null:
		_sparks = GPUParticles2D.new()
		_sparks.name = "SparksParticles"
		add_child(_sparks)

	_sparks.one_shot = true
	_sparks.explosiveness = 1.0
	_sparks.local_coords = false
	_sparks.texture = _particle_texture

	var mat := ParticleProcessMaterial.new()
	mat.particle_flag_disable_z = true
	mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINT
	mat.direction = Vector3(0.0, -1.0, 0.0)
	mat.spread = 180.0
	mat.gravity = Vector3(0.0, 140.0, 0.0)
	mat.damping_min = 45.0
	mat.damping_max = 95.0

	# Scale curve: born bright, shrinking to nothing at the end.
	var scale_curve := Curve.new()
	scale_curve.add_point(Vector2(0.0, 1.0))
	scale_curve.add_point(Vector2(0.65, 0.75))
	scale_curve.add_point(Vector2(1.0, 0.0))
	var scale_tex := CurveTexture.new()
	scale_tex.curve = scale_curve
	mat.scale_curve = scale_tex

	_sparks.process_material = mat


func _setup_flash_node() -> void:
	_flash = get_node_or_null("FlashParticles")
	if _flash == null:
		_flash = GPUParticles2D.new()
		_flash.name = "FlashParticles"
		add_child(_flash)

	_flash.one_shot = true
	_flash.explosiveness = 1.0
	_flash.amount = 1
	_flash.lifetime = 0.16
	_flash.local_coords = true
	_flash.texture = _particle_texture

	# The scene owns the shape: when firework.tscn already carries a process
	# material, edit THAT one in place, so tuning the scene in the editor is
	# what changes every board's fireworks (only the per-explosion values —
	# amount, colours, lifetime — are set from code).
	var mat: ParticleProcessMaterial = _sparks.process_material as ParticleProcessMaterial
	if mat == null:
		mat = ParticleProcessMaterial.new()
	mat.particle_flag_disable_z = true
	mat.gravity = Vector3.ZERO
	mat.initial_velocity_min = 0.0
	mat.initial_velocity_max = 0.0

	var flash_curve := Curve.new()
	flash_curve.add_point(Vector2(0.0, 1.0))
	flash_curve.add_point(Vector2(1.0, 0.0))
	var flash_curve_tex := CurveTexture.new()
	flash_curve_tex.curve = flash_curve
	mat.scale_curve = flash_curve_tex

	_flash.process_material = mat


func _configure_sparks(cfg: Dictionary, color: Color) -> void:
	_sparks.amount = cfg["amount"]
	_sparks.lifetime = cfg["lifetime"]

	var mat: ParticleProcessMaterial = _sparks.process_material
	mat.initial_velocity_min = cfg["speed_min"]
	mat.initial_velocity_max = cfg["speed_max"]
	# Smaller sparks (round 3): overall particle size cut, so the shell
	# reads crisper.
	mat.scale_min = cfg["scale_min"] * 0.65
	mat.scale_max = cfg["scale_max"] * 0.65

	# Color gradient: warm white core -> main color -> transparent. A
	# random subset of the sparks stays white-hot through the whole ramp
	# (round 3 of the look), so the burst mixes colored shells with white
	# glints instead of a single flat color.
	var gradient := Gradient.new()
	var white_hot := randf() < 0.3
	if white_hot:
		gradient.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
		gradient.add_point(0.55, Color(1.0, 0.98, 0.9, 0.9))
		gradient.set_color(gradient.get_point_count() - 1, Color(1.0, 0.9, 0.75, 0.0))
	else:
		gradient.set_color(0, Color(1.0, 0.96, 0.85, 1.0))
		gradient.add_point(0.2, color)
		gradient.add_point(0.75, Color(color.r * 0.85, color.g * 0.75, color.b * 0.9, 0.55))
		gradient.set_color(
			gradient.get_point_count() - 1, Color(color.r * 0.4, color.g * 0.4, color.b * 0.4, 0.0)
		)

	var grad_tex := GradientTexture1D.new()
	grad_tex.gradient = gradient
	mat.color_ramp = grad_tex


func _configure_flash(cfg: Dictionary, color: Color) -> void:
	var mat: ParticleProcessMaterial = _flash.process_material
	mat.scale_min = cfg["flash_scale"]
	mat.scale_max = cfg["flash_scale"]
	mat.color = Color(
		lerpf(color.r, 1.0, 0.65), lerpf(color.g, 1.0, 0.65), lerpf(color.b, 1.0, 0.65), 0.95
	)


func _create_soft_circle_texture(size: int) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(size * 0.5, size * 0.5)
	var max_dist := size * 0.5

	for y in range(size):
		for x in range(size):
			var dist := Vector2(x + 0.5, y + 0.5).distance_to(center)
			var norm := clampf(1.0 - (dist / max_dist), 0.0, 1.0)
			# Soft quadratic falloff to avoid hard edges.
			var alpha := pow(norm, 1.8)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))

	return ImageTexture.create_from_image(img)
