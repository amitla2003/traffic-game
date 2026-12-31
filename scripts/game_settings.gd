class_name GameSettings
extends RefCounted
## What the player chose in the settings screen, kept between games.

const FILE := "user://settings.cfg"

var lane_help: LaneCar.LaneHelp = LaneCar.LaneHelp.SNAP
var vibration: bool = true
var path: String = FILE
## Off in the automatic checks, so they never change the player's own settings.
var keeps: bool = true


func load_file() -> void:
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return
	lane_help = clampi(file.get_value("steering", "lane_help", lane_help), 0, 2) as LaneCar.LaneHelp
	vibration = file.get_value("phone", "vibration", vibration)


func save_file() -> void:
	if not keeps:
		return
	var file := ConfigFile.new()
	file.set_value("steering", "lane_help", int(lane_help))
	file.set_value("phone", "vibration", vibration)
	file.save(path)
