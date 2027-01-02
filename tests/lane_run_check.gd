extends SceneTree
## Plays the lane driving without a screen and checks the rules.
## Run all:  godot --headless --path . -s res://tests/lane_run_check.gd
## Run half: add "-- rules" or "-- runs" at the end. The halves can run at the same time.

const STEP := 1.0 / 60.0
const EXPECTED_CHECKS := {"rules": 66, "runs": 5}

var game: Node3D
var failures: int = 0
var checks: int = 0


func _initialize() -> void:
	seed(7)
	game = load("res://scenes/lane_run.tscn").instantiate()
	root.add_child(game)
	# The scene is only ready once the first frame starts.
	process_frame.connect(_run_checks, CONNECT_ONE_SHOT)


func _run_checks() -> void:
	game.set_process(false)
	game.set("best", 1 << 30) # never overwrites a real best score
	game.settings.keeps = false # nor the real settings
	var parts := OS.get_cmdline_user_args()
	if parts.is_empty():
		parts = ["rules", "runs"]
	var expected := 0
	for part in parts:
		expected += EXPECTED_CHECKS.get(part, 1)
	if "rules" in parts:
		_check_steering()
		_check_speed()
		_check_drift()
		_check_contact()
		_check_wheels()
		_check_lane_changes()
		_check_city()
		_check_garbage_truck()
		_check_powers()
		_check_fire_truck()
		_check_touch()
		_check_screens()
		_check_small_mistakes()
		_check_lane_changers()
	if "runs" in parts:
		_check_always_a_way_through()
	# A script error stops a check halfway, so also count that all of them ran.
	var all_ran := checks == expected
	print("RESULT: %d of %d checks ran, %d failed" % [checks, expected, failures])
	quit(0 if all_ran and failures == 0 else 1)


func expect(ok: bool, what: String) -> void:
	checks += 1
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func fresh(traffic: bool = false) -> void:
	game.car.held.clear()
	game.car.lane_help = LaneCar.LaneHelp.SNAP
	game.start()
	if not traffic:
		game.traffic._next_row = INF


## Leaves only one stretch of road, so lane changes don't get in the way.
func plain_road(left: int = -1, right: int = 1) -> void:
	game.road._sections = [LaneRoad.Section.new(-INF, left, right), LaneRoad.Section.new(1e9, left, right)] as Array[LaneRoad.Section]


func drive(seconds: float) -> void:
	for i in roundi(seconds / STEP):
		game.step(STEP)


func _check_steering() -> void:
	fresh()
	game.car.press(LaneCar.RIGHT)
	drive(0.3)
	var halfway: float = game.car.position.x
	expect(halfway > 0.4 and halfway < 2.0, "a lane change is gradual (%.2f m after 0.3 s)" % halfway)
	game.car.release(LaneCar.RIGHT)
	drive(1.5)
	expect(absf(game.car.position.x - 2.2) < 0.05, "lane help snap: the car settles in the next lane (%.2f)" % game.car.position.x)

	fresh()
	game.car.lane_help = LaneCar.LaneHelp.STRAIGHT
	game.car.press(LaneCar.RIGHT)
	drive(0.2)
	game.car.release(LaneCar.RIGHT)
	drive(0.5)
	var left_at: float = game.car.position.x
	drive(2.0)
	expect(absf(game.car.position.x - left_at) < 0.01 and absf(left_at) > 0.2 and absf(left_at - 2.2) > 0.2, "lane help straighten: the car stays between lanes (%.2f)" % left_at)
	expect(absf(game.car.body.rotation.y) < 0.01, "lane help straighten: the car faces forward")

	fresh()
	plain_road(-2, 2)
	game.car.lane_help = LaneCar.LaneHelp.OFF
	game.car.press(LaneCar.RIGHT)
	drive(0.12)
	game.car.release(LaneCar.RIGHT)
	drive(0.5)
	left_at = game.car.position.x
	drive(1.0)
	var moved: float = game.car.position.x - left_at
	expect(moved > 0.5 and game.car.body.rotation.y < -0.03, "lane help off: the car keeps going the way it was pointed (%.2f m in 1 s)" % moved)
	game.car.press(LaneCar.LEFT)
	drive(0.12)
	game.car.release(LaneCar.LEFT)
	drive(0.5)
	left_at = game.car.position.x
	drive(1.0)
	expect(absf(game.car.position.x - left_at) < 0.3, "lane help off: steering back straightens it (%.2f m in 1 s)" % (game.car.position.x - left_at))
	game.car.press(LaneCar.LEFT)
	drive(4.0)
	expect(game.car.position.x >= game.road.edge(-1, game.car.distance) and absf(game.car.body.rotation.y) < PI / 2.0, "the car can't leave the road or turn around")

	game.settings.lane_help = LaneCar.LaneHelp.OFF
	var seen: Array[String] = []
	for i in 3:
		game._next_lane_help()
		seen.append(game.menus.lane_help_button.text)
	expect("snap" in seen[0] and "straighten" in seen[1] and "off" in seen[2], "the button goes through the three lane help modes")


