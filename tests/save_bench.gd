extends Node
## Micro-benchmark of Save.save_now() and checkpoint/award calls (isolated profile only).
func _ready() -> void:
	call_deferred("_run")

func _time_ms(callable: Callable, n: int = 10) -> float:
	var t0 := Time.get_ticks_usec()
	for i in n:
		callable.call(i)
	return float(Time.get_ticks_usec() - t0) / 1000.0 / float(n)

func _run() -> void:
	await get_tree().process_frame
	Save.reset_profile()
	Save.save_now()
	var a := _time_ms(func(i): Save.data["coins"] = 100 + i; Save.save_now(), 12)
	var b := _time_ms(func(i): Save.add_coins(1, "bench"), 12)
	var c := _time_ms(func(i): Save.set_checkpoint(0, "chase", "", "start"), 12)
	var d := _time_ms(func(i):
		Game.run_awarded = {}
		Game.on_safepad("exit", 0)
	, 8)
	var e := _time_ms(func(i):
		Game.run_awarded = {}
		Game.on_safepad("mid", 0)
	, 8)
	print("SAVE_BENCH ms: save_now=%.2f add_coins=%.2f set_checkpoint=%.2f on_safepad_exit=%.2f on_safepad_mid=%.2f" % [a, b, c, d, e])
	# write size
	var p := ProjectSettings.globalize_path("user://profile.json")
	print("SAVE_BENCH profile_bytes=", FileAccess.get_file_as_bytes(p).size())
	Save.reset_profile()
	get_tree().quit(0)
