class_name PowerBar
extends Control
## The throw-power gauge, bottom center of the board HUD (W3c artboard).
## Owns only its own drawing; the HUD sets the value through set_power().
## The candy stripe colors live here as scene-editable exports (rework S9)
## instead of hard coded draws.

@export_group("Power bar style")
## Tray behind the stripes.
@export var tray_color: Color = Color(0.08, 0.06, 0.16, 0.85)
## Alternating candy stripes.
@export var stripe_a: Color = Color("4deeea")
@export var stripe_b: Color = Color("ff6fb5")
## Stripe width and side padding in pixels.
@export var stripe_width: float = 14.0
@export var padding: float = 3.0
## Frame stroke.
@export var frame_color: Color = Color(1, 1, 1, 0.9)
@export var frame_width: float = 2.0

var power := 0.0


func set_power(value: float) -> void:
	power = clampf(value, 0.0, 100.0)
	queue_redraw()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect, tray_color)
	var frac := power / 100.0
	if frac > 0.0:
		var x := padding
		var right := padding + (size.x - padding * 2.0) * frac
		var flip := false
		while x < right:
			var w := minf(stripe_width, right - x)
			var col := stripe_a if flip else stripe_b
			draw_rect(Rect2(Vector2(x, padding), Vector2(w, size.y - padding * 2.0)), col)
			x += w
			flip = not flip
	draw_rect(rect, frame_color, false, frame_width)
