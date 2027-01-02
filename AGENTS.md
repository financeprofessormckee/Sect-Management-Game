# Working on Sect Management Game

Read [README.md](README.md) first for how the game is played and tested. If you are testing as a first-time player, stop there and play.

## How the code is arranged

| Path | What it holds |
| --- | --- |
| `sim/config.gd` | Every number that can be tuned |
| `sim/` | The simulation. It never touches the screen. |
| `main.gd` | The three screens |
| `tests/` | Headless tests |
| `docs/` | The web version, built by the owner |

## Rules

- Rules live in `sim/`, never in `main.gd`.
- The generator in `state["rng"]` is the only source of chance once a game starts. The map layout is drawn once from its own generator, built from the same seed.
- The ledger must balance every year: opening, plus income, less expenses, plus financing, equals closing.
- Older saves must still load. When a rule adds something to the state, read it with `.get()` and a default, or fill it in from `upgrade` in `sim/save.gd`. Keep `tests/saves/format_1.json` as it is: it stands for the saves players already have.
- A script that opens `main.tscn` sets `save_dir` to `""` first, so it leaves real saves alone.
- Names and numbers are not settled, so suggestions are welcome as issues.
- The license is changed by the owner.
- Some comments cite design documents (ROADMAP, DESIGN and others) that aren't in this repository. Ask in an issue if you need what one says.
- Leave `docs/` out of pull requests. The owner rebuilds it after merging.
- Add no analytics, accounts or network calls.
- Use only characters that Godot's default font can draw. A browser has no other fonts to borrow from, so anything else shows as an empty box.

## Before you submit

Run the tests listed in the README and report the results. If you changed a screen, open it in Godot and look at it.
