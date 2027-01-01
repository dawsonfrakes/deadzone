# DeadZone

A last-one-standing match as a gamemode for Graybox. Up to 190 drop over Rill County, search its houses, drive its cars, and keep ahead of the gas. Bots fill the empty places.

1. Get `deadzone.zip` from the [latest release](https://github.com/dawsonfrakes/deadzone/releases/latest).
2. Open the zip, and drag the folder `deadzone` into `%LOCALAPPDATA%\Gbox\gamemodes`, or `~/.local/share/Gbox/gamemodes` on Linux. In the menu, **Start New Game** has a button **Folder** above the gamemodes that opens it.
3. Play it on the map `blank`. It brings its own county.

Only whoever starts the game needs these files. Those who join get everything from there.

| Key | |
| --- | --- |
| Shift, Space, C, Z | run, jump, crouch, lie down |
| Mouse, R | fire and aim, reload |
| 1 2 3, 4, 5 | weapons, hands, binoculars |
| F, Tab, M | use, pack, map |
| Q, E | bandage, medkit |
| T, Alt | camera, look around |
| K, J, L | engine, horn, siren |
| G, Y, O | keep going, emotes, hide the display |
| P | the match, for admins |

**Running a match.** Whoever runs the server is an admin, and the page on **P** opens by itself on the airfield: kind of match, how many bots, who is on which team, who only watches, and START. Nothing starts before an admin says so, unless you choose BY ITSELF. Admins can make others admins there, or type `admin Name` in the console.

**Watching.** When you are out, or only watch: the mouse buttons go to the next and the previous player, T changes between behind them, through their eyes and flying freely (Space and C go up and down, Shift is faster).

`world/`, `look/` and `sounds/` are made by the scripts in `.pack`, which the engine skips. The models, pictures, movements and the county were made for this package, with public domain recordings and motion capture: [SOURCES.md](SOURCES.md) lists them all.

License: [MIT](LICENSE)
