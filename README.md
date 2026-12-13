# Space Raiders

A Roblox space game: build a ship from parts, fly out to loot the belt, moons and crash sites, raid other players, and get your haul home safely.

The full design is in [docs/GDD.md](docs/GDD.md).

## What's in the game
- Your own **space station** in orbit, saved with your progress. Paint it at the UPGRADES console or workshop terminal ("Paint Station" prompt), and grow it with **station modules** (hangar, storage bay, workshop, armory, farm, defense, command center), each with 5 tiers.
- A **ship builder** on your hangar pad: snap parts onto a 3D grid with live **Speed / Power / Toughness** bars. Building or rebuilding costs **materials** (the starter ship is free).
- **Flight and ship weapons** (lasers, missile pods). Ships have health: a destroyed ship explodes, its cargo floats out in crates plus 1 random part of the ship, and you rebuild from your saved design.
- **Places to loot** with refilling crates: derelict wrecks in the belt, an outpost on the Grey Moon, a **Crystal Cave** on the Red Moon, **Alien Ruins** on the Blue Moon, a mining camp and cave on the planet **Ember**, and a frozen wreck on the Ice Moon. Crystal deposits can be mined.
- **Crash-site events:** every few minutes a ship crashes in the belt. Everyone is told, and the first to grab its **Legendary Cache** wins.
- **Guardian drones** protect every place and crash site. Shoot them with ship weapons or your on-foot gear for loot.
- **On-foot gear:** a loadout of **2 weapons + 1 gadget** in your tool bar. Weapons: Blaster, Scatter Blaster, Energy Sword. Gadgets: Shield Bubble, Scanner Pulse. Your **booster pack** has tiers too (more fuel, climb and speed). Everything goes T1 to T6. Open **Gear** to equip; buy and upgrade at the **Armory** module (each Armory tier allows gear one tier higher).
- **Custom base:** every module can be styled in any of the 5 design lines (Star Patrol, Rocket Age, Neon Nova, Cosmic Critter, Space Shark) and gets bigger and fancier each tier. Move modules between spots and move storage crates around the deck.
- **Workshop:** craft materials up a tier, **research** found parts into blueprints (timed, can be stolen while on the bench), scrap parts, and upgrade your blaster.
- **Farm:** plant seeds, harvest grown plants to sell. Fully grown plants can be stolen.
- **Raiding:** steal from other players' farms, workshop benches, parked ships and storage crates. The first theft starts a 90 second raid window, then the victim gets a 10 minute shield. **Turrets** shoot raiders. New players (under level 3) are protected.
- **Farther = better loot:** Mars and the stations are the home area. Crates get better the farther out you fly (belt a little, moons more, Ice Moon and Ember most): extra items, better materials, higher-tier parts and Blueprints. Crash sites keep the gold cache plus 7 common crates.
- **Storage crates** you place around your station (S/M/L), with locks and alarms.
- **Interstellar Market:** 3 random blueprints for crystals, new ones every 2 hours. The **trader** buys Blueprints you already know.
- **Parties** of up to 4: partners can't raid or shoot each other, ride in each other's ships, and show on the compass.
- Drag-and-drop **bag** (20 slots, grows with level, 1 personal safe slot), **ship hold** (30 + safe slot), and station **vault**. A **compass** at the top points to your base, your ship, events, places and party partners.

### How to try each part (in Studio)
Tap **Test Kit (Studio)** on the left menu first: it gives 5000 coins, 300 crystals, level 5, materials, seeds, a found part and Blueprints. (The button only shows in Studio.) In Studio, research and farming run 10x faster and the first crash site comes after 45 seconds.

