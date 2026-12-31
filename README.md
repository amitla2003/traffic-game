# Traffic Game

An endless drive through busy traffic in a toy city, by Amit. The car speeds up by itself. You weave between lanes, drift, and try to last as long as you can.

The name is temporary, and the game is still a prototype. It is made with [Godot](https://godotengine.org) 4.7.1, for Android phones first and for the PC.

![The car drifting between lanes, with a garbage truck and powerups ahead](docs/images/drift.jpg)

## How to play

| | Phone | PC |
|---|---|---|
| Steer | Hold the left or right side of the screen | Left / right arrow, or A / D |
| Drift | Hold one side, then add the other | Hold one key, then add the other |
| Pause | Pause button or back | Esc |
| Drive again after a crash | Tap | Enter |
| Change lane help | Settings | L, or settings |

- **Points:** you get them for distance, drifts and passing close to other vehicles. Doing these in a row builds a combo.
- **Crashing:** hitting the back of a vehicle ends the run. Scraping one costs speed and points.
- **Lanes** come and go. Signs, arrows and cones show where one ends.
- **Garbage trucks** throw trash to avoid and powerups to collect: a shield, turbo and double points.
- **Fire trucks** spray water that makes the road slippery.
- **Some cars change lanes.** They signal first.

## Running it

1. Install Godot 4.7.1.
2. Open this folder in Godot. The first time, it needs a moment to import the models.
3. Press **F5**.

## Checking it

The checks play the game without a screen and test its rules. They also run on GitHub for every pull request.

```
godot --headless --path . --import
godot --headless --path . -s res://tests/lane_run_check.gd
```

## Where things are

| Folder | What's in it |
|---|---|
| `scenes/lane_run.tscn` | The game. `scenes/menus.tscn` has the start, pause, settings and results screens |
| `scripts/` | The code. `lane_run.gd` ties everything together |
| `tests/` | The checks |
| `assets/` | Models, see [the credits](CREDITS.md) |

`scenes/game.tscn` is the first prototype, with the road-generator add-on. The current game doesn't use it.
