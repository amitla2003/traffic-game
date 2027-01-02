class_name KnockAway
## Sends something tumbling off the road and removes it.


static func send(node: Node3D, side: int) -> void:
	var tween := node.create_tween().set_parallel()
	tween.tween_property(node, "position:x", node.position.x + side * 9.0, 0.8)
	tween.tween_property(node, "position:z", node.position.z - 9.0, 0.8)
	tween.tween_property(node, "position:y", 3.2, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(node, "position:y", -1.5, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN).set_delay(0.4)
	tween.tween_property(node, "rotation", node.rotation + Vector3(3.0, side * -4.0, side * -5.0), 0.8)
	tween.chain().tween_callback(node.queue_free)
