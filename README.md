# Shipwreck Island (Godot version)

A calm building game for Windows, made with Godot 4: no internet, no accounts,
no chat. Take the shipwreck apart, carry the wood, cloth, rope and glass to the
build sites, and build houses for the crew.

## The houses

Every build site has its own house, built step by step. Each thing you bring
makes one more part pop into place, and the next part waits as a see-through
ghost. Floating pictures above the site show what to bring next (a plank "x3",
a glass pane "x2"...), so it works without reading.

| Site | House | Steps |
| --- | --- | --- |
| 1 (nearest the beach) | Sail tent | Poles (3 wood), Ropes (2 rope), Sail roof (4 cloth), Lantern (1 glass) |
| 2 | Log cabin | Floor (3 wood), Walls and windows (6 wood, 2 glass), Roof (4 wood) |
| 3 | Lookout tower | Legs (4 wood), Floor and ladder (3 wood, 2 rope), Little room (4 wood, 2 glass), Roof and flag (3 cloth) |

Materials: brown planks (Wood), white bundles (Cloth), yellow coils (Rope) and
blue panes (Glass). The wreck has lanterns, a crate of bottles and the
captain's window for glass, and rope coils, an anchor and a rope ladder for
rope, plus a rowboat, the ship's wheel, a treasure chest and the flag.
The amounts are in `scripts/config.gd`.

## The workshop and the tools

Next to the camp there is one more build: the **Workshop** (a workbench, 4
posts and a roof: 7 Wood and 1 Rope). Once it stands, its workbench makes
tools. The next tool waits on the bench as a glowing golden ghost, with
floating pictures of what to bring. When everything is there, a treasure chest
pops up, the tool jumps out with confetti and flies to you.

Building houses unlocks the tools. The picture board beside the workshop shows
them all: a dark shadow while locked (the little houses next to each row show
how many houses unlock it), see-through when you can make it, and in color with
a gold star once it's yours.

| Houses built | Tool | Needs | What it does |
| --- | --- | --- | --- |
| 1 | Wheelbarrow | 3 Wood, 1 Rope | Carry 3 things at once |
| 1 | Hammer | 2 Wood | Everything you bring counts twice (bonk!) |
| 2 | Magnet | 1 Glass, 1 Rope | Loose things nearby fly to you (not the ones you put down) |
| 2 | Fishing rod | 1 Wood, 2 Rope | Hook the barrels and crates floating in the sea |
| 3 | Raft | 6 Wood, 2 Rope, 2 Cloth | Sail from the pier to the little island |

Barrels and crates keep floating in from the sea and wash up on the beach by
themselves, so there is always more to build with, even once the wreck is gone.

On the little island there is a small washed-up boat to take apart (with extra
rope, glass and cloth) and a **parrot**. It flies to another palm tree when you
come close; after three times it gets tired and lands on the old stump, and you
can catch it with E. Then it rides on your shoulder, and every so often flies
off and brings you something.

(It started as a Roblox game; that version is still in the git history before
the "Remove the Roblox version" commit.)

## Play it from Godot (first time)

1. Download **Godot 4** from https://godotengine.org/download/windows/
   Pick the normal **Godot Engine** download, not the ".NET" one.
2. Unzip it somewhere, for example `C:\Godot\`. There is nothing to install:
   double-click `Godot_v4.x-stable_win64.exe` to start it.
3. In the Project Manager, click **Import**, browse to this repository's
   folder, pick `project.godot`, and click **Import** (or **Import & Edit**).
4. The first time, Godot spends a few seconds importing. That's normal.
5. Press **F5** (or the ▶ Play button at the top right). The island is built
   when the game starts, so the editor view is empty until you press Play.

## Controls

| What | Keyboard and mouse | Game controller |
| --- | --- | --- |
| Walk | WASD or arrow keys | Left stick |
| Jump | Space | A |
| Use (pick up, add to a house, fish, sail, catch the parrot) | E | X |
| Take apart a wreck piece | Hold E | Hold X |
| Drop what you carry (one at a time) | G, or the Drop button | B |
| Turn the camera | Drag with the mouse | Right stick |
| Zoom | Mouse wheel | |
| Menu (new island, quit) | Esc | Start |
| Full screen | F11 | |
| Hide the help box | F1 | |

## Make a Windows .exe with a desktop shortcut

1. In Godot: **Editor > Manage Export Templates... > Download and Install**.
   (Once per Godot version. It's a big download.)
2. **Project > Export...** The "Windows Desktop" preset is already there.
3. Click **Export Project...**, pick a folder (for example make
   `Documents\Shipwreck Island`), keep the name `ShipwreckIsland.exe`,
   untick **Export With Debug**, and click **Save**.
4. In that folder, right-click `ShipwreckIsland.exe` > **Show more options** >
   **Send to > Desktop (create shortcut)**.
5. Windows may say "Windows protected your PC" the first time, because the game
   isn't signed. Click **More info > Run anyway**.

The .exe is the whole game; you can copy it to another PC on a USB stick.

## Saving

The island saves by itself every minute, when a house or tool is finished, and
when the game closes. Saves from older versions still load. The save is `%APPDATA%\ShipwreckIsland\save.json` (paste that in the
File Explorer address bar to find it). To start over, use **Esc > Start a new
island**, or delete that file.

## Code layout

```
project.godot        Godot project settings
main.tscn            the only scene; everything is built by scripts
export_presets.cfg   the Windows export settings
scripts/
  config.gd          all the numbers: materials, houses, workshop, tools, crew names
  main.gd            the game: wreck, carrying, building, crew, saving
  island_builder.gd  builds the island from a seed, the pier and the little island
  mesh_kit.gd        helpers to make low-poly parts and triangle meshes
  player.gd          walking, jumping, camera, carrying
  character.gd       the blocky person used for the player and the crew
  sailor.gd          a crew member who walks to their new house
  build_site.gd      a build site, and the house and workshop shapes it builds step by step
  workshop.gd        the workbench that makes tools, and the picture board
  tool_models.gd     the look of the tools, the parrot and the treasure chest
  sea_loot.gd        barrels and crates floating in the sea
  raft.gd            the raft that sails to the little island
  parrot.gd          the parrot: catching it, and its trips for presents
  sounds.gd          little sound effects, made by code
  item.gd            a loose plank, cloth bundle, rope coil or glass pane
  hud.gd             on-screen text, Drop button, Esc menu
  save_game.gd       save and load the JSON file
```

To change the game, open a `.gd` file in VS Code or in Godot's Script tab, save,
and press F5 again. Balance lives in `scripts/config.gd`; the island's layout
(paths, build sites, wreck position, seed) is at the top of
`scripts/island_builder.gd`.

When Godot opens the project it may add small `.uid` files next to the scripts.
That's normal; commit them.
