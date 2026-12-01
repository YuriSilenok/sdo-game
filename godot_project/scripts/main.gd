extends Node2D

# Godot 3.6 / GLES2. All prototype art is drawn locally, without textures.
const WORLD = Vector2(1920, 1280)
const SAVE_PATH = "user://trail_save.json"
const GUILD = Vector2(480, 410)
const FORGE = Vector2(430, 850)
const CAMPFIRE = Vector2(720, 720)
const DUNGEON = Vector2(1510, 380)
const NEXT_GUILD = Vector2(1520, 1020)
const SPEED = 185.0
const QUESTIONS = [
	{"text": "Какое значение получит x?\n\nx = 2 + 3 * 4", "answers": ["20", "14", "24"], "correct": 1, "hint": "Умножение выполняется раньше сложения."},
	{"text": "Какой тип данных хранит\nзначения true и false?", "answers": ["Число", "Строка", "Логический тип"], "correct": 2, "hint": "Такие значения описывают истину и ложь."},
	{"text": "Что делает условие if?", "answers": ["Повторяет действие бесконечно", "Выполняет код, если условие истинно", "Всегда завершает программу"], "correct": 1, "hint": "Условие позволяет программе выбирать действие."}
]

var player = Vector2(720, 660)
var facing = Vector2.DOWN
var walking = false
var anim_time = 0.0
var camera
var ui
var panel
var panel_title
var panel_text
var choices
var footer
var status_label
var quest_label
var hint_label
var toast_label
var toast_time = 0.0
var modal = false
var quest = 0 # 0: available, 1: accepted, 2: complete, 3: recommendation delivered
var coins = 0
var xp = 0
var weapon = 1
var hp = 100
var last_completed = ""
var question_index = 0
var cooldown = 0.0
var hurt_cooldown = 0.0
var attack_time = 0.0
var enemies = []
var obstacles = []
var trees = []
var stones = []
var font
var small_font
var large_font

func _ready():
	VisualServer.set_default_clear_color(Color("192b2b"))
	font = make_font(17)
	small_font = make_font(14)
	large_font = make_font(27)
	_setup_inputs()
	_load_progress()
	_build_world()
	camera = Camera2D.new()
	camera.current = true
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = int(WORLD.x)
	camera.limit_bottom = int(WORLD.y)
	camera.position = player
	add_child(camera)
	_build_ui()
	_refresh_ui()
	show_toast("Добро пожаловать в Вересковую долину. Найди гильдию Искателей.")
	get_tree().connect("screen_resized", self, "_layout_ui")

func make_font(size):
	var f = DynamicFont.new()
	f.font_data = load("res://assets/ui_font.ttf")
	f.size = size
	f.use_filter = true
	return f

func _setup_inputs():
	var bindings = {"walk_up": [KEY_W, KEY_UP], "walk_down": [KEY_S, KEY_DOWN], "walk_left": [KEY_A, KEY_LEFT], "walk_right": [KEY_D, KEY_RIGHT], "interact": [KEY_E], "attack": [KEY_SPACE], "close_panel": [KEY_ESCAPE]}
	for action in bindings:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for key in bindings[action]:
			var event = InputEventKey.new()
			event.scancode = key
			InputMap.action_add_event(action, event)

func _build_world():
	# Buildings share collision rectangles with the visual map.
	obstacles = [Rect2(350, 240, 260, 145), Rect2(320, 700, 220, 125), Rect2(1400, 895, 250, 100), Rect2(1430, 220, 160, 130), Rect2(980, 710, 210, 230)]
	var rng = RandomNumberGenerator.new()
	rng.seed = 72613
	for _i in range(160):
		var p = Vector2(rng.randf_range(45, 1875), rng.randf_range(65, 1220))
		if _clear_for_tree(p):
			trees.append(p)
			obstacles.append(Rect2(p.x - 12, p.y - 7, 24, 20))
	for _i in range(95):
		stones.append(Vector2(rng.randf_range(35, 1880), rng.randf_range(45, 1240)))
	for p in [Vector2(1030, 450), Vector2(1210, 550), Vector2(1340, 690), Vector2(870, 890)]:
		enemies.append({"pos": p, "home": p, "hp": 3, "alive": true, "timer": 0.0})

