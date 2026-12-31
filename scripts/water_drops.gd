class_name WaterDrops
extends Control
## Drops of water on the screen after a splash. They slide down and fade away.
## Most are near the edges, so the road stays visible.

const DROPS := 26
const LASTS := 1.8

var _left: float = 0.0
var _drops: Array[Vector3] = [] # x and y from 0 to 1, and the size


func _ready() -> void:
	set_process(false)


func splash() -> void:
	_drops.clear()
	for i in DROPS:
		var side := randf_range(0.0, 0.3)
		_drops.append(Vector3(side if i % 2 == 0 else 1.0 - side, randf(), randf_range(9.0, 34.0)))
	_left = LASTS
	set_process(true)
	queue_redraw()


func clear() -> void:
	_left = 0.0
	_drops.clear()
	set_process(false)
	queue_redraw()


func _process(delta: float) -> void:
	_left -= delta
	if _left <= 0.0:
		clear()
	queue_redraw()


func _draw() -> void:
	var fade := clampf(_left / LASTS, 0.0, 1.0)
	for drop in _drops:
		var at := Vector2(drop.x, drop.y) * size + Vector2(0, (1.0 - fade) * drop.z * 4.0)
		draw_circle(at, drop.z, Color(0.8, 0.94, 1.0, 0.42 * fade))
		draw_arc(at, drop.z, 0.0, TAU, 24, Color(1, 1, 1, 0.75 * fade), 2.0, true)
		draw_circle(at + Vector2(-0.3, -0.35) * drop.z, drop.z * 0.2, Color(1, 1, 1, 0.85 * fade))
