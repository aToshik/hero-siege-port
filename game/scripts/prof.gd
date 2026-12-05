class_name Prof
extends RefCounted
## Простой профайлер: суммирует микросекунды по меткам.
static var acc := {}
static var t0 := {}
static var on := false

static func begin(k: String) -> void:
	if on:
		t0[k] = Time.get_ticks_usec()

static func end(k: String) -> void:
	if on and t0.has(k):
		acc[k] = acc.get(k, 0) + Time.get_ticks_usec() - t0[k]