func _clear_for_tree(p):
	if p.distance_to(player) < 140:
		return false
	for target in [GUILD, FORGE, DUNGEON, NEXT_GUILD]:
		if p.distance_to(target) < 210:
			return false
	if abs(p.y - 530) < 85 or abs(p.x - 720) < 80 or abs(p.y - 1040) < 55:
		return false
	for rect in obstacles:
		if rect.grow(40).has_point(p):
			return false
	return true

func _process(delta):
	anim_time += delta
	cooldown = max(0, cooldown - delta)
	hurt_cooldown = max(0, hurt_cooldown - delta)
	attack_time = max(0, attack_time - delta)
	toast_time = max(0, toast_time - delta)
	toast_label.visible = toast_time > 0
	if not modal:
		var direction = Vector2(Input.get_action_strength("walk_right") - Input.get_action_strength("walk_left"), Input.get_action_strength("walk_down") - Input.get_action_strength("walk_up")).normalized()
		walking = direction.length() > 0
		if walking:
			facing = direction
			_move(direction * SPEED * delta)
		if Input.is_action_just_pressed("interact"):
			_interact()
		if Input.is_action_just_pressed("attack"):
			_attack()
		_update_enemies(delta)
	else:
		walking = false
	if Input.is_action_just_pressed("close_panel") and modal:
		_close_panel()
	camera.position = player.round()
	_update_hint()
	update()

func _move(movement):
	var next = player + Vector2(movement.x, 0)
	if _can_stand(next):
		player.x = next.x
	next = player + Vector2(0, movement.y)
	if _can_stand(next):
		player.y = next.y

func _can_stand(p):
	if p.x < 25 or p.y < 115 or p.x > WORLD.x - 25 or p.y > WORLD.y - 25:
		return false
	for rect in obstacles:
		if rect.grow(10).has_point(p):
			return false
	return true

func _update_enemies(delta):
	for enemy in enemies:
		if not enemy.alive:
			continue
		enemy.timer += delta
		var distance = enemy.pos.distance_to(player)
		if distance < 190 and distance > 29:
			var next = enemy.pos + enemy.pos.direction_to(player) * 55 * delta
			if _can_stand(next):
				enemy.pos = next
		elif distance > 230:
			enemy.pos = enemy.pos.move_toward(enemy.home, delta * 35)
		if distance < 36 and hurt_cooldown <= 0:
			hp -= 12
			hurt_cooldown = 1.0
			if hp <= 0:
				hp = 100
				player = Vector2(720, 660)
				show_toast("Ты вернулся к костру. Прогресс и монеты сохранены.")
			_refresh_ui()

func _attack():
	if cooldown > 0:
		return
	cooldown = 0.4
	attack_time = 0.18
	for enemy in enemies:
		if enemy.alive and enemy.pos.distance_to(player) < 85:
			enemy.hp -= weapon
			if enemy.hp <= 0:
				enemy.alive = false
				xp += 10
				coins += 5
				_save_progress()
				show_toast("Лесной слизень побеждён · +10 опыта · +5 монет")
	_refresh_ui()

func _nearest():
	var targets = [["guild", GUILD], ["forge", FORGE], ["campfire", CAMPFIRE], ["dungeon", DUNGEON], ["next", NEXT_GUILD]]
	for target in targets:
		if player.distance_to(target[1]) < 100:
			return target[0]
	return ""

func _update_hint():
	var labels = {"guild": "E  ·  Доска гильдии Искателей", "forge": "E  ·  Мастерская кузнеца", "campfire": "E  ·  Отдохнуть у костра и восстановить здоровье", "dungeon": "E  ·  Войти в Зал первых знаний", "next": "E  ·  Гильдия Хранителей"}
	hint_label.text = labels.get(_nearest(), "WASD / стрелки — идти    ·    ПРОБЕЛ — удар")

