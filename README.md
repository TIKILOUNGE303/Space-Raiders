# Space Raiders

A Roblox space game: build a ship from parts, fly out to loot the asteroid belt, and get your haul home safely. Raiding other players comes later.

The full design is in [docs/GDD.md](docs/GDD.md).

## What works right now (first playable)
- Your own **space station** in orbit above a planet. It's saved and loaded with your progress, and you can paint it.
- A **ship builder** on your hangar pad: snap parts onto a 3D grid, with live **Speed / Power / Toughness** bars and star ratings.
- **Flight:** heavier ships are slower, and you need reactors to power your engines.
- **Loot crates** on the asteroids: materials, seeds, crystals and rare blueprint chips.
- Three drag-and-drop **grids**: your **bag** (20 slots on foot, grows at levels 10/25/40), your **ship hold** (30 slots with the starter cargo pod, plus a **safe slot** that can't be stolen) and your station **vault**.
- At your **storage bay** you can sell, store things in the safe vault, and learn blueprints.
- **Buy blueprints** with coins in the builder to unlock better parts.

---

## Setup, step by step (first time)

You need: **Roblox Studio**, **Visual Studio Code** (free) and this project on your computer.

### 1. Get the project onto your computer
1. Install **GitHub Desktop**: https://desktop.github.com and sign in.
2. Choose **File > Clone repository**, pick `space-raiders` and click **Clone**.
   Remember the folder it's saved in.

### 2. Install VS Code and the Rojo extension
1. Install **Visual Studio Code**: https://code.visualstudio.com
2. Open VS Code, click the **Extensions** icon on the left (four squares), search for **Rojo** and install **"Rojo - Roblox Studio Sync"**.
3. In VS Code choose **File > Open Folder…** and open the `space-raiders` folder.

### 3. Install the Rojo plugin into Roblox Studio
1. In VS Code press **Ctrl+Shift+P** (Mac: **Cmd+Shift+P**), type **Rojo: Open menu** and press Enter.
2. Click **Install Roblox Studio plugin**. Restart Studio if it's open.

### 4. Connect Studio to the code
1. Open **Roblox Studio** and create a new **Baseplate** place. Delete the `Baseplate` part and the `SpawnLocation` in Workspace (the game builds its own world).
2. In VS Code, open the Rojo menu again (**Ctrl+Shift+P > Rojo: Open menu**) and click **default.project.json** to start the server.
3. In Studio, open the **Plugins** tab, click **Rojo**, then **Connect**.
   The code now shows up in Studio, and any change you save in VS Code appears in Studio straight away.

### 5. Turn on saving (important)
In Studio: **File > Game Settings > Security >** turn on **Enable Studio Access to API Services**.
(You have to publish the place first with **File > Publish to Roblox**.) Without this the game still runs, but your progress won't save.

### 6. Play
Press **Play** (F5) in Studio.

---

## How to play
| | |
|---|---|
| **Hangar console** (left of the pad) | Opens the ship builder |
| **Launch console** (right of the pad) | Launches your active ship |
| **Builder** | Drag a part from the list onto the pad (or click/tap the pad, or tap the big **PLACE** button). Drag a placed part to move it. **R** rotates, **X** deletes, right-drag (or one-finger drag on a phone) looks around, scroll zooms |
| **Builder shortcut** | **B** near your hangar |
| **Flying** | **W/S** thrust, **A/D** turn, **Space/Ctrl** (or **E/Q**) up and down, **F** leaves the seat (near your hangar it docks the ship and puts you on the deck) |
| **Getting back in** | Fly over with your booster pack and press **E** at the cockpit |
| **Booster pack** | Jump, then **hold Space** to fly. Fuel refills when you land |
| **Loot crates** | Fly or walk up to one and hold **E** |
| **Inventory (bag, ship, vault)** | Press **C** or tap **Bag**. Drag items between grids. |
| **Storage Bay terminal** | Stand at it to use the vault, sell and stash. The ship hold only opens next to your ship. |

Building tips: parts must touch the cockpit chain, engine exhausts (the back) must stay clear, and you need a reactor to power your engines.

---

## Using the Blender models
The game draws every part out of Roblox parts until you import the real models. Importing is
optional and can be done a few at a time: any part without a model keeps the drawn look.

1. Download **`Import_T1_first.zip`** from the project files (ship-parts folder) and unzip it.
   It has the tier 1 version of every part. All FBX files are in its `fbx` folder (renders are
   in `renders`). Later tiers are in the other zips
   (`Parts_SP_roblox.zip`, `Hulls_SM_all_sizes_roblox.zip`, `Engines_SM_all_sizes_roblox.zip`,
   `Cockpits_all_lines_roblox.zip`).
2. In Studio: **Avatar tab > Import 3D**. Select **all** the FBX files at once (Ctrl+A in the
   file window); they line up in the import queue. Turn **off** "Merge meshes" (keep each part
   separate), then click **Import All**. (Roblox docs: https://create.roblox.com/docs/art/modeling/3d-importer)
3. In the **Explorer**, find **ReplicatedStorage**. If there's no Folder named **`PartModels`**,
   right-click ReplicatedStorage > Insert Object > Folder and rename it `PartModels`.
4. Select all the imported models in Workspace and drag them into `PartModels`. **Don't rename
   them** (e.g. `Hull_SM_Large_T1`, `Cockpit_1Seat_SM_T1`). The game matches parts by name.
5. Save the place (File > Save to Roblox). Press Play: the builder and ships now use the models.

If parts still look like simple stand-ins, check the builder's stats panel (gold text) or the
Output window (`[PartModels] 3D models found for X of Y`). It names an example model it looked
for. The server also moves matching models left in Workspace into `PartModels` when you press
Play, and accepts names in any upper/lower case. Until models are imported, each design line
gets a small stand-in touch (Rocket Age bands, Neon Nova glowing edges, Cosmic Critter bumps,
Space Shark fin) so the lines can be told apart.

The game recolors them through the `_Main / _Accent / _Trim / _Light` pieces, shows `_Glass`
canopies as tinted glass, and hides `_Bounds`. Seats are added by the game, so cockpits work
with or without a model.

## Changing the game
All tuning lives in `src/shared/Config/`:
- `Parts.luau`: every ship part (sizes, weight, thrust, power, prices) and the free starter ship
- `Items.luau`: loot and materials (shapes, stack sizes, sell values) and what crates drop
- `Game.luau`: grid size, flight feel, world layout and progression numbers
- `Station.luau`: station modules and paint colors

## For developers
- Code layout: `src/shared` (used by both sides), `src/server` (game rules and saving), `src/client` (UI, builder, flight).
- Logic tests (no Roblox needed): download the `luau` CLI from https://github.com/luau-lang/luau/releases and run `python3 tests/run.py path/to/luau`.
- CLI install (optional): with [Rokit](https://github.com/rojo-rbx/rokit) run `rokit install`, then `rojo serve`.