func _check_speed() -> void:
	fresh()
	var before: float = game.car.speed
	drive(20.0)
	expect(game.car.speed > before + 5.0, "the car speeds up by itself (%.1f to %.1f)" % [before, game.car.speed])
	before = game.car.speed
	game.car.press(LaneCar.LEFT)
	drive(0.5)
	expect(game.car.speed < before and game.car.speed > before - 1.5, "steering costs a little speed (%.2f)" % (before - game.car.speed))


func _check_drift() -> void:
	fresh()
	plain_road()
	drive(20.0)
	var before: float = game.car.speed
	game.car.press(LaneCar.RIGHT)
	drive(0.1)
	game.car.press(LaneCar.LEFT)
	drive(0.5)
	expect(game.car.drifting and game.car.position.x > 0.3, "holding right and adding left drifts to the right (%.2f m)" % game.car.position.x)
	expect(game.car.body.rotation.y < -0.45, "the car points sideways in a drift (%.0f degrees)" % rad_to_deg(-game.car.body.rotation.y))
	expect(before - game.car.speed > 1.5, "a drift costs more speed than steering (%.2f)" % (before - game.car.speed))
	# Without a screen the marks can't be read back, so this counts how many were laid down.
	var marks: int = game.skid_marks._next
	expect(marks > 10 and marks < SkidMarks.MARKS, "a drift leaves tyre marks (%d)" % marks)
	drive(0.5)
	var early: float = game._drift_points
	game.car.release(LaneCar.LEFT)
	game.car.release(LaneCar.RIGHT)
	drive(0.1)
	expect(not game.car.drifting and game.combo > 1 and early > 60.0, "a finished drift gives points and raises the combo")
	drive(1.5)
	expect(absf(game.car.body.rotation.y) < 0.03, "the car straightens again after a drift")

	var times: Array[float] = []
	for start: float in [0.0, -2.2]:
		fresh()
		plain_road()
		drive(15.0)
		game.car.position.x = start
		game.car.press(LaneCar.RIGHT)
		game.car.press(LaneCar.LEFT)
		drive(6.0)
		times.append(game.car.drift_time)
	expect(times[0] > 1.2 and times[1] > 2.5, "a drift can be held (%.1f s from the middle, %.1f s from the far lane)" % times)


func _place(lane: int, ahead: float) -> LaneTraffic.Vehicle:
	return game.traffic._add_vehicle(LaneTraffic.KINDS[0], lane, game.car.distance + ahead, game.road)


func _check_contact() -> void:
	fresh()
	_place(0, 12.0)
	drive(4.0)
	expect(not game.running, "driving into the back of a vehicle ends the run")
	fresh()
	drive(12.0)
	_place(1, 3.0)
	drive(0.1)
	var before: float = game.car.speed
	var points: float = game.score
	game.car.press(LaneCar.RIGHT)
	drive(0.3)
	expect(game.running and game.car.speed < before * 0.85 and game.score < points, "scraping a side costs speed and score, and the run goes on")
	fresh()
	game.car.lane_help = LaneCar.LaneHelp.STRAIGHT
	game.car.position.x = 0.6
	_place(1, 8.0)
	drive(3.0)
	expect(game.running and game.combo > 1, "passing close to a vehicle is a near miss")


