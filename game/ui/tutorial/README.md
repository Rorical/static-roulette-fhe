# Offline tutorial

## Lobby

Call `TutorialRoom.has_resume()` when the lobby opens and whenever the tutorial
returns. Show **Resume drill** if it returns true and **Start drill** otherwise.
Connect either button to `_on_tutorial_pressed`. In this example, `scene_host`
is an active parent outside the suspended lobby. The lobby supplies
`suspend_lobby()`, `show_lobby()`, and `update_tutorial_button()`.

```gdscript
func _on_tutorial_pressed() -> void:
    suspend_lobby()
    TutorialRoom.open(scene_host, _on_tutorial_exit)

func _on_tutorial_exit(completed: bool) -> void:
    show_lobby()
    update_tutorial_button(TutorialRoom.has_resume())
```

The room removes itself. The callback receives `false` on Save & leave and
`true` when the player returns from the result page. A saved lesson resumes
from the start of its demonstration. A result page also resumes if the app
closed before the player dismissed it. After dismissal, the next drill starts
at the first lesson.

## Shared game desk

In `res://desk/desk.tscn`, add an instance of
`res://props/manual/field_manual.tscn` as a direct child of the root `Desk`.
Keep its instance name `FieldManual`. In
`res://room/monitoring_room.tscn`, the resulting node path from the room root is
`World/Viewport/Desk/FieldManual`. Every mode that uses the shared Desk scene
gets the prop. No director callback or wallet is required. The tutorial installs
its own instance if the shared desk has none.

Run the tutorial directly with
`godot --path game res://ui/tutorial/tutorial_room.tscn`.
Run the Godot rules and tutorial tests with
`godot --headless --path game --script res://tests/run_tests.gd`.
