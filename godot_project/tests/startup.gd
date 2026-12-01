extends SceneTree

# CI checks startup only. Gameplay is checked manually by the project owner.
func _init():
	call_deferred("run")

func run():
	var scene = load("res://Main.tscn")
	if scene == null:
		fail("Main scene could not be loaded")
		return
	var game = scene.instance()
	if game == null:
		fail("Main scene could not be instantiated")
		return
	get_root().add_child(game)
	yield(create_timer(0.25), "timeout")
	if not is_instance_valid(game) or game.camera == null or game.ui == null or game.font == null:
		fail("Game did not finish initialization")
		return
	print("STARTUP OK")
	quit(0)

func fail(message):
	printerr("STARTUP FAILED: " + message)
	quit(1)