func _interact():
	match _nearest():
		"campfire":
			hp = 100
			_refresh_ui()
			show_toast("Ты отдохнул у костра. Здоровье полностью восстановлено.")
		"guild":
			_open_panel("ГИЛЬДИЯ ИСКАТЕЛЕЙ", "Первый шаг", "Здесь начинается твой путь в программировании.\n\nПройди Зал первых знаний на северо-востоке: три вопроса об операциях, типах данных и условиях.\n\nНаграда: 40 монет, 30 опыта и рекомендация в гильдию Хранителей.")
			if quest == 0:
				_add_choice("Принять задание", "_accept_quest")
			elif quest == 1:
				_add_choice("Продолжить путь к подземелью", "_close_panel")
			else:
				panel_text.text = "Ты справился с первым испытанием!\n\nХранители ждут тебя на юго-востоке долины. Покажи им нашу рекомендацию."
				_add_choice("Отправиться к Хранителям", "_close_panel")
		"forge":
			_open_panel("МАСТЕРСКАЯ", "Сталь и знания", "Улучшенное оружие наносит больше урона лесным слизням.\n\nУровень оружия: %d / 3\nМонеты: %d\nСтоимость улучшения: 25 монет\n\nДля лечения подойди к костру и нажми E." % [weapon, coins])
			if weapon < 3:
				_add_choice("Улучшить оружие · 25 монет", "_upgrade", [], coins < 25)
			_add_choice("Вернуться в долину", "_close_panel")
		"dungeon":
			if quest == 0:
				_open_panel("ПОДЗЕМЕЛЬЕ", "Зал первых знаний", "Чтобы войти, получи задание у гильдии Искателей на западе долины.")
				_add_choice("Понятно", "_close_panel")
			elif last_completed == _today():
				_open_panel("ИСПЫТАНИЕ ЗАВЕРШЕНО", "До следующего дня", "Ты уже получил награду за это подземелье сегодня.\n\nСледующее прохождение откроется после смены даты на этом компьютере. В сетевой версии время будет проверять сервер.")
				_add_choice("Вернуться в долину", "_close_panel")
			else:
				question_index = 0
				_show_question()
		"next":
			if quest >= 2:
				quest = 3
				_save_progress()
				_refresh_ui()
				_open_panel("ГИЛЬДИЯ ХРАНИТЕЛЕЙ", "Путь продолжается", "Рекомендация принята. Добро пожаловать!\n\nТы освоил первый учебный маршрут. Следующая глава будет посвящена переменным и циклам.\n\nЭто конец первой версии прототипа. Можно продолжить исследование долины и улучшить оружие.")
			else:
				_open_panel("ГИЛЬДИЯ ХРАНИТЕЛЕЙ", "Нужна рекомендация", "Наш курс продолжает обучение Искателей.\n\nСначала пройди их испытание в Зале первых знаний, чтобы получить рекомендацию.")
			_add_choice("Вернуться в долину", "_close_panel")

func _accept_quest():
	quest = 1
	_save_progress()
	_refresh_ui()
	_close_panel()
	show_toast("Задание принято. Следуй по дороге на восток к светящимся вратам.")

func _upgrade():
	if coins >= 25 and weapon < 3:
		coins -= 25
		weapon += 1
		_save_progress()
		_refresh_ui()
		_close_panel()
		show_toast("Оружие улучшено до уровня %d!" % weapon)

func _show_question():
	var q = QUESTIONS[question_index]
	_open_panel("ЗАЛ ПЕРВЫХ ЗНАНИЙ · %d / 3" % (question_index + 1), "Испытание Искателей", q.text)
	for i in range(q.answers.size()):
		_add_choice(q.answers[i], "_answer", [i])
	footer.text = "Ошибки помогают учиться. Неверный ответ можно исправить."

func _answer(index):
	var q = QUESTIONS[question_index]
	if index != q.correct:
		footer.text = "Попробуй ещё: " + q.hint
		footer.add_color_override("font_color", Color("edc178"))
		return
	question_index += 1
	if question_index < QUESTIONS.size():
		_show_question()
	else:
		coins += 40
		xp += 30
		quest = max(quest, 2)
		last_completed = _today()
		_save_progress()
		_refresh_ui()
		_open_panel("ПОДЗЕМЕЛЬЕ ПРОЙДЕНО", "Знание — твоя сила", "Все три ответа верны.\n\n+40 монет     +30 опыта\nПолучена рекомендация Искателей.\n\nСледующая остановка — гильдия Хранителей на юго-востоке. Или загляни в мастерскую и улучши оружие.")
		_add_choice("Забрать награду и выйти", "_close_panel")

