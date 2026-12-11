class_name CssWindow
## Layout thresholds and touch targets are written in CSS pixels. With HiDPI rendering the
## window reports device pixels, so divide by the device pixel ratio before comparing.


static func size(window: Window) -> Vector2:
	return Vector2(window.size) / maxf(DisplayServer.screen_get_scale(), 1.0)
