extends RefCounted
## Look of the tower floors: shader materials and atmosphere, per floor theme (main.gd FLOORS).
##   ground_material(theme)   world-space dirt / dark patches / moss, wet spots that catch the torch
##   wall_material(theme)     triplanar old stone with streaks, moss on top, damp at the base
##   water_material()         dark water with moving ripples, glints and a fresnel edge
##   add_mist(...)            slow drifting ground mist (lit, so only visible near light)
##   add_light_shafts(...)    faint moonlight falling through holes in the canopy, with dust
##   motes(color, kind)       floating particles around the hero: spores, fireflies, pollen, embers
## Everything works on the Mobile renderer (no volumetrics, no screen textures).

const FX := preload("res://scripts/fx.gd")

static var _noise_tex: NoiseTexture2D
static var _detail_tex: NoiseTexture2D
static var _normal_tex: NoiseTexture2D
static var _soft_tex: GradientTexture2D

const GROUND_SHADER := """
shader_type spatial;
render_mode specular_schlick_ggx;
uniform vec3 base_color : source_color;
uniform vec3 dark_color : source_color;
uniform vec3 moss_color : source_color;
uniform float moss_amount = 0.5;
uniform float wet = 0.5;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
uniform sampler2D detail : repeat_enable, filter_linear_mipmap;
uniform sampler2D nrm : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D trail_mask : filter_linear, repeat_disable;
uniform sampler2D water_mask : filter_linear, repeat_disable;
uniform vec2 mask_size = vec2(1.0);
uniform vec2 mask_origin = vec2(0.0);
uniform float use_masks = 0.0;
uniform sampler2D walk_mask : filter_linear, repeat_disable;
uniform float use_walk = 0.0;
uniform vec3 trail_color : source_color = vec3(0.16, 0.11, 0.07);
varying vec3 wpos;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec2 uv = wpos.xz;
	vec2 muv = (wpos.xz - mask_origin) / mask_size;
	float inside = step(0.0, muv.x) * step(0.0, muv.y) * step(muv.x, 1.0) * step(muv.y, 1.0);
	float wobble = texture(noise, uv * 0.35).r - 0.5;
	float tr = smoothstep(0.25, 0.6, texture(trail_mask, muv).r + wobble * 0.35) * use_masks * inside;
	float bank = smoothstep(0.15, 0.5, texture(water_mask, muv).r + wobble * 0.2) * use_masks;
	float n = texture(noise, uv * 0.05).r;
	float m = texture(noise, uv * 0.11 + vec2(0.37, 0.11)).r;
	float d = texture(detail, uv * 0.6).r;
	vec3 c = mix(dark_color, base_color, smoothstep(0.3, 0.7, n));
	c = mix(c, moss_color, smoothstep(0.75 - moss_amount * 0.3, 0.9, m) * 0.85);
	// off the trails: dark undergrowth and leaf litter; outside the map: deep shadow
	float wild = use_masks * (1.0 - tr);
	c = mix(c, mix(dark_color, moss_color * 0.5, 0.5) * 0.8, wild * 0.55);
	c = mix(c, c * 0.35, use_masks * (1.0 - inside));
	// open-forest floors: everything you can't walk on is dense dark undergrowth
	float walk = mix(1.0, smoothstep(0.4, 0.6, texture(walk_mask, muv).r + wobble * 0.15) * inside, use_walk);
	vec3 under = mix(dark_color * 0.45, moss_color * 0.35, smoothstep(0.3, 0.7, m)) * (0.7 + 0.5 * d);
	c = mix(under, c, walk);
	tr *= walk;
	// beaten earth on the trails: smoother, browner, no moss
	vec3 earth = trail_color * (0.75 + 0.5 * n);
	c = mix(c, earth, tr * 0.85);
	c *= 0.82 + 0.32 * mix(d, 0.6, tr * 0.5);
	// muddy banks around the ponds
	c = mix(c, c * 0.4, bank * 0.8);
	float puddle = max(smoothstep(0.66, 0.74, 1.0 - n) * wet * (0.5 + tr), bank * 0.7);
	ALBEDO = mix(c, c * 0.45, puddle);
	ROUGHNESS = mix(0.92, 0.12, puddle);
	SPECULAR = mix(0.3, 0.7, puddle);
	NORMAL_MAP = texture(nrm, uv * 0.6).rgb;
	NORMAL_MAP_DEPTH = mix(0.55, 0.1, puddle) * (1.0 - tr * 0.5);
}
"""