func _today():
	var d = OS.get_date()
	return "%04d-%02d-%02d" % [d.year, d.month, d.day]

func _save_progress():
	var file = File.new()
	if file.open(_progress_path(), File.WRITE) == OK:
		file.store_string(to_json({"quest": quest, "coins": coins, "xp": xp, "weapon": weapon, "last_completed": last_completed}))
		file.close()
	else:
		show_toast("Не удалось сохранить прогресс: проверь права доступа.")

func _progress_path():
	return "res://tests/qa-save.json" if OS.get_cmdline_args().has("--qa") else SAVE_PATH

func _load_progress():
	var file = File.new()
	if not file.file_exists(_progress_path()) or file.open(_progress_path(), File.READ) != OK:
		return
	var result = JSON.parse(file.get_as_text())
	file.close()
	if result.error != OK or typeof(result.result) != TYPE_DICTIONARY:
		return
	var data = result.result
	quest = int(clamp(int(data.get("quest", 0)), 0, 3))
	coins = max(0, int(data.get("coins", 0)))
	xp = max(0, int(data.get("xp", 0)))
	weapon = int(clamp(int(data.get("weapon", 1)), 1, 3))
	last_completed = str(data.get("last_completed", ""))

func _style(bg, border = Color("52634f"), radius = 8):
	var style = StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.content_margin_left = 18
	style.content_margin_right = 18
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	return style

func _label(text, pos, size, selected_font = null):
	var label = Label.new()
	label.text = text
	label.rect_position = pos
	label.rect_size = size
	label.add_font_override("font", font if selected_font == null else selected_font)
	label.add_color_override("font_color", Color("eee7ce"))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _build_ui():
	var layer = CanvasLayer.new()
	add_child(layer)
	ui = Control.new()
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui)
	var top = Panel.new()
	top.name = "Top"
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_stylebox_override("panel", _style(Color("152a2b")))
	ui.add_child(top)
	top.add_child(_label("ТРОПА ЗНАНИЙ", Vector2(22, 10), Vector2(300, 30), large_font))
	top.add_child(_label("ВЕРЕСКОВАЯ ДОЛИНА  /  ГЛАВА I", Vector2(23, 47), Vector2(350, 24), small_font))
	status_label = _label("", Vector2(470, 21), Vector2(620, 35))
	top.add_child(status_label)
	var journal = Panel.new()
	journal.name = "Journal"
	journal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	journal.rect_position = Vector2(20, 100)
	journal.rect_size = Vector2(320, 170)
	journal.add_stylebox_override("panel", _style(Color(0.06, 0.13, 0.14, 0.94)))
	ui.add_child(journal)
	journal.add_child(_label("УЧЕБНЫЙ МАРШРУТ", Vector2(18, 12), Vector2(285, 25), small_font))
	quest_label = _label("", Vector2(18, 46), Vector2(285, 115))
	quest_label.autowrap = true
	journal.add_child(quest_label)
	hint_label = _label("", Vector2.ZERO, Vector2(800, 35))
	hint_label.align = Label.ALIGN_CENTER
	ui.add_child(hint_label)
	toast_label = _label("", Vector2.ZERO, Vector2(850, 55))
	toast_label.align = Label.ALIGN_CENTER
	toast_label.autowrap = true
	toast_label.add_color_override("font_color", Color("f6d991"))
	ui.add_child(toast_label)
	var shade = ColorRect.new()
	shade.name = "Shade"
	shade.color = Color(0.025, 0.06, 0.075, 0.8)
	shade.visible = false
	ui.add_child(shade)
	panel = Panel.new()
	panel.name = "Dialog"
	panel.rect_size = Vector2(640, 560)
	panel.add_stylebox_override("panel", _style(Color("192f32"), Color("b89959"), 12))
	panel.visible = false
	ui.add_child(panel)
	var tag = _label("", Vector2(30, 25), Vector2(570, 28), small_font)
	tag.name = "Tag"
	tag.add_color_override("font_color", Color("dec184"))
	panel.add_child(tag)
	panel_title = _label("", Vector2(30, 59), Vector2(580, 40), large_font)
	panel.add_child(panel_title)
	panel_text = _label("", Vector2(30, 116), Vector2(580, 214))
	panel_text.autowrap = true
	panel.add_child(panel_text)
	choices = VBoxContainer.new()
	choices.rect_position = Vector2(30, 337)
	choices.rect_size = Vector2(580, 150)
	choices.add_constant_override("separation", 8)
	panel.add_child(choices)
	footer = _label("ESC — закрыть", Vector2(30, 500), Vector2(580, 45), small_font)
	footer.autowrap = true
	panel.add_child(footer)
	_layout_ui()

