class_name MarbleFactory
extends RefCounted
## Builds marble RigidBody3D instances from a MarbleDef. One 3D model,
## identity via def data: the material style comes from MarbleDef.style
## (swirl = solid palette color, fire = glowing core, glass = translucent),
## so a new look is a def, not a code change. Texture/shader patterns and
## prize models arrive in M6. Contact reporting is on so gameplay can emit
## wall and embedded-hit events.
##
## The marble unit itself (body + sphere collider + mesh) is the editable scene
## scenes/board/marble.tscn (rework S6); this factory only stamps the def onto
## it, so a developer can reshape the marble in the editor.

const MarbleScene := preload("res://scenes/board/marble.tscn")

## Fire style: dark core with an emissive flame color, so the marble reads
## as burning from the inside.
const FIRE_CORE_COLOR := Color(0.2, 0.05, 0.02)
const FIRE_EMISSION_COLOR := Color(1.0, 0.45, 0.1)
const FIRE_EMISSION_ENERGY := 2.0
## Glass style: translucent tint, glossy and slightly metallic.
const GLASS_ALPHA := 0.55


static func make(def: MarbleDef, variant: int = 0) -> RigidBody3D:
	var marble := MarbleScene.instantiate() as RigidBody3D
	marble.mass = def.mass
	var phys := PhysicsMaterial.new()
	phys.bounce = def.bounce
	phys.friction = def.friction
	marble.physics_material_override = phys
	# The scene's shape and mesh are local to each instance, so a def with a
	# different radius never resizes a marble already in play.
	var collider: CollisionShape3D = marble.get_node(^"%Collider")
	var shape := collider.shape as SphereShape3D
	shape.radius = def.radius
	var mesh_i: MeshInstance3D = marble.get_node(^"%Mesh")
	var sphere := mesh_i.mesh as SphereMesh
	sphere.radius = def.radius
	sphere.height = def.radius * 2.0
	mesh_i.material_override = _make_material(def, variant)
	return marble


## Style -> material. Purely visual: collider, mass and physics never
## depend on it, and an unknown style falls back to the POC "swirl" look.
static func _make_material(def: MarbleDef, variant: int) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	var tint: Color = def.palette[variant % def.palette.size()]
	match def.style:
		&"fire":
			mat.albedo_color = FIRE_CORE_COLOR
			mat.emission_enabled = true
			mat.emission = FIRE_EMISSION_COLOR
			mat.emission_energy_multiplier = FIRE_EMISSION_ENERGY
		&"glass":
			# Crystal: brighter tint, hard gloss, rim sparkle and a faint
			# inner glow so it reads against any board color.
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color = Color(tint.r, tint.g, tint.b, 0.78)
			mat.metallic = 0.6
			mat.roughness = 0.03
			mat.rim_enabled = true
			mat.rim = 0.6
			mat.rim_tint = 0.2
			mat.emission_enabled = true
			mat.emission = Color(tint.r, tint.g, tint.b) * 0.4
			mat.emission_energy_multiplier = 0.5
		_:
			# Default "swirl": the POC look, one solid palette color.
			mat.albedo_color = tint
			mat.metallic = 0.1
			mat.roughness = 0.25
	return mat