const WALL_SHADER := """
shader_type spatial;
render_mode specular_schlick_ggx;
uniform vec3 stone : source_color;
uniform vec3 stone_dark : source_color;
uniform vec3 moss : source_color;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
uniform sampler2D detail : repeat_enable, filter_linear_mipmap;
varying vec3 wpos;
varying vec3 wnrm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
float tri(sampler2D t, vec3 p, vec3 w, float s) {
	return texture(t, p.zy * s).r * w.x + texture(t, p.xz * s).r * w.y + texture(t, p.xy * s).r * w.z;
}
void fragment() {
	vec3 w = pow(abs(wnrm), vec3(4.0));
	w /= (w.x + w.y + w.z);
	float n = tri(noise, wpos, w, 0.3);
	float d = tri(detail, wpos, w, 1.4);
	// big blocks: horizontal courses and offset joints
	float course = fract(wpos.y * 1.6);
	float joint = smoothstep(0.0, 0.06, course) * smoothstep(1.0, 0.94, course);
	float streak = texture(noise, vec2((wpos.x + wpos.z) * 2.0, wpos.y * 0.12)).r;
	vec3 c = mix(stone_dark, stone, smoothstep(0.25, 0.75, n));
	c *= (0.55 + 0.6 * d) * (0.6 + 0.4 * joint) * (0.75 + 0.35 * streak);
	float top = smoothstep(0.55, 0.9, wnrm.y);
	float damp = smoothstep(0.9, 0.0, wpos.y);
	c = mix(c, moss, clamp(top + damp * smoothstep(0.45, 0.8, n) * 0.8, 0.0, 1.0));
	ALBEDO = c;
	ROUGHNESS = mix(0.9, 0.35, damp * 0.7);
}
"""

const WATER_SHADER := """
shader_type spatial;
render_mode blend_mix, cull_back, specular_schlick_ggx, depth_draw_always;
uniform vec3 deep : source_color = vec3(0.02, 0.05, 0.05);
uniform vec3 sheen : source_color = vec3(0.05, 0.12, 0.12);
uniform sampler2D nrm : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D mask : filter_linear, repeat_disable;
uniform vec2 mask_size = vec2(1.0);
uniform float use_mask = 0.0;
varying vec3 wpos;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec2 uv = wpos.xz * 0.22;
	float m = mix(1.0, texture(mask, wpos.xz / mask_size).r, use_mask);
	float edge = smoothstep(0.45, 0.58, m);
	if (edge < 0.01) discard;
	vec3 a = texture(nrm, uv + TIME * vec2(0.021, 0.013)).rgb;
	vec3 b = texture(nrm, uv * 1.8 - TIME * vec2(0.015, 0.02)).rgb;
	NORMAL_MAP = normalize(mix(a, b, 0.5));
	NORMAL_MAP_DEPTH = 0.8;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = deep;
	ROUGHNESS = 0.03;
	METALLIC = 0.3;
	SPECULAR = 0.9;
	EMISSION = sheen * (0.25 + fres);
	ALPHA = mix(0.8, 0.97, fres) * edge;
}
"""