func _layout_ui():
	var size = get_viewport_rect().size
	ui.rect_size = size
	ui.get_node("Top").rect_position = Vector2(20, 16)
	ui.get_node("Top").rect_size = Vector2(size.x - 40, 76)
	hint_label.rect_position = Vector2((size.x - 800) / 2, size.y - 42)
	toast_label.rect_position = Vector2((size.x - 850) / 2, size.y - 110)
	ui.get_node("Shade").rect_size = size
	panel.rect_position = (size - panel.rect_size) / 2

func _refresh_ui():
	if status_label == null:
		return
	status_label.text = "Здоровье %d   ·   Ур. %d   ·   Опыт %d   ·   Монеты %d   ·   Меч +%d" % [hp, 1 + int(xp / 50), xp, coins, weapon]
	var descriptions = ["1 / 3  ·  Знакомство\nНайди доску Искателей\nСеверо-запад от костра", "2 / 3  ·  Первое испытание\nПройди Зал первых знаний\nСеверо-восток долины", "3 / 3  ·  Рекомендация\nПосети гильдию Хранителей\nЮго-восток долины", "Маршрут завершён\nРекомендация принята!\nИсследуй долину и мастерскую."]
	quest_label.text = descriptions[quest]

func _open_panel(tag, title, body):
	modal = true
	ui.get_node("Shade").show()
	panel.show()
	panel.get_node("Tag").text = tag
	panel_title.text = title
	panel_text.text = body
	footer.text = "ESC — закрыть"
	footer.add_color_override("font_color", Color("a9b9ac"))
	for child in choices.get_children():
		choices.remove_child(child)
		child.queue_free()

func _add_choice(text, method, args = [], disabled = false):
	var button = Button.new()
	button.text = text
	button.rect_min_size = Vector2(580, 42)
	button.add_font_override("font", font)
	button.add_color_override("font_color", Color("f5e8c9"))
	button.add_stylebox_override("normal", _style(Color("314b43"), Color("70805b"), 5))
	button.add_stylebox_override("hover", _style(Color("4a6651"), Color("e4c078"), 5))
	button.add_stylebox_override("pressed", _style(Color("243c36"), Color("e4c078"), 5))
	button.add_stylebox_override("disabled", _style(Color("253536"), Color("45504c"), 5))
	button.disabled = disabled
	button.connect("pressed", self, method, args)
	choices.add_child(button)

func _close_panel():
	modal = false
	panel.hide()
	ui.get_node("Shade").hide()

func show_toast(text):
	if toast_label != null:
		toast_label.text = text
		toast_time = 5.0

