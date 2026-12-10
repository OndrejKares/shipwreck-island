# Shipwreck Island

A calm solo building game: take apart your shipwreck and use the pieces to build
homes for the crew. Scripts live here and sync into Roblox Studio with
[Rojo](https://rojo.space). The island, models and lighting live in Studio.

## Working on it

1. Open the place in Roblox Studio (the published game, or your local `.rbxl`).
2. In a terminal in this folder, run `rojo serve`.
3. In Studio, open the Rojo plugin and click **Connect**. Scripts from `src/` now
   appear in the game and update every time you save a file.

Place files (`*.rbxl`, `*.rbxlx`) are not in git. Back up the island by
publishing it to Roblox (File > Publish to Roblox) or saving the place file
somewhere safe.

## Building the island

The island map is made by a one-shot tool, `tools/IslandGenerator.luau`. It never runs
during the game. Rojo puts it in **ServerStorage > Tools**, and you run it yourself:

1. Connect Rojo (see above) so the tool appears in ServerStorage > Tools.
2. In Studio, open **View > Command Bar**.
3. Paste this line into the Command Bar and press Enter:

   ```lua
   require(game.ServerStorage.Tools.IslandGenerator:Clone())()
   ```

4. Wait a few seconds. The Output window (View > Output) says
   `[IslandGenerator] Done ...` and the camera jumps to the beach.
5. Press **Play** to try it, then **File > Save** (or Publish) to keep the island.

It builds Workspace > Island (low-poly ground, paths, lake, sea, mountains, trees,
the wreck and 3 build sites), the `CrewStart` part, and the lighting and mist.
Running it again replaces what it made before, so you can change a number at the top
of the file (for example `Seed`, `TreeCount` or the build site positions) and run it again.

Your old map pieces (Baseplate, old wreck pieces, build sites, CrewStart, SpawnLocation,
Sky) are not deleted. They are moved to **ServerStorage > OldMap**, so you can drag
anything back.

## Code layout

```
src/
  shared/             -> ReplicatedStorage.Shared (server + client)
    Config.luau       materials, recipes, hold times, crew names
    Remotes.luau      RemoteEvents in one place
  server/             -> ServerScriptService.Server
    init.server.luau  main script: loads the save, starts the services
    DismantleService  tagged wreck pieces -> item drops
    CarryService      pick up, hold, drop items
    BuildService      build sites, recipes, finished buildings
    CrewService       crew NPCs walking to their new house
    SaveService       DataStore save and load
    SaveId            stable ids for pieces and sites (used by saving)
  client/             -> StarterPlayer.StarterPlayerScripts.Client
    init.client.luau  UI: what you're carrying, drop button, messages
tools/                -> ServerStorage.Tools (never runs in the game)
  IslandGenerator     builds the island map, run it from the Command Bar
```

All numbers live in `Config.luau`. The server decides everything; the client only
shows UI and sends requests.

## What to set up in Studio

Everything works with plain placeholder parts. Real models are optional and can
come later.

| What | Where | How |
| --- | --- | --- |
| Wreck pieces | Anywhere in Workspace | A Part (or Model) with the tag `Dismantle`, and attributes `Material` = `Wood` or `Cloth` (string) and `Amount` = e.g. `3` (number). Optional: `HoldTime` (number, seconds). Keep pieces **Anchored**. |
| Build sites | Workspace | A flat, anchored Part with the tag `BuildSite` and attribute `Recipe` = `SmallHouse` (string). Its **Front** face is where the door goes. Make it see-through (e.g. Transparency 0.6) as a ghost outline. |
| Crew start | Workspace | A part named `CrewStart` near the wreck. Placeholder sailors appear next to it. |
| Crew (optional) | Workspace > folder `Crew` | Rigs from Avatar > Rig Builder, each named after a sailor. If the folder is empty, placeholder sailors from `Config.Crew.PlaceholderNames` are used. |
| House model (optional) | ServerStorage > folder `Buildings` | A Model named `SmallHouse`, pivot at the bottom center of the floor, door on the Front side. Without it, a simple block house is built. |
| Item models (optional) | ServerStorage > folder `Items` | A single Part or MeshPart named `Wood`, and one named `Cloth`. Without them, small colored blocks are used. |

Game settings:

- **Game Settings > Places:** set Max Players to 1 (solo game).
- **Game Settings > Security:** turn on "Enable Studio Access to API Services" so saving works
  while testing in Studio (the game must be published first). Without it the game still runs
  and only warns that it can't save.

Tags: select a part, then use the **Tags** section at the bottom of the Properties
window (or Model tab > Tag Editor). Attributes: Properties window > **Attributes** > `+`.

## Testing saves from scratch

Change `Config.Save.DataStoreName` (for example to `ShipwreckIsland_test2`) to start
with a fresh island.