const MIST_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 color : source_color;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
varying vec3 wpos;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec2 uv = wpos.xz * 0.045;
	float a = texture(noise, uv + TIME * vec2(0.012, 0.007)).r;
	float b = texture(noise, uv * 2.1 - TIME * vec2(0.009, 0.013)).r;
	ALBEDO = color.rgb;
	ROUGHNESS = 1.0;
	ALPHA = smoothstep(0.35, 0.75, a * 0.6 + b * 0.5) * color.a;
}
"""

const SHAFT_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 color : source_color;
void fragment() {
	float edge = pow(abs(dot(NORMAL, VIEW)), 1.5);
	float fade = smoothstep(0.0, 0.35, UV.y) * smoothstep(1.0, 0.75, UV.y);
	float flicker = 0.85 + 0.15 * sin(TIME * 0.7 + UV.x * 6.28);
	ALBEDO = color.rgb * color.a * edge * fade * flicker;
}
"""


static func _textures() -> void:
	if _noise_tex:
		return
	_noise_tex = _noise(256, 0.012, 4)
	_detail_tex = _noise(256, 0.05, 5)
	_normal_tex = _noise(256, 0.04, 4)
	_normal_tex.as_normal_map = true
	_normal_tex.bump_strength = 6.0
	_soft_tex = GradientTexture2D.new()
	_soft_tex.fill = GradientTexture2D.FILL_RADIAL
	_soft_tex.fill_from = Vector2(0.5, 0.5)
	_soft_tex.fill_to = Vector2(1.0, 0.5)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	_soft_tex.gradient = g


static func _noise(size: int, freq: float, octaves: int) -> NoiseTexture2D:
	var fn := FastNoiseLite.new()
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.frequency = freq
	fn.fractal_octaves = octaves
	var t := NoiseTexture2D.new()
	t.width = size
	t.height = size
	t.seamless = true
	t.noise = fn
	t.generate_mipmaps = true
	return t


static func _shader(code: String) -> Shader:
	var s := Shader.new()
	s.code = code
	return s


static func ground_material(theme: Dictionary) -> ShaderMaterial:
	_textures()
	var m := ShaderMaterial.new()
	m.shader = _shader(GROUND_SHADER)
	var base: Color = theme["ground"]
	m.set_shader_parameter("base_color", base)
	m.set_shader_parameter("dark_color", base.darkened(0.55))
	m.set_shader_parameter("moss_color", theme.get("moss", Color(0.1, 0.15, 0.06)))
	m.set_shader_parameter("moss_amount", theme.get("ferns", 0.3) + 0.2)
	m.set_shader_parameter("wet", theme.get("wet", 0.5))
	m.set_shader_parameter("noise", _noise_tex)
	m.set_shader_parameter("detail", _detail_tex)
	m.set_shader_parameter("nrm", _normal_tex)
	return m


static func wall_material(theme: Dictionary) -> ShaderMaterial:
	_textures()
	var m := ShaderMaterial.new()
	m.shader = _shader(WALL_SHADER)
	var c: Color = theme["wall"]
	m.set_shader_parameter("stone", c)
	m.set_shader_parameter("stone_dark", c.darkened(0.6))
	m.set_shader_parameter("moss", theme.get("moss", Color(0.1, 0.15, 0.06)))
	m.set_shader_parameter("noise", _noise_tex)
	m.set_shader_parameter("detail", _detail_tex)
	return m


static func water_material(mask: Texture2D = null, mask_size := Vector2.ONE) -> ShaderMaterial:
	_textures()
	var m := ShaderMaterial.new()
	m.shader = _shader(WATER_SHADER)
	m.set_shader_parameter("nrm", _normal_tex)
	if mask:
		m.set_shader_parameter("mask", mask)
		m.set_shader_parameter("mask_size", mask_size)
		m.set_shader_parameter("use_mask", 1.0)
	return m


## Paths and pond banks painted by forest.gd on the ground.
static func set_ground_masks(m: ShaderMaterial, trail: Texture2D, water: Texture2D, size: Vector2, theme: Dictionary, walk: Texture2D = null) -> void:
	if walk:
		m.set_shader_parameter("walk_mask", walk)
		m.set_shader_parameter("use_walk", 1.0)
	m.set_shader_parameter("trail_mask", trail)
	m.set_shader_parameter("water_mask", water)
	m.set_shader_parameter("mask_size", size)
	m.set_shader_parameter("use_masks", 1.0)
	var g: Color = theme["ground"]
	m.set_shader_parameter("trail_color", g.lerp(Color(0.2, 0.13, 0.07), 0.5))


