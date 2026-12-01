extends SceneTree

var game
var trace = File.new()

func _init():
	var dir = Directory.new()
	if dir.file_exists("res://tests/qa-save.json"):
		dir.remove("res://tests/qa-save.json")
	trace.open("res://qa-result.txt", File.WRITE)
	mark("QA: initialized")
	call_deferred("run")

func mark(message):
	trace.store_line(message)
	trace.flush()

func check(condition, message):
	if not condition:
		mark("FAIL: " + message)
		trace.close()
		quit(1)
		return false
	mark("PASS: " + message)
	return true

func run():
	mark("Loading main script")
	game = load("res://scripts/main.gd").new()
	mark("Adding scene")
	get_root().add_child(game)
	mark("Scene ready")
	game.set_process(false)
	check(game.quest == 0, "fresh quest state")
	game.player = game.GUILD
	game._interact()
	check(game.modal and game.choices.get_child_count() == 1, "guild interaction")
	game._accept_quest()
	check(game.quest == 1 and not game.modal, "accept quest")
	game.player = game.DUNGEON
	game._interact()
	game._answer(0)
	check(game.question_index == 0 and game.coins == 0, "wrong answer does not reward")
	game._answer(1)
	game._answer(2)
	game._answer(1)
	check(game.quest == 2 and game.coins == 40 and game.xp == 30, "complete dungeon once")
	game._close_panel()
	game._interact()
	check(game.panel_title.text == "До следующего дня" and game.coins == 40, "daily reward lock")
	game._close_panel()
	game.player = game.FORGE
	game._interact()
	game._upgrade()
	check(game.weapon == 2 and game.coins == 15, "upgrade charges currency")
	game._upgrade()
	check(game.weapon == 2 and game.coins == 15, "insufficient currency guarded")
	game.player = game.NEXT_GUILD
	game._interact()
	check(game.quest == 3, "recommendation unlocks next guild")
	game.quest = 0
	game.coins = 0
	game._load_progress()
	check(game.quest == 3 and game.coins == 15 and game.weapon == 2, "save and reload progression")
	game._close_panel()
	game.player = game.enemies[0].pos + Vector2(30, 0)
	game.weapon = 3
	game.cooldown = 0
	game._attack()
	check(not game.enemies[0].alive and game.xp == 40 and game.coins == 20, "enemy combat and rewards")
	game.enemies[0].alive = true
	game.enemies[0].hp = 3
	game.player = Vector2(720, 660)
	game.quest = 0
	game.coins = 0
	game.xp = 0
	game.weapon = 1
	game.attack_time = 0
	game._refresh_ui()
	game.toast_time = 0
	game.toast_label.hide()
	game._update_hint()
	game.camera.position = game.player
	check(not game._can_stand(Vector2(400, 300)), "building collision")
	check(game._can_stand(game.player), "spawn is walkable")
	game.update()
	yield(self, "idle_frame")
	yield(self, "idle_frame")
	var image = get_root().get_texture().get_data()
	image.flip_y()
	image.save_png("res://preview.png")
	game.player = game.GUILD
	game._interact()
	yield(self, "idle_frame")
	yield(self, "idle_frame")
	image = get_root().get_texture().get_data()
	image.flip_y()
	image.save_png("res://preview-dialog.png")
	var dir = Directory.new()
	dir.remove("res://tests/qa-save.json")
	mark("QA COMPLETE")
	trace.close()
	quit()
