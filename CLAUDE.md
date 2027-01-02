# Traffic Game

Endless traffic driving game in Godot 4.7.1 (GDScript, mobile renderer). Android phone first, PC for development. `README.md` explains the game and the folders.

## Commands

```
godot --headless --path . --import                              # after adding or changing files
godot --headless --path . -s res://tests/lane_run_check.gd      # all checks
```

Add `-- rules` or `-- runs` to run one half. The halves can run at the same time.

## How the code works

- The car stays at z = 0 and the world moves towards it. Positions along the road are a `distance` in metres from the start. This keeps very long runs accurate.
- `lane_run.gd` calls `step(delta)` on each part, in order: car, road, traffic, drops, tyre marks. Nothing moves by itself, so the checks can play the game faster than real time.
- Contact is simple box overlap in `lane_traffic.gd` and `lane_drops.gd`. There is no physics.
- Lane 0 is the middle lane, and lanes never move sideways. Only the edges of the road do.
- `menus.gd` only shows screens and passes on what the player picked. `lane_run.gd` decides what happens.
- Numbers that change how the game feels are `@export` values at the top of each script.

## Rules of the game

- There is always a way through: every row leaves a lane open, at most one lane away from the last open one.
- A trick always gives a warning first, with enough time to react.
- Only hitting the back of a vehicle ends a run.
- Nothing depends on colour alone. It also has a shape, a word, movement or clearly different brightness.
- Everything has to work upright and sideways, by touch and with keys.

## Working here

- Work on a branch and open a pull request. Never push to `main`. Only the owner merges.
- Start commit and pull request titles with `feat:`, `fix:`, `docs:`, `ci:`, `build:` or `chore:`.
- Every change to the rules gets a check in `tests/lane_run_check.gd`. Update `EXPECTED_CHECKS` too. Confirm that a check for a bug fails before the fix.
- Checks can't see. After changing how something looks, also look at pictures of it, upright and sideways.
- The repository is public. Keep personal details, keys and signing files out of it.
- Add new models, sounds and fonts to `CREDITS.md` with their license. Commit the `.import` file with each one.
- Say what was not tested.