func _check_wheels() -> void:
	fresh()
	var kinds := LaneTraffic.KINDS.duplicate()
	kinds.append(LaneTraffic.GARBAGE_TRUCK)
	kinds.append(LaneTraffic.FIRE_TRUCK)
	var right := true
	for kind in kinds:
		if game.traffic._add_vehicle(kind, 0, 60.0, game.road).wheels.size() != 4:
			right = false
	expect(right, "every vehicle has four turning wheels")
	fresh()
	var suv := _place(0, 60.0)
	var spare: Node3D = suv.node.find_child("wheel-back", true, false)
	var before := spare.basis
	drive(0.5)
	expect(spare.basis.is_equal_approx(before), "the spare wheel on the back doesn't turn")


func _check_lane_changes() -> void:
	var counts := {}
	var smooth := true
	var ends := 0
	var kept := true
	for round_number in 6:
		seed(50 + round_number)
		fresh()
		var road: LaneRoad = game.road
		var last := Vector2(road.edge(-1, 0.0), road.edge(1, 0.0))
		for i in 900:
			var at := i * 6.0
			road.step(at)
			var lanes := road.lanes_between(at, at)
			counts[lanes.y - lanes.x + 1] = true
			var edges := Vector2(road.edge(-1, at), road.edge(1, at))
			if absf(edges.x - last.x) > 0.5 or absf(edges.y - last.y) > 0.5:
				smooth = false
			last = edges
	expect(counts.has(2) and counts.has(5) and not counts.has(1) and not counts.has(6), "the road has 2 to 5 lanes along the way (seen: %s)" % str(counts.keys()))
	expect(smooth, "lanes appear and disappear gradually")

	for mode: int in 3:
		seed(9)
		fresh()
		game.car.lane_help = mode
		game.road._sections = [LaneRoad.Section.new(-INF, -1, 1), LaneRoad.Section.new(114.0, -1, 0), LaneRoad.Section.new(1e9, -1, 0)] as Array[LaneRoad.Section]
		game.car.position.x = 2.2
		var warned := false
		for i in 60 * 14:
			game.step(STEP)
			warned = warned or "go left" in game.warning_label.text
			if game.car.position.x + game.car.half_width > game.road.edge(1, game.car.distance) + 0.01:
				kept = false
		if warned and game.running and game.car.position.x < 0.6:
			ends += 1
	expect(ends == 3 and kept, "a lane that ends gives a warning and eases the car into the next one, in all three modes")


func _check_city() -> void:
	var kinds := LaneTraffic.KINDS.duplicate()
	kinds.append(LaneTraffic.GARBAGE_TRUCK)
	kinds.append(LaneTraffic.FIRE_TRUCK)
	var wrong: Array[String] = []
	for kind in kinds:
		var model: Node3D = kind.scene.instantiate()
		var size := LaneRoad.model_size(model)
		if absf(size.x / 2.0 - kind.half_width) > 0.08 or absf(size.z / 2.0 - kind.half_length) > 0.08:
			wrong.append("%s %s" % [kind.name, size / 2.0])
		model.free()
	expect(wrong.is_empty(), "every vehicle counts as big as it looks %s" % str(wrong))

	fresh()
	var road: LaneRoad = game.road
	var seen := {}
	var clear := true
	var twice := false
	var made: Array[int] = []
	for i in 1100:
		road.step(i * 12.0)
		if i == 600 or i == 1099:
			made.append(road._spare.values().reduce(func(sum: int, list: Array) -> int: return sum + list.size(), 0))
		for piece in road._pieces:
			for side: int in piece.sides:
				var building := piece.buildings[side]
				seen[building.scene] = true
				var front := side * building.node.position.x - building.depth / 2.0
				if front < side * road.edge(side, piece.index * 12.0) + 2.5:
					clear = false
				if building.scene == road._pick_building(piece.index + 1, side):
					twice = true
	expect(seen.size() == 19 and not twice, "all 19 buildings are used, never the same one twice in a row (%d)" % seen.size())
	expect(clear, "buildings stay off the road and the pavement")
	expect(made[1] <= made[0], "buildings are used again instead of piling up (%d spare after 7 km, %d after 13 km)" % made)