# --- Local, code-drawn pixel scenery ---
func _draw():
	draw_rect(Rect2(Vector2.ZERO, WORLD), Color("405b3b"))
	for y in range(0, 40):
		for x in range(0, 60):
			var n = (x * 17 + y * 31) % 13
			var pos = Vector2(x * 32, y * 32)
			if n < 4:
				draw_rect(Rect2(pos, Vector2(32, 32)), Color("435e3d"))
			if n == 7:
				draw_line(pos + Vector2(8, 18), pos + Vector2(10, 13), Color("66804c"), 2)
				draw_line(pos + Vector2(13, 18), pos + Vector2(14, 14), Color("66804c"), 2)
	_path(Rect2(400, 490, 1140, 80))
	_path(Rect2(680, 490, 80, 590))
	_path(Rect2(440, 380, 80, 170))
	_path(Rect2(390, 530, 80, 370))
	_path(Rect2(1470, 370, 80, 710))
	_path(Rect2(720, 1000, 830, 80))
	# Pond and stone banks.
	draw_rect(Rect2(972, 702, 226, 246), Color("738273"))
	draw_rect(Rect2(984, 714, 202, 222), Color("315c68"))
	draw_rect(Rect2(1000, 730, 170, 190), Color("396f79"))
	for i in range(7):
		var offset = sin(anim_time * 1.4 + i) * 6
		draw_line(Vector2(1020 + offset, 750 + i * 24), Vector2(1060 + offset, 750 + i * 24), Color("66918f"), 2)
	for p in stones:
		if not _on_road(p) and not Rect2(960, 690, 250, 270).has_point(p):
			draw_rect(Rect2(p, Vector2(6, 4)), Color("75816a"))
	_building(Vector2(350, 220), Vector2(260, 165), Color("9c6847"), Color("65444a"))
	_building(Vector2(320, 680), Vector2(220, 145), Color("817765"), Color("45535a"))
	_building(Vector2(1400, 875), Vector2(250, 120), Color("b5a17a"), Color("4d6265"))
	_gate()
	_sign(GUILD, "ИСКАТЕЛИ", quest == 0)
	_sign(FORGE, "МАСТЕРСКАЯ", false)
	_sign(NEXT_GUILD, "ХРАНИТЕЛИ", quest == 2)
	_world_text(Vector2(1410, 195), "ЗАЛ ПЕРВЫХ ЗНАНИЙ", Color("e9dca8"))
	# Campfire and its stone circle.
	draw_circle(Vector2(720, 720), 26, Color("736b53"))
	draw_circle(Vector2(720, 720), 20, Color("363b30"))
	draw_line(Vector2(707, 722), Vector2(733, 730), Color("9c7350"), 6)
	draw_line(Vector2(709, 731), Vector2(730, 719), Color("9c7350"), 6)
	draw_polygon(PoolVector2Array([Vector2(708, 719), Vector2(715, 697), Vector2(721, 706), Vector2(726, 691 + sin(anim_time * 9) * 4), Vector2(734, 719)]), PoolColorArray([Color("ed9b42")]))
	draw_rect(Rect2(717, 707, 8, 14), Color("ffe2a0"))
	_world_text(Vector2(675, 774), "ТИХИЙ ПРИВАЛ", Color("c8c9a0"))
	# Sort trees and characters by their feet for simple top-down occlusion.
	var objects = []
	for p in trees:
		objects.append({"y": p.y, "kind": "tree", "pos": p})
	for enemy in enemies:
		if enemy.alive:
			objects.append({"y": enemy.pos.y, "kind": "enemy", "data": enemy})
	objects.append({"y": player.y, "kind": "player"})
	objects.sort_custom(self, "_sort_y")
	for object in objects:
		match object.kind:
			"tree": _tree(object.pos)
			"enemy": _slime(object.data)
			"player": _hero()
	_world_text(Vector2(800, 1200), "ВЕРЕСКОВАЯ ДОЛИНА", Color("a8b48c"))

func _sort_y(a, b):
	return a.y < b.y

func _on_road(p):
	return abs(p.y - 530) < 45 or abs(p.x - 720) < 45 or abs(p.x - 1510) < 45 or abs(p.y - 1040) < 45

func _path(rect):
	draw_rect(rect.grow(5), Color("6b6949"))
	draw_rect(rect, Color("98855e"))
	for y in range(int(rect.position.y + 8), int(rect.end.y), 23):
		for x in range(int(rect.position.x + 8), int(rect.end.x), 31):
			if (x + y) % 3 == 0:
				draw_rect(Rect2(x, y, 9, 3), Color("ae9870"))

