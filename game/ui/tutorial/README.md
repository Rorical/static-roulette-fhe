# Offline tutorial

Call `TutorialRoom.open(host, return_to_lobby)` from the lobby's practice option.
Use an active scene host and suspend the lobby's input before opening. The callback
receives `completed: bool`. Restore the lobby there. The tutorial frees itself on exit.
Opening again resumes the saved instruction. A completed exercise starts over.

Instance `res://props/manual/field_manual.tscn` as a child of the shared desk to
make the reference available in each mode that uses it. The scene opens its own
page layer and needs no duel or wallet. The practice room installs it when the
shared desk has no manual.

Run the tutorial directly with
`godot --path game res://ui/tutorial/tutorial_room.tscn`.
Run the Godot rules and tutorial tests with
`godot --headless --path game --script res://tests/run_tests.gd`.