func _check_garbage_truck() -> void:
	var trash := 0
	var powers := 0
	var fair := true
	var warned := true
	var in_time := true
	for round_number in 8:
		seed(300 + round_number)
		fresh()
		plain_road()
		game.car._cruise = 14.0 + round_number * 4.0
		game.traffic._next_truck = 0.0
		game.traffic._next_row = game.car.distance + 129.0
		game.traffic._add_row(game.car, game.road)
		game.traffic._next_row = INF
		var truck: LaneTraffic.Vehicle = null
		for vehicle in game.traffic.vehicles:
			if vehicle.trick == LaneTraffic.Trick.TRASH:
				truck = vehicle
		game.car.position.x = game.road.lane_x(truck.open_lane)
		var known: Array[LaneDrops.Drop] = []
		var round_powers := 0
		for i in 60 * 20:
			game.step(STEP)
			for drop in game.drops.drops:
				if drop in known:
					continue
				known.append(drop)
				if "Garbage truck" not in game.warning_label.text:
					warned = false
				if (drop.distance - game.car.distance) / game.car.speed < 1.4:
					in_time = false
				if drop.kind == LaneDrops.Kind.TRASH:
					trash += 1
					if absf(drop.x - game.road.lane_x(truck.open_lane)) < 0.1:
						fair = false
				else:
					round_powers += 1
		powers += round_powers
		if round_powers == 0:
			fair = false
	expect(trash >= 16 and powers >= 8, "garbage trucks throw trash and powerups (%d and %d from 8 trucks)" % [trash, powers])
	expect(fair, "every truck throws a powerup, and no trash in the lane that leads past it")
	expect(warned and in_time, "there is a warning first, and at least 1.4 s to react")

	fresh()
	drive(5.0)
	var before: float = game.car.speed
	_drop(LaneDrops.Kind.TRASH, LaneDrops.Power.SHIELD)
	drive(1.5)
	expect(game.running and game.car.speed < before * 0.95 and game.drops.drops.is_empty(), "hitting trash costs speed, and the run goes on")


func _drop(kind: LaneDrops.Kind, power: LaneDrops.Power, ahead: float = 20.0) -> void:
	var drop: LaneDrops.Drop = game.drops._add_drop(kind, power, game.car.position.x, game.car.distance + ahead, Vector3(0, 1, 0), game.car)
	drop.flight = 1.0


func _check_powers() -> void:
	fresh()
	_drop(LaneDrops.Kind.POWER, LaneDrops.Power.SHIELD)
	drive(2.0)
	expect(game.car.shield and game.car.bubble.visible and "Shield" in game.powers_label.text, "picking up a shield shows it around the car and on screen")
	_place(0, 12.0)
	drive(3.0)
	expect(game.running and not game.car.shield, "the shield survives one crash")
	_place(0, 12.0)
	drive(4.0)
	expect(not game.running, "the next crash ends the run")

	fresh()
	drive(5.0)
	var before: float = game.car.speed
	_drop(LaneDrops.Kind.POWER, LaneDrops.Power.TURBO)
	drive(1.2)
	_place(0, 25.0)
	_drop(LaneDrops.Kind.TRASH, LaneDrops.Power.SHIELD, 30.0)
	drive(1.5)
	expect(game.running and game.car.speed > before + 10.0 and game.traffic.vehicles.is_empty() and game.drops.drops.is_empty(), "turbo is faster and smashes through vehicles and trash")
	drive(3.0)
	expect(not game.car.is_smashing() and game.car.speed < before + 6.0, "turbo wears off")

	fresh()
	drive(5.0)
	_drop(LaneDrops.Kind.POWER, LaneDrops.Power.DOUBLE)
	drive(1.5)
	var points: float = game.score
	var from: float = game.car.distance
	drive(1.0)
	var rate: float = (game.score - points) / (game.car.distance - from)
	expect(absf(rate - 2.0) < 0.01, "double points counts twice (%.2f per metre)" % rate)
	drive(11.0)
	points = game.score
	from = game.car.distance
	drive(1.0)
	expect(absf((game.score - points) / (game.car.distance - from) - 1.0) < 0.01, "double points wears off")