| To try | Do this |
|---|---|
| Build pads | You spawn on the round centre deck. Walk onto a green pad at the end of a walkway and pick what to build: Hangar first, then Storage Bay, then anything on any free pad. Each module's yellow pad upgrades, restyles, moves or paints it. |
| First-time guide | A new player sees one step at a time under the compass (Hangar, Storage, launch, open a loot box, store the loot). **Help** on the menu shows it again. |
| Station modules | Walk to the **UPGRADES** console in front of the command spire (or tap **Upgrade Base**). Upgrade modules, build Defense. |
| Workshop | Walk to the **WORKSHOP** terminal. Craft materials, research the found part, open the **Gear Locker**. |
| Gear | Tap **Gear** on the left menu to set your 2 weapons + 1 gadget. Buy/upgrade at the Armory terminal. Use them from the tool bar (1, 2, 3 on PC). Shield blocks damage, Scanner shows loot, players and drones. |
| Base styles | In the Station window, tap **Style** on a module to switch its design line, **Move** to change its spot. Upgrades make it bigger. |
| Paint | **Paint Station** prompt at the UPGRADES console or the workshop terminal. |
| Farm | Walk to a farm plot and press **Plant** with seeds in your bag. Come back for **Harvest**. |
| Market and trader | Walk to the purple **MARKET** console next to UPGRADES. Buy a blueprint with crystals, sell Blueprints. |
| Storage crates | In the Station window, scroll to **Storage Crates** and buy one. Its prompt opens a crate column in your bag window. |
| Loot places, caves, drones | Fly toward the names on the compass. Drones float above each place; hold left click (or tap) with the blaster in your hand to shoot them. |
| Crash site | Wait for the "A ship is crashing" message, follow the red **CRASH SITE** marker, hold **Grab** on the gold cache. |
| Ship death | Get shot down by drones or turrets, or by a friend. Your cargo drops in crates; rebuild at the hangar (it costs materials). |
| Raiding and parties | **Test > Clients and Servers**, 2 players. Press **Party** to invite each other, or stay strangers and steal from each other's grown farm plants, workshop bench, parked ship or crates (use their prompts; **R** on PC). Newbie protection is off in Studio. |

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
| **Flying** | **W/S** thrust, **A/D** turn, **Space** or **E** up, **Q** down, **F** leaves the seat (near your hangar it docks the ship and puts you on the deck) |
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

## World models and item icons (optional)
The art thread's **`WorldAssets_all_roblox.zip`** (in the project files, ship-parts folder) has
drones, blasters, booster packs, loot and storage crates, farm plants, turrets and station props.
Import them the same way as ship parts (Import 3D, all FBX at once, "Merge meshes" off) and drag
them into `ReplicatedStorage.PartModels` without renaming. The game uses whichever ones it finds
(`Drone_Guardian_T1`, `Blaster_T2`, `Crate_S`, `Plant_Glowmoss_S3`, `Turret_Head_T1`...) and keeps
the built-in look for the rest. Output shows `[PartModels] world models ...: N found`.

**Station modules:** import **`StationModules_5_lines_roblox.zip`** the same way. Names are
`Mod_<Module>_<LINE>_T<tier>` (e.g. `Mod_Storage_RA_T3`); each module uses the model for its
chosen line and tier. Storage, workshop and command center use them (hangar, farm and defense
keep the built-in look so the landing pad, plots and turrets keep working).

**Item icons:** unzip **`ItemIcons.zip`**. In Studio open **View > Asset Manager**, click
**Bulk Import** and pick all the PNGs. Then create a Folder **`ItemIcons`** in ReplicatedStorage
and drag the imported Decals into it (keep their names, e.g. `cogs_1`). The bag shows them in
place of the emoji icons.

## Changing the game
All tuning lives in `src/shared/Config/`:
- `Parts.luau`: every ship part (sizes, weight, thrust, power, prices) and the free starter ship
- `Items.luau`: loot and materials (shapes, stack sizes, sell values) and what crates drop
- `Game.luau`: grid size, flight feel, world layout and progression numbers
- `Station.luau`: station modules, upgrade costs, storage crates and paint colors
- `Game.luau` also has crash-site timing, loot refill times, workshop, farm, raid, drone and blaster numbers
- `src/shared/Market.luau`: market prices and trader values

## For developers
- Code layout: `src/shared` (used by both sides), `src/server` (game rules and saving), `src/client` (UI, builder, flight).
- Logic tests (no Roblox needed): download the `luau` CLI from https://github.com/luau-lang/luau/releases and run `python3 tests/run.py path/to/luau`.
- CLI install (optional): with [Rokit](https://github.com/rojo-rbx/rokit) run `rokit install`, then `rojo serve`.

## Private online test (friends)
1. In Studio: File > Publish to Roblox. Keep the experience unreleased (private).
2. Give friends access: Creator Dashboard > your experience > Collaborators (or Game Settings > Permissions) and add them with Playtest access.
3. Saving works by itself on live servers. "Enable Studio Access to API Services" (Game Settings > Security) is only needed for saving while testing in Studio.
4. Studio-only helpers turn themselves off online: the Test Kit button, 10x research and farm speed, the 45-second first crash, and newbie raid protection being off.
