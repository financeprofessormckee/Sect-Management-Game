# Sect Management Game

Govern a sect of immortal cultivators in a faux Holy Roman Empire. You are the Sect Master, with five elders who each want a larger budget, two currencies, and disciples who age, advance, grumble and leave.

**Play it:** https://financeprofessormckee.github.io/Sect-Management-Game/

This is the first playable piece of a larger game, and the title is a working one. The design is tuned for about 30 years of play, and nothing marks the end. It runs in a browser on a computer. The screens are too wide for a phone. The first visit downloads about 10 MB.

This is an **early demo**. [Tell me what you think](https://github.com/financeprofessormckee/Sect-Management-Game/issues), above all where you were bored, confused or stuck.

## How to play

1. Read the **Yearly report**.
2. On the **Budget** tab, decide what each hall gets, what each rank of disciple is paid, and how many recruits to take.
3. Look over your elders and disciples on the **Roster** tab.
4. Choose **End the year**.

Your elders explain the rest over the first three years. Each of them wants something, so weigh what they say.

If enough elders lose patience with you, they vote you out.

## No saves yet

The demo cannot save. Closing or reloading the tab ends your game.

## Known problems

- The names of people and houses are placeholders.
- There is no story yet.
- Running the sect passively ends in debt after about 25 years.
- Contribution points lose value late in the game.
- The screens are bare.

## Privacy

The game has no accounts, ads or analytics, and it sends nothing from your browser. GitHub hosts the page and receives the usual visitor information, such as your IP address.

## How it was made

The code was written with AI coding agents in [Godot](https://godotengine.org) 4.6.

## Run it from the source

1. Install [Godot 4.6.2](https://godotengine.org/download/archive/4.6.2-stable/), the standard version.
2. Download or clone this repository.
3. Open `project.godot` in Godot and press F5.

The web version in `docs/` needs a web server and won't run if you open `index.html` from a folder.

## Tests

After the first import (`godot --headless --path . --editor --import`), run:

```
godot --headless --path . --script res://tests/run_tests.gd
```

Expect `TOTAL: 80 passed, 0 failed`. To watch a scripted player for 30 years, run `res://tests/agent/playtest.gd` the same way with `-- --strategy=steward --seed=1`.

## Contributing

Bug reports and playthrough notes are welcome as issues. Please open an issue before changing rules or numbers. [AGENTS.md](AGENTS.md) explains how the code is arranged and what must stay true.

## Permissions

The game is free to play. See [LICENSE.md](LICENSE.md) for what you can share and what needs permission, and [THIRD_PARTY.md](THIRD_PARTY.md) for the software it includes.
