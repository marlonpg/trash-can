extends CanvasLayer
## Full-screen horror overlay drawn above the 3D world but below the HUD:
## heavy vignette, film grain, red "danger" pulse at low HP, and fade-from-black.

const SHADER := """
shader_type canvas_item;

uniform float vignette = 0.9;
uniform float danger = 0.0;      // 0..1, low-HP red pulse
uniform float fade = 0.0;        // 0..1, black screen fade
uniform float grain = 0.05;
uniform float hurt = 0.0;       // 0..1, red flash when hit

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = UV - 0.5;
	uv.x *= 1.5;
	float d = length(uv);
	float v = smoothstep(0.32, 0.95, d) * vignette;
	float pulse = danger * (0.55 + 0.45 * sin(TIME * 5.0));
	vec3 col = mix(vec3(0.0), vec3(0.45, 0.0, 0.0), clamp(pulse * smoothstep(0.2, 0.8, d) * 1.6, 0.0, 1.0));
	float a = clamp(v + pulse * smoothstep(0.25, 0.9, d) * 0.6, 0.0, 1.0);
	float h = hurt * smoothstep(0.15, 0.75, d);
	col = mix(col, vec3(0.55, 0.0, 0.0), clamp(h * 1.5, 0.0, 1.0));
	a = clamp(a + h * 0.7, 0.0, 1.0);
	float n = (hash(UV * 731.0 + fract(TIME * 13.7)) - 0.5) * grain;
	a = clamp(a + n, 0.0, 1.0);
	a = mix(a, 1.0, fade);
	col = mix(col, vec3(0.0), fade);
	COLOR = vec4(col, a);
}
"""

var _rect: ColorRect
var _mat: ShaderMaterial


func _ready() -> void:
	layer = 0
	_rect = ColorRect.new()
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_rect.material = _mat
	add_child(_rect)


## 0 = healthy, 1 = about to die.
func set_danger(v: float) -> void:
	_mat.set_shader_parameter("danger", clampf(v, 0.0, 1.0))


## Quick red flash at the screen edges when the hero gets hit.
func hurt_flash(strength := 0.6) -> void:
	var tw := create_tween()
	tw.tween_method(func(v): _mat.set_shader_parameter("hurt", v), strength, 0.0, 0.35).set_ease(Tween.EASE_OUT)


func fade_in(duration := 1.6) -> void:
	_mat.set_shader_parameter("fade", 1.0)
	var tw := create_tween()
	tw.tween_method(func(v): _mat.set_shader_parameter("fade", v), 1.0, 0.0, duration).set_ease(Tween.EASE_IN)