## Big flat sheets of mist a little above the ground, over the whole floor.
static func add_mist(parent: Node3D, area: Vector2, color: Color) -> void:
	if color.a <= 0.0:
		return
	_textures()
	var m := ShaderMaterial.new()
	m.shader = _shader(MIST_SHADER)
	m.set_shader_parameter("color", color)
	m.set_shader_parameter("noise", _noise_tex)
	var plane := PlaneMesh.new()
	plane.size = area + Vector2(8, 8)
	for h in [0.25, 0.7]:
		var mi := FX.mesh_instance(plane, m, Vector3(area.x * 0.5, h, area.y * 0.5))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)


## Moonlight falling through gaps in the canopy, with dust floating in it.
static func add_light_shafts(parent: Node3D, spots: Array, color: Color) -> void:
	_textures()
	var m := ShaderMaterial.new()
	m.shader = _shader(SHAFT_SHADER)
	m.set_shader_parameter("color", color)
	for p in spots:
		var cyl := CylinderMesh.new()
		cyl.radial_segments = 16
		cyl.top_radius = 0.5
		cyl.bottom_radius = 1.3
		cyl.height = 9.0
		cyl.cap_top = false
		cyl.cap_bottom = false
		var mi := FX.mesh_instance(cyl, m, p + Vector3(0.9, 4.3, 0.6))
		mi.rotation = Vector3(0.2, 0, -0.2)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)
		var dust := motes(Color(color.r, color.g, color.b, 0.7), "dust")
		dust.emission_box_extents = Vector3(0.9, 1.8, 0.9)
		dust.amount = 10
		dust.position = p + Vector3(0.3, 1.8, 0.2)
		parent.add_child(dust)
		# the ground it touches is lit a little
		var lamp := OmniLight3D.new()
		lamp.light_color = color
		lamp.light_energy = 0.6
		lamp.omni_range = 3.0
		lamp.shadow_enabled = false
		lamp.position = p + Vector3(0, 1.5, 0)
		parent.add_child(lamp)


## Floating particles: "spores", "fireflies", "insects", "pollen", "embers" or "dust".
static func motes(color: Color, kind: String) -> CPUParticles3D:
	_textures()
	var p := CPUParticles3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.06, 0.06)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _soft_tex
	quad.material = m
	p.mesh = quad
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(9, 1.2, 9)
	p.gravity = Vector3.ZERO
	p.direction = Vector3(0, 1, 0)
	p.spread = 180.0
	p.amount = 40
	p.lifetime = 6.0
	p.preprocess = 6.0
	p.initial_velocity_min = 0.05
	p.initial_velocity_max = 0.25
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.6
	match kind:
		"fireflies":
			p.amount = 28
			p.scale_amount_max = 2.2
			p.orbit_velocity_min = -0.05
			p.orbit_velocity_max = 0.05
		"embers":
			p.gravity = Vector3(0, 0.25, 0)
			p.scale_amount_max = 1.3
		"pollen":
			p.amount = 50
			p.gravity = Vector3(0.05, -0.02, 0.03)
		"insects":
			p.amount = 30
			p.initial_velocity_max = 0.8
			p.emission_box_extents = Vector3(9, 0.6, 9)
		"dust":
			p.amount = 12
			p.gravity = Vector3(0, -0.03, 0)
			p.scale_amount_max = 1.0
	var g := Gradient.new()
	g.set_color(0, Color(color.r, color.g, color.b, 0.0))
	g.set_color(1, Color(color.r, color.g, color.b, 0.0))
	g.add_point(0.2, color)
	g.add_point(0.5, Color(color.r, color.g, color.b, color.a * (0.25 if kind == "fireflies" else 0.8)))
	g.add_point(0.75, color)
	p.color_ramp = g
	return p
