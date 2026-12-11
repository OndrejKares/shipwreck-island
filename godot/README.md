# Shipwreck Island (Godot version)

The same calm building game as the Roblox version, as a standalone Windows
game: no internet, no accounts, no chat. Take the shipwreck apart, carry the
wood and cloth to the build sites, and build houses for the crew.

The Roblox version in `../src` is untouched. Everything for Godot lives in this
`godot/` folder.

## Play it from Godot (first time)

1. Download **Godot 4** from https://godotengine.org/download/windows/
   Pick the normal **Godot Engine** download, not the ".NET" one.
2. Unzip it somewhere, for example `C:\Godot\`. There is nothing to install:
   double-click `Godot_v4.x-stable_win64.exe` to start it.
3. In the Project Manager, click **Import**, browse to this repository's
   `godot` folder, pick `project.godot`, and click **Import** (or **Import & Edit**).
4. The first time, Godot spends a few seconds importing. That's normal.
5. Press **F5** (or the ▶ Play button at the top right). The island is built
   when the game starts, so the editor view is empty until you press Play.

## Controls

| What | Keyboard and mouse | Game controller |
| --- | --- | --- |
| Walk | WASD or arrow keys | Left stick |
| Jump | Space | A |
| Use (pick up, add to a house) | E | X |
| Take apart a wreck piece | Hold E | Hold X |
| Drop what you carry | G, or the Drop button | B |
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

The island saves by itself every minute, when a house is finished, and when the
game closes. The save is `%APPDATA%\ShipwreckIsland\save.json` (paste that in the
File Explorer address bar to find it). To start over, use **Esc > Start a new
island**, or delete that file.

## Code layout

```
project.godot        Godot project settings
main.tscn            the only scene; everything is built by scripts
export_presets.cfg   the Windows export settings
scripts/
  config.gd          all the numbers: materials, recipes, hold times, crew names
  main.gd            the game: wreck, carrying, building, crew, saving
  island_builder.gd  builds the island (port of tools/IslandGenerator.luau)
  mesh_kit.gd        helpers to make low-poly parts and triangle meshes
  player.gd          walking, jumping, camera, carrying
  character.gd       the blocky person used for the player and the crew
  sailor.gd          a crew member who walks to their new house
  build_site.gd      a build site and the house it turns into
  item.gd            a loose plank or cloth bundle
  hud.gd             on-screen text, Drop button, Esc menu
  save_game.gd       save and load the JSON file
```

To change the game, open a `.gd` file in VS Code or in Godot's Script tab, save,
and press F5 again. Balance lives in `scripts/config.gd`; the island's layout
(paths, build sites, wreck position, seed) is at the top of
`scripts/island_builder.gd`.

When Godot opens the project it may add small `.uid` files next to the scripts.
That's normal; commit them.
