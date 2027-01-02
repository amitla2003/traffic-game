class_name Menus
extends CanvasLayer
## The start, pause, settings and results screens. They only show things and pass on
## what the player picked: LaneRun decides what happens. They also work while the game is paused.

signal play_pressed
signal continue_pressed
signal main_menu_pressed
signal pause_pressed
signal lane_help_pressed
signal vibration_pressed

const LANE_HELP_NAMES := {
	LaneCar.LaneHelp.SNAP: "snap",
	LaneCar.LaneHelp.STRAIGHT: "straighten",
	LaneCar.LaneHelp.OFF: "off",
}
const LANE_HELP_TEXTS := {
	LaneCar.LaneHelp.SNAP: "Let go, and the car moves into the nearest lane.",
	LaneCar.LaneHelp.STRAIGHT: "Let go, and the car drives straight on, also between two lanes.",
	LaneCar.LaneHelp.OFF: "Let go, and the car keeps going the way it points. Steer back yourself.",
}

var _before_settings: Control

@onready var shade: ColorRect = $Shade
@onready var start_screen: Control = $Shade/Start
@onready var pause_screen: Control = $Shade/Pause
@onready var settings_screen: Control = $Shade/Settings
@onready var results_screen: Control = $Shade/Results
@onready var best_label: Label = %Best
@onready var results_label: Label = %ResultsText
@onready var lane_help_button: Button = %LaneHelp
@onready var lane_help_text: Label = %LaneHelpText
@onready var vibration_button: Button = %Vibration


func _ready() -> void:
	%Play.pressed.connect(play_pressed.emit)
	%Continue.pressed.connect(continue_pressed.emit)
	%Restart.pressed.connect(play_pressed.emit)
	%Again.pressed.connect(play_pressed.emit)
	%PauseMenu.pressed.connect(main_menu_pressed.emit)
	%ResultsMenu.pressed.connect(main_menu_pressed.emit)
	%StartSettings.pressed.connect(show_settings)
	%PauseSettings.pressed.connect(show_settings)
	%Back.pressed.connect(go_back)
	lane_help_button.pressed.connect(lane_help_pressed.emit)
	vibration_button.pressed.connect(vibration_pressed.emit)
	close()


func _notification(what: int) -> void:
	# The back button or back gesture of the phone.
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_node_ready():
		if start_screen.visible:
			get_tree().quit()
		else:
			go_back()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not start_screen.visible:
		go_back()
		get_viewport().set_input_as_handled()


func close() -> void:
	_show(null)


func show_start(best: int) -> void:
	best_label.text = "Best score: %d" % best if best > 0 else "Hold a side to steer. Hold both to drift."
	_show(start_screen)
	%Play.grab_focus()


func show_pause() -> void:
	_show(pause_screen)
	%Continue.grab_focus()


func show_settings() -> void:
	_before_settings = start_screen if start_screen.visible else pause_screen
	_show(settings_screen)
	lane_help_button.grab_focus()


func show_results(text: String) -> void:
	results_label.text = text
	_show(results_screen)
	# Tapping anywhere next to the buttons also drives again.
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE


func show_choices(settings: GameSettings) -> void:
	lane_help_button.text = "Lane help: %s" % LANE_HELP_NAMES[settings.lane_help]
	lane_help_text.text = LANE_HELP_TEXTS[settings.lane_help]
	vibration_button.text = "Vibration: %s" % ("on" if settings.vibration else "off")


## One step back, from wherever the player is. While driving that means pause.
func go_back() -> void:
	if settings_screen.visible:
		if _before_settings == start_screen:
			_show(start_screen)
			%StartSettings.grab_focus()
		else:
			_show(pause_screen)
			%PauseSettings.grab_focus()
	elif pause_screen.visible:
		continue_pressed.emit()
	elif results_screen.visible:
		main_menu_pressed.emit()
	elif not start_screen.visible:
		pause_pressed.emit()


func _show(screen: Control) -> void:
	for each: Control in [start_screen, pause_screen, settings_screen, results_screen]:
		each.visible = each == screen
	shade.visible = screen != null
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