func _building(pos, size, wall, roof):
	draw_rect(Rect2(pos + Vector2(10, 24), size + Vector2(8, 7)), Color(0.08, 0.14, 0.12, 0.35))
	draw_rect(Rect2(pos, size), Color("323b32"))
	draw_rect(Rect2(pos + Vector2(6, 42), size - Vector2(12, 42)), wall)
	for x in range(int(pos.x + 12), int(pos.x + size.x - 8), 42):
		draw_rect(Rect2(x, pos.y + 42, 5, size.y - 42), Color("594e3c"))
	draw_rect(Rect2(pos + Vector2(-12, -6), Vector2(size.x + 24, 66)), roof.darkened(0.22))
	draw_rect(Rect2(pos + Vector2(-6, -14), Vector2(size.x + 12, 62)), roof)
	for y in range(0, 4):
		draw_line(pos + Vector2(-6, y * 15), pos + Vector2(size.x + 6, y * 15), roof.lightened(0.16), 2)
	var door = pos + Vector2(size.x / 2 - 18, size.y - 52)
	draw_rect(Rect2(door, Vector2(36, 52)), Color("302e29"))
	draw_rect(Rect2(door + Vector2(6, 6), Vector2(24, 46)), Color("635440"))
	draw_rect(Rect2(door + Vector2(25, 28), Vector2(3, 3)), Color("e3c477"))
	for x in [pos.x + 28, pos.x + size.x - 60]:
		draw_rect(Rect2(x, pos.y + 80, 30, 32), Color("d2ae6b"))
		draw_line(Vector2(x + 15, pos.y + 80), Vector2(x + 15, pos.y + 112), Color("554d3b"), 3)
		draw_line(Vector2(x, pos.y + 96), Vector2(x + 30, pos.y + 96), Color("554d3b"), 3)

func _sign(p, text, marker):
	draw_rect(Rect2(p.x + 38, p.y - 7, 6, 37), Color("514337"))
	draw_rect(Rect2(p.x + 17, p.y - 26, 50, 36), Color("493c30"))
	draw_rect(Rect2(p.x + 21, p.y - 22, 42, 28), Color("d0ba80"))
	for i in range(3):
		draw_line(p + Vector2(27, -15 + i * 7), p + Vector2(55, -15 + i * 7), Color("8b7755"), 2)
	_world_text(p + Vector2(-55, 62), text, Color("eee1b6"))
	if marker:
		var y = p.y - 67 + sin(anim_time * 3) * 4
		draw_circle(Vector2(p.x + 42, y), 14, Color("ead18a"))
		draw_string(font, Vector2(p.x + 38, y + 6), "!", Color("3b4234"))

func _gate():
	draw_rect(Rect2(1430, 220, 160, 130), Color("414c50"))
	draw_rect(Rect2(1450, 235, 120, 115), Color("253a43"))
	draw_rect(Rect2(1465, 245, 90, 105), Color("1c2938"))
	var pulse = 0.6 + sin(anim_time * 2) * 0.15
	draw_rect(Rect2(1480, 254, 60, 96), Color(0.37, 0.73, 0.76, pulse))
	for x in [1430, 1560]:
		draw_rect(Rect2(x, 220, 30, 140), Color("7d8981"))
		for y in range(240, 355, 25):
			draw_line(Vector2(x, y), Vector2(x + 30, y), Color("4e625e"), 2)
	draw_rect(Rect2(1420, 210, 180, 26), Color("93a293"))
	draw_rect(Rect2(1450, 350, 120, 13), Color("8b9686"))
	draw_rect(Rect2(1440, 363, 140, 13), Color("6e7c6c"))

func _tree(p):
	draw_circle(p + Vector2(4, 3), 27, Color(0.1, 0.19, 0.14, 0.3))
	draw_rect(Rect2(p + Vector2(-7, -24), Vector2(14, 35)), Color("68503a"))
	draw_rect(Rect2(p + Vector2(-3, -24), Vector2(4, 31)), Color("8b6947"))
	draw_polygon(PoolVector2Array([p + Vector2(0, -110), p + Vector2(-32, -50), p + Vector2(-20, -50), p + Vector2(-41, -21), p + Vector2(37, -21), p + Vector2(20, -51), p + Vector2(30, -51)]), PoolColorArray([Color("263f36")]))
	draw_polygon(PoolVector2Array([p + Vector2(0, -104), p + Vector2(-27, -53), p + Vector2(-14, -53), p + Vector2(-32, -28), p + Vector2(6, -28), p + Vector2(7, -62)]), PoolColorArray([Color("365a43")]))
	draw_line(p + Vector2(-12, -62), p + Vector2(-4, -78), Color("678058"), 3)