func _check_fire_truck() -> void:
	var puddles := 0
	var fair := true
	var warned := true
	var in_time := true
	for round_number in 8:
		seed(700 + round_number)
		fresh()
		plain_road()
		game.car._cruise = 14.0 + round_number * 4.0
		game.traffic._next_truck = INF
		game.traffic._next_fire_truck = 0.0
		game.traffic._next_row = game.car.distance + 129.0
		game.traffic._add_row(game.car, game.road)
		game.traffic._next_row = INF
		var open: float = game.road.lane_x(game.traffic.vehicles[0].open_lane)
		game.car.position.x = open
		var known: Array[LaneDrops.Drop] = []
		for i in 60 * 20:
			game.step(STEP)
			for drop in game.drops.drops:
				if drop in known:
					continue
				known.append(drop)
				puddles += 1
				warned = warned and "Fire truck" in game.warning_label.text
				in_time = in_time and (drop.distance - game.car.distance) / game.car.speed > 1.4
				fair = fair and drop.kind == LaneDrops.Kind.WATER and absf(drop.x - open) > 0.1
	expect(puddles >= 24, "fire trucks spray water on the road (%d puddles from 8 trucks)" % puddles)
	expect(fair and warned and in_time, "there is a warning first, time to react, and a dry lane past the truck")

	fresh()
	plain_road()
	drive(5.0)
	var points: float = game.score
	_drop(LaneDrops.Kind.WATER, LaneDrops.Power.SHIELD)
	drive(1.3)
	expect(game.car.wet_left > 0.0 and game.score > points and game.running and "Slippery" in game.powers_label.text, "a splash makes the car slippery, and costs no points")
	var moved: Array[float] = []
	for wet: float in [0.0, 5.0]:
		game.car.position.x = -2.2
		game.car.side_velocity = 0.0
		game.car.wet_left = wet
		game.car.press(LaneCar.RIGHT)
		drive(0.25)
		game.car.release(LaneCar.RIGHT)
		moved.append(game.car.position.x + 2.2)
	expect(moved[1] < moved[0] * 0.5, "wet tyres react slower (%.2f m instead of %.2f m)" % [moved[1], moved[0]])
	fresh()
	drive(2.0)
	_drop(LaneDrops.Kind.WATER, LaneDrops.Power.SHIELD)
	drive(5.0)
	expect(game.car.wet_left == 0.0, "the tyres dry again")


