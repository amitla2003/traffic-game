extends SceneTree
## Plays the lane driving without a screen and checks the rules.
## Run: godot --headless --path . -s res://tests/lane_run_check.gd

const STEP := 1.0 / 60.0
const EXPECTED_CHECKS := 15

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
	_check_steering()
	_check_speed()
	_check_drift()
	_check_contact()
	_check_touch()
	_check_always_a_way_through()
	# A script error stops a check halfway, so also count that all of them ran.
	var all_ran := checks == EXPECTED_CHECKS
	print("RESULT: %d of %d checks ran, %d failed" % [checks, EXPECTED_CHECKS, failures])
	quit(0 if all_ran and failures == 0 else 1)


func expect(ok: bool, what: String) -> void:
	checks += 1
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func fresh(traffic: bool = false) -> void:
	game.car.held.clear()
	game.car.return_to_lane = true
	game.start()
	if not traffic:
		game.traffic._next_row = INF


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
	expect(absf(game.car.position.x - 2.2) < 0.05, "lane help on: the car settles in the next lane (%.2f)" % game.car.position.x)
	fresh()
	game.car.return_to_lane = false
	game.car.press(LaneCar.RIGHT)
	drive(0.2)
	game.car.release(LaneCar.RIGHT)
	drive(0.5)
	var left_at: float = game.car.position.x
	drive(2.0)
	expect(absf(game.car.position.x - left_at) < 0.01 and absf(left_at) > 0.2 and absf(left_at - 2.2) > 0.2, "lane help off: the car stays between lanes (%.2f)" % left_at)
	game.car.press(LaneCar.LEFT)
	drive(3.0)
	expect(absf(game.car.position.x) <= game.road.half_width() and absf(game.car.body.rotation.y) < PI / 2.0, "the car can't leave the road or turn around")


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
	drive(20.0)
	var before: float = game.car.speed
	game.car.press(LaneCar.RIGHT)
	game.car.press(LaneCar.LEFT)
	drive(0.15)
	expect(game.car.drifting and game.car.position.x > 0.0, "holding right and adding left drifts to the right")
	expect(before - game.car.speed > 0.5, "a drift costs more speed than steering (%.2f)" % (before - game.car.speed))
	drive(0.12)
	game.car.release(LaneCar.LEFT)
	game.car.release(LaneCar.RIGHT)
	drive(0.1)
	expect(not game.car.drifting and game.combo > 1, "a finished drift raises the combo")


func _place(x: float, ahead: float) -> void:
	game.traffic._add_vehicle(x, game.car.distance + ahead)


func _check_contact() -> void:
	fresh()
	_place(0.0, 12.0)
	drive(4.0)
	expect(not game.running, "driving into the back of a vehicle ends the run")
	fresh()
	drive(12.0)
	_place(2.2, 3.0)
	drive(0.1)
	var before: float = game.car.speed
	var points: float = game.score
	game.car.press(LaneCar.RIGHT)
	drive(0.3)
	expect(game.running and game.car.speed < before * 0.85 and game.score < points, "scraping a side costs speed and score, and the run goes on")
	fresh()
	game.car.return_to_lane = false
	game.car.position.x = 0.6
	_place(2.2, 8.0)
	drive(3.0)
	expect(game.running and game.combo > 1, "passing close to a vehicle is a near miss")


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
	_touch(0, true, game.lane_button.get_global_rect().get_center())
	expect(game.car.held.is_empty(), "touching the lane help button doesn't steer")
	_touch(0, false, game.lane_button.get_global_rect().get_center())


## A simple driver that always heads for the open lane. If it can't get far, the traffic isn't fair.
func _check_always_a_way_through() -> void:
	var worst := INF
	for round_number in 12:
		seed(100 + round_number)
		fresh(true)
		for i in 60 * 120:
			if not game.running:
				break
			_steer_to_opening()
			game.step(STEP)
		worst = minf(worst, game.car.distance)
		if not game.running:
			print("      round %d crashed at %d m, speed %.1f" % [round_number, game.car.distance, game.car.speed])
	expect(worst > 3000.0, "12 runs of two minutes: a careful driver always gets through (shortest %d m)" % worst)


func _steer_to_opening() -> void:
	var car: LaneCar = game.car
	var road: LaneRoad = game.road
	# Find the next row that isn't behind us, and the lane it leaves open.
	var row := INF
	for vehicle in game.traffic.vehicles:
		if vehicle.distance + vehicle.half_length + car.half_length > car.distance:
			row = minf(row, vehicle.distance)
	var target := car.position.x
	for lane in road.lane_count:
		var free := true
		for vehicle in game.traffic.vehicles:
			if absf(vehicle.distance - row) < 0.5 and absf(vehicle.node.position.x - road.lane_x(lane)) < 0.1:
				free = false
		if free and (target == car.position.x or absf(road.lane_x(lane) - car.position.x) < absf(target - car.position.x)):
			target = road.lane_x(lane)
	car.held.clear()
	if absf(target - car.position.x) > 1.0:
		car.press(LaneCar.RIGHT if target > car.position.x else LaneCar.LEFT)