func _slime(enemy):
	var p = enemy.pos.round()
	var bounce = sin(anim_time * 5 + enemy.timer) * 2
	draw_circle(p + Vector2(0, 3), 20, Color(0.1, 0.17, 0.12, 0.4))
	draw_rect(Rect2(p + Vector2(-18, -17 + bounce), Vector2(36, 20)), Color("678d62"))
	draw_rect(Rect2(p + Vector2(-13, -25 + bounce), Vector2(26, 10)), Color("8daf72"))
	draw_rect(Rect2(p + Vector2(-11, -18 + bounce), Vector2(5, 6)), Color("233d35"))
	draw_rect(Rect2(p + Vector2(6, -18 + bounce), Vector2(5, 6)), Color("233d35"))
	if enemy.hp < 3:
		draw_rect(Rect2(p + Vector2(-18, -36), Vector2(36, 4)), Color("343c31"))
		draw_rect(Rect2(p + Vector2(-18, -36), Vector2(12 * enemy.hp, 4)), Color("d6af72"))

func _hero():
	var p = player.round()
	var step = sin(anim_time * 13) * 3 if walking else 0.0
	draw_circle(p + Vector2(0, 3), 16, Color(0.07, 0.13, 0.14, 0.45))
	if hurt_cooldown > 0 and int(anim_time * 12) % 2 == 0:
		return
	# Cloak, boots, tunic, face and hair, aligned to whole pixels.
	draw_rect(Rect2(p + Vector2(-12, -29), Vector2(24, 29)), Color("273d55"))
	draw_rect(Rect2(p + Vector2(-9, -7 + step), Vector2(7, 10)), Color("302f31"))
	draw_rect(Rect2(p + Vector2(3, -7 - step), Vector2(7, 10)), Color("302f31"))
	draw_rect(Rect2(p + Vector2(-9, -29), Vector2(18, 23)), Color("608aa1"))
	draw_rect(Rect2(p + Vector2(-9, -12), Vector2(18, 4)), Color("bfa067"))
	draw_rect(Rect2(p + Vector2(-13, -28), Vector2(5, 15)), Color("dcb18a"))
	draw_rect(Rect2(p + Vector2(8, -28), Vector2(5, 15)), Color("dcb18a"))
	draw_rect(Rect2(p + Vector2(-8, -43), Vector2(16, 16)), Color("e3be91"))
	draw_rect(Rect2(p + Vector2(-10, -48), Vector2(20, 9)), Color("4b3b33"))
	draw_rect(Rect2(p + Vector2(-10, -41), Vector2(4, 9)), Color("4b3b33"))
	if facing.y >= 0:
		draw_rect(Rect2(p + Vector2(-4, -37), Vector2(2, 3)), Color("303f42"))
		draw_rect(Rect2(p + Vector2(4, -37), Vector2(2, 3)), Color("303f42"))
	draw_line(p + Vector2(15, -12), p + Vector2(19, -36), Color("c8d8d1"), 4)
	draw_line(p + Vector2(11, -14), p + Vector2(22, -13), Color("d5b36c"), 3)
	if attack_time > 0:
		var angle = facing.angle()
		draw_arc(p + Vector2(0, -14), 52, angle - 0.9, angle + 0.9, 14, Color("f7df9d"), 5, false)
	draw_polygon(PoolVector2Array([p + Vector2(-5, -63), p + Vector2(5, -63), p + Vector2(0, -57)]), PoolColorArray([Color("f1d594")]))

func _world_text(pos, text, color):
	draw_string(small_font, pos + Vector2(1, 1), text, Color("24362e"))
	draw_string(small_font, pos, text, color)
