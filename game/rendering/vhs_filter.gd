extends ColorRect
## The tape look over the whole screen. `disturb` makes the tape mistrack for
## a moment, as if the signal itself had been hit.

var _tween: Tween


func disturb(strength: float, seconds: float) -> void:
	if _tween != null:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_method(_set_disturbance, strength, 0.0, seconds).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)


func reset_disturbance() -> void:
	if _tween:
		_tween.kill()
	_set_disturbance(0.0)


func _set_disturbance(value: float) -> void:
	(material as ShaderMaterial).set_shader_parameter(&"disturbance", value)