func _touch(finger: int, down: bool, at: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.pressed = down
	event.position = at
	root.push_input(event, true)


func _check_touch() -> void:
	fresh()
	var size := root.get_visible_rect().size
	var left := Vector2(size.x * 0.2, size.y * 0.7)
	var right := Vector2(size.x * 0.8, size.y * 0.7)
	_touch(0, true, right)
	var steering: bool = game.car.held == [LaneCar.RIGHT]
	_touch(1, true, left)
	var drift: bool = game.car.held == [LaneCar.RIGHT, LaneCar.LEFT]
	_touch(0, false, right)
	_touch(1, false, left)
	expect(steering and drift and game.car.held.is_empty(), "two fingers on the screen steer, drift and let go")
	_touch(0, true, game.pause_button.get_global_rect().get_center())
	expect(game.car.held.is_empty(), "touching the pause button doesn't steer")
	_touch(0, false, game.pause_button.get_global_rect().get_center())


func _check_screens() -> void:
	var menus: Menus = game.menus
	game.show_menu()
	drive(2.0)
	expect(menus.start_screen.visible and not game.screen.visible and game.car.distance > 20.0 and game.traffic.vehicles.is_empty(), "the start screen shows the car on an empty road")
	menus.get_node("%Play").pressed.emit()
	expect(game.running and not menus.shade.visible and game.screen.visible and game.car.distance == 0.0, "Play starts a run")

	drive(2.0)
	var at: float = game.car.distance
	game.car.press(LaneCar.RIGHT)
	game.pause_button.pressed.emit()
	expect(paused and menus.pause_screen.visible and game.car.held.is_empty(), "the pause button stops the game and lets go of the steering")
	menus.get_node("%PauseSettings").pressed.emit()
	var in_settings := menus.settings_screen.visible
	menus.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	expect(in_settings and menus.pause_screen.visible and paused, "the phone's back button goes from the settings back to pause")
	menus.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	drive(1.0)
	var waited: bool = game.car.distance == at and "Get ready" in game.message_label.text
	drive(1.0)
	expect(not paused and waited and game.car.distance > at, "after a pause there is a moment to get ready")
	menus.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	expect(paused and menus.pause_screen.visible, "the back button pauses while driving")
	menus.get_node("%Restart").pressed.emit()
	expect(game.running and not paused and game.car.distance == 0.0, "Restart begins a new run")
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	expect(paused, "the game pauses when another app comes in front")

	fresh()
	game.traffic._add_vehicle(LaneTraffic.KINDS[1], 0, 12.0, game.road)
	drive(0.1)
	while game.running:
		game.step(STEP)
	var named := menus.results_screen.visible and "a taxi" in menus.results_label.text
	menus.get_node("%Again").pressed.emit()
	var too_soon: bool = game.running
	drive(1.0)
	menus.get_node("%Again").pressed.emit()
	expect(named and not too_soon and game.running, "the results say what you hit, and Drive again starts a new run")

	var choice := GameSettings.new()
	choice.lane_help = LaneCar.LaneHelp.OFF
	choice.vibration = false
	menus.show_choices(choice)
	expect("off" in menus.lane_help_button.text and "off" in menus.vibration_button.text and "Steer back" in menus.lane_help_text.text, "the settings screen shows and explains the choices")
	game._use_settings()
	choice.path = "user://check_settings.cfg"
	choice.save_file()
	var again := GameSettings.new()
	again.path = choice.path
	again.load_file()
	DirAccess.remove_absolute(choice.path)
	expect(again.lane_help == LaneCar.LaneHelp.OFF and not again.vibration, "the settings are remembered")

	var fits := true
	for size: Vector2 in [Vector2(648, 1152), Vector2(1152, 648)]:
		for each: Control in [menus.start_screen, menus.pause_screen, menus.settings_screen, menus.results_screen]:
			var needs := each.get_combined_minimum_size()
			fits = fits and needs.x <= size.x - 40.0 and needs.y <= size.y - 20.0
	expect(fits, "every screen fits upright and sideways")
	fresh()


## Mistakes that were found once and must not come back.
func _check_small_mistakes() -> void:
	fresh()
	game.car.press(LaneCar.LEFT)
	_touch(0, true, root.get_visible_rect().size * 0.7)
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	expect(game.car.held.is_empty() and game._touches.is_empty(), "leaving the game lets go of the steering")

	fresh()
	plain_road()
	game.car.press(LaneCar.RIGHT)
	game.car.press(LaneCar.LEFT)
	drive(0.8)
	game.car.release(LaneCar.RIGHT)
	game.car.press(LaneCar.RIGHT)
	drive(0.1)
	expect(game.car.drifting and game.car.drift_time < 0.2 and game.car.side_velocity < -2.0, "switching sides starts a new drift")
	expect(game.combo > 1, "switching sides counts the finished drift")

	fresh()
	_place(0, 12.0)
	while game.running:
		game.step(STEP)
		if game.running:
			# Puts a powerup within reach exactly in the frame of the crash.
			game.drops.reset()
			var ahead: float = game.traffic.vehicles[0].distance - game.car.distance
			var next: float = ahead - (game.car.speed + 0.1 - game.traffic.speed) * STEP
			_drop(LaneDrops.Kind.POWER, LaneDrops.Power.SHIELD, 2.1 if next < 2.6 else 30.0)
	expect(not game.car.shield, "nothing can be picked up after a crash")


func _check_lane_changers() -> void:
	var signalled := true
	var done := true
	var clear := true
	var seen := 0
	for round_number in 12:
		seed(500 + round_number)
		fresh()
		plain_road(-2, 2)
		game.car._cruise = 14.0 + round_number * 2.5
		game.traffic.first_lane_changer = 0.0
		while seen <= round_number:
			game.traffic.reset()
			game.traffic._next_truck = INF
			game.traffic._next_row = game.car.distance + 129.0
			game.traffic._add_row(game.car, game.road)
			for vehicle in game.traffic.vehicles:
				if vehicle.changed < 1.0:
					seen += 1
		game.traffic._next_row = INF
		var changer: LaneTraffic.Vehicle = null
		for vehicle in game.traffic.vehicles:
			if vehicle.changed < 1.0:
				changer = vehicle
		game.car.position.x = game.road.lane_x(changer.open_lane)
		if changer.lane == changer.open_lane:
			clear = false
		var blinking := 0.0
		for i in 60 * 30:
			game.step(STEP)
			if changer.signal_lights and changer.changed == 0.0 and (changer.distance - game.car.distance - 2.6) / (game.car.speed - 8.0) < game.traffic.signal_at:
				blinking += STEP
			if changer.changed > 0.0 and changer.changed < 1.0 and blinking < 1.0:
				signalled = false
			var seconds: float = (changer.distance - game.car.distance - 2.6) / (game.car.speed - 8.0)
			if seconds > 0.0 and seconds < 1.4 and changer.changed < 1.0:
				done = false
			for other in game.traffic.vehicles:
				if other != changer and absf(other.node.position.x - changer.node.position.x) < 1.4:
					clear = false
			if changer.passed:
				break
		if absf(changer.node.position.x - game.road.lane_x(changer.lane)) > 0.01 or not game.running:
			done = false
	game.traffic.first_lane_changer = 300.0
	expect(signalled, "a car that changes lanes signals for a second first")
	expect(done, "it is in its new lane at least 1.4 s before you reach it")
	expect(clear, "it never blocks the way through or drives into another vehicle")


## A simple driver that always heads for the open lane. If it can't get far, the traffic isn't fair.
func _check_always_a_way_through() -> void:
	var worst := INF
	var crashes := 0
	var scrapes: Array[int] = [0]
	var count_scrape := func() -> void: scrapes[0] += 1
	game.traffic.scraped.connect(count_scrape)
	var on_road := true
	var trucks := 0
	var changers := {}
	var splashes: Array[int] = [0]
	var count_splash := func() -> void: splashes[0] += 1
	game.drops.splashed.connect(count_splash)
	for round_number in 12:
		seed(100 + round_number)
		fresh(true)
		var truck: LaneTraffic.Vehicle = null
		for i in 60 * 120:
			if not game.running:
				break
			# The powerups must not be what keeps it alive.
			game.car.shield = false
			game.car.turbo_left = 0.0
			_steer_to_opening()
			game.step(STEP)
			for vehicle in game.traffic.vehicles:
				if vehicle.trick == LaneTraffic.Trick.TRASH and vehicle != truck:
					truck = vehicle
					trucks += 1
				if vehicle.changed < 1.0:
					changers[vehicle] = true
				var x: float = vehicle.node.position.x
				if x - 0.7 < game.road.edge(-1, vehicle.distance) or x + 0.7 > game.road.edge(1, vehicle.distance):
					on_road = false
		worst = minf(worst, game.car.distance)
		if not game.running:
			crashes += 1
			print("      round %d crashed at %d m, speed %.1f" % [round_number, game.car.distance, game.car.speed])
	game.traffic.scraped.disconnect(count_scrape)
	expect(crashes == 0 and scrapes[0] == 0 and worst > 2000.0, "12 runs of two minutes: a careful driver never touches a vehicle (%d crashes, %d scrapes, shortest %d m)" % [crashes, scrapes[0], worst])
	expect(on_road, "traffic never drives where a lane has ended")
	expect(changers.size() >= 60, "cars change lanes along the way (%d in 24 minutes)" % changers.size())
	game.drops.splashed.disconnect(count_splash)
	expect(splashes[0] > 0, "the careful driver also got through with wet tyres (%d splashes)" % splashes[0])
	expect(trucks >= 36, "garbage trucks keep coming (%d in 24 minutes)" % trucks)


func _steer_to_opening() -> void:
	var car: LaneCar = game.car
	var road: LaneRoad = game.road
	# Find the next row that isn't behind us, and the lane that leads past it.
	var row := INF
	var lane := road.nearest_lane(car.position.x, road.lanes_between(car.distance, car.distance + 40.0))
	for vehicle in game.traffic.vehicles:
		if vehicle.distance + vehicle.half_length + car.half_length > car.distance and vehicle.distance < row:
			row = vehicle.distance
			lane = vehicle.open_lane
	var target := road.lane_x(lane)
	car.held.clear()
	if absf(target - car.position.x) > 1.0:
		car.press(LaneCar.RIGHT if target > car.position.x else LaneCar.LEFT)
