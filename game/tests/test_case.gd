extends RefCounted
## Base of every test script. A method named `test_*` is one test; it fails
## if it records a failure here or raises a script error.

var failures: PackedStringArray = []


func check(condition: bool, what: String) -> void:
	if not condition:
		failures.append(what)


func check_equal(actual: Variant, expected: Variant, what: String) -> void:
	if actual != expected:
		failures.append("%s: expected %s, got %s" % [what, expected, actual])
