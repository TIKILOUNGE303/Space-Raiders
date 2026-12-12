# Space Raiders: Game Design Doc

A Roblox steal-and-run space game. Build a ship from parts, fly out to loot the belt and other players, and get home before someone takes it from you.

Status legend: **[Built]** is in the first playable, **[Next]** is the next slice, **[Later]** is planned.

## 1. Core loop
1. Spawn on your station in orbit above the home planet.
2. Build or pick a ship in the hangar, then launch.
3. Fly to the asteroid belt, moons and points of interest. Grab loot crates (materials, seeds, crystals, Blueprints, Data Chips).
4. Fly home. Sell, store in the safe vault, or learn blueprints.
5. Spend coins on materials and station upgrades, then build a better ship.
6. Raid other players' stations and ships, and defend your own. **[Built]**

## 2. World
- Each server has about 4 plots and roughly 16 players. Up to 4 friends share one cluster of stations linked by walkways. Solo players get a defense bonus. **[Built: parties of up to 4 (invite/accept, no raiding or shooting partners, ride along, compass). Station clusters with walkways: Later]**
- Stations float in low orbit above the home planet on a fixed ring of orbit slots. **[Built]** (8 slots)
- Each server world has 2 or 3 planets, 4 or 5 moons and asteroid fields. Loot depends on the biome, and farther planets unlock by level. **[Built]** home planet, planet Ember, 4 moons (Grey, Red, Blue, Ice) and the asteroid belt. [Later: level-locked planets, biome loot tuning]
- Points of interest are small (15 to 30 seconds on foot) so you can get back to your ship fast: rundown outposts, crashed ships, alien ruins, and guardian creatures or drones. **[Built]** belt wrecks, Grey Moon outpost, Red Moon crystal cave, Blue Moon ruins, Ember camp + cave, Ice Moon wreck; refilling crates (own loot tables), mineable crystal deposits, guardian drones (3 tiers). **Crash-site events [Built]:** every 7-12 min a ship crashes in the belt; server-wide alert, compass marker, legendary cache (3 s hold), elite drone guards.
- Combat on foot with 2 weapon slots and 1 gadget slot (blasters, melee, gadgets), plus jetpacks. **[Built: hand blaster T1-6 (workshop upgrades), soft aim assist, hurts drones and non-party players. If you're knocked out your bag drops except the safe slot.]** [Later: melee, gadgets, slots]
- Low gravity on stations and asteroids. If you fall to the planet, a rescue drone brings you home. **[Built]** (planet landing comes later)
- Offline players can't be raided.

## 3. Ships
- **Snap grid. [Built]** 1 cell = 2 studs, the same as the Blender part pipeline. The build volume is 18 x 10 x 26 cells. Parts fill whole cells, rotate in 90-degree steps and must connect to the cockpit through touching faces.
- **Part types. [Built]** Cockpits (1, 2 or 4 seats; friends ride along), hulls (small 1x1x1, frame 2x2x2, long 2x2x4, wide 4x2x4), cargo blocks in their own Cargo category (2x2x2, 2x2x4, 4x2x4: add cargo slots, less health; Ryan split Hull and Cargo again on Dec 12), reactors (small, normal, big 3x3x3), engines (small, single, dual, quad), armor (plate, side plate, heavy), shields (mini, emitter) and weapons (laser, twin laser, missile pod), plus untiered structure pieces (left/right wings in 3 sizes, nose cone, fin, panel). Shields and weapons mount on any face of hulls, armor, cargo or structure, never on engines/reactors.
- **Tiers 1 to 6. [Built]** Higher tiers have more thrust, power and health, and they're lighter. Tier 6 costs crystals. Parts come in **design lines** that players mix and match (looks only for now; per-line stat bonuses undecided): Star Patrol (built: today's sleek, modern parts), Rocket Age, Neon Nova, Cosmic Critter and Space Shark. Expansions can add more lines. Each part has a `line` field and the builder has a line filter.
- **Rules. [Built]** One cockpit per ship. Engine exhausts (the back) must stay clear. Weapons can't mount only on engines or reactors.
- **Flight rules (hidden math). [Built]** Thrust ÷ weight sets the speed band: under 1 can't lift off, 1 to 1.5 is Slow, 1.5 to 2.5 is Balanced, over 2.5 is Fast. Reactors make power and engines and gear use it; if you're overloaded, engines run weak. Cargo adds weight. Players only see green, yellow and red **Speed / Power / Toughness** bars, star ratings and plain warnings.
- **Flight controls. [Built]** W/S thrust, A/D turn, Space or E up, Q down, F to leave the seat. Touch buttons on mobile.
- **Ship death. [Built]** The ship vanishes. Its cargo floats out as crates, plus 1 random part of the ship (it could be anything, even a paint or a windshield). You rebuild from a saved design using materials. The starter ship is always free.
- **Design slots. [Built]** 4, 6, 8 and 10 slots by level (levels 1, 15, 30 and 50).
- **Imported models. [Built]** If `ReplicatedStorage.PartModels` holds a model named like `Engine_SM_T3`, `Engine_SM_Small_T3`, `Engine_SM_Dual_T3` or `Engine_SM_Quad_T3`, the game uses it instead of the built-in look, recolored through the `_Main / _Accent / _Trim / _Light` slots.

## 4. Cargo
- **Shape grid. [Built]** 5 wide, 4 rows (20 slots) on a bare ship. Each cargo pod adds 10 slots (more at higher tiers). Items take w × h cells, can rotate and stack.
- Seeds are 1x1 and stack to 5. Grown plants are 1x3 or 1x4. A tier 6 engine as loot can fill a whole hold. Blueprints and Data Chips are 1x1.
- **Safe slots. [Built]** 1x1 slots that can never be stolen. You start with 1. Up to 10 can be earned and 8 can be bought; the top 2 are earn-only. **[Built: 1 personal bag safe slot; ship safe slots grow with the hangar tier]** [Later: buying]
- Drop cargo into space as a crate anyone can grab. **[Built]**

## 5. Materials and crafting
- 7 materials: fuel rods, cogs, metal parts, hoses, wires, glass and rubber. Each comes in 3 tiers: basic (T1-2 parts), refined (T3-4) and advanced (T5-6). **[Built]** as loot
- The workshop combines 5 of one tier into 1 of the next, improving to 3:1 with upgrades. **[Built]**
- Rebuilding a ship from a design costs materials by part tier. **[Built]** (starter parts free)

## 6. Blueprints
- Learned blueprints are permanent. **[Built]**
- Parts are never bought with coins (Ryan, Dec 12). A part is unlocked only by finding it (or its blueprint: loot, Market, trade) and learning it at the Workshop. Coins and materials pay to build parts you already know. **[Built]**
- One **Blueprint** item (Ryan, Dec 12, blueprint sheet art). Bring one home and learn it if the part is new; if you already know it, trade it or sell it at the MARKET. **[Built]**
- **Data Chip:** rare high-tier loot (ruins, crash sites) that sells for 500 coins at storage. No unlock use. Old chips with a blueprint became Blueprints. **[Built]**
- Found parts get researched at the workshop. Research is timed, and the part can be raided while it's being researched. **[Built]**
- Blueprints stack, trade, and sell to an NPC trader (coins for low tiers, crystals for high tiers). **[Built]** (MARKET console)
- Interstellar Market: 3 random blueprints, rerolled every 2 hours, crystals only. **[Built]** (same offers on every server)
- Ultra-rare T6 blueprints: about 1 in a million per Blueprint roll. **[Built]**

## 7. Station
- **Built from saved data. [Built]** Core deck, command spire, hangar pad (also the build area), hangar consoles and a storage bay.
- 6 modules × 5 tiers: hangar, farm, storage bay, defense, workshop, and command center (which caps the others). Defined in `Config/Station.luau`. **[Built: all 6, upgrades in the Station Upgrades window]**
- Each module has 3 to 6 designs grouped into themes, mixed and matched, and placed on snap points. **[Built: storage bay has 2 designs and 3 snap points in the data]** **[Built: move a module to another snap point and switch its design from the Station window]**
- **Paint. [Built]** Main, accent and light colors. Basic paints are free; rare paints come from loot and premium paints from Robux. [Later] Unlocks are permanent.
- The safe vault in the storage bay holds materials and seeds and grows every 10 levels. **[Built]**
- The farm grows alien plants for coins (crystals are a rare drop). Only fully grown plants can be stolen. **[Built]**
- Cheap placeable storage crates (S, M, L) can be looted, with open timers, locks and alarms. **[Built]**
- A max-level base unlocks a 2nd hangar for a 2nd ship (fly one at a time). [Later]

## 8. Economy
- **Coins:** the basic currency, from selling loot. Spent on materials, building ships and station upgrades. **[Built]**
- **Crystals:** rare and hard to farm (crystal shards from loot). Used for T6 and premium items. **[Built]**
- **Monetization (no paywall):** game passes, consumables, cosmetics, private servers and Premium payouts. Robux is mostly cosmetic. [Later]
- Cosmetics are permanent and never stealable (ship, station, character, pet drones). [Later]

## 9. Raiding [Built]
Breach a station, grab carryable loot, escape, then a cooldown shield protects the victim. Destroyed ships burst into floating crates. Installed ship parts are lost with the ship; only cargo, carried items and the 1 random part drop. Vault and safe slots are protected. **Built:** stealing from grown plants, the workshop bench, parked ships and storage crates starts a 90 s raid window, then a 10 min shield; owners are alerted; turrets fire at raiders on foot and at enemy ships during a raid; under level 3 is protected (off in Studio). [Later: breaching doors, station walkways]

## 10. Code map
| Where | What |
|---|---|
| `src/shared/Config/` | All tuning data: parts, items, tiers, station modules, world and flight numbers |
| `src/shared/ShipStats.luau` | Design → stats (speed band, power, stars, warnings) |
| `src/shared/ShipValidate.luau` | Placement and design rules (also re-checked on the server) |
| `src/shared/CargoGrid.luau` | Shape-based cargo grid and safe slots |
| `src/shared/PartVisuals.luau` | Stylized part models (or imported Blender meshes) |
| `src/shared/ShipAssembler.luau` | Grid ↔ world math, builds the flyable ship |
| `src/server/Services/` | Data (DataStore), World, Station, Ship, Loot, Cargo, Weapon, POI (places + crash events), Drone, Blaster, Workshop, Farm, Raid, Defense, Crate, Market, Party, StudioKit |
| `src/client/Controllers/` | Builder, Flight, HUD, Cargo window, Paint, Station, Workshop, Market, Party windows, Compass, Blaster, toasts |
| `tests/` | Logic tests that run outside Roblox (`python3 tests/run.py`) |

## Combat decisions (Dec 12)
- **Ship weapons are fired by the pilot [Built: basic].** PC: hold left click (aims toward the mouse within 35 degrees of the nose). Phones/tablets: big FIRE button. Aim assist pulls shots onto the nearest target inside an 18 degree cone. Hits lower the target ship's Health. **[Built: ship destruction, drops, drone targets]**
- **Base defenses are automatic** (turrets on the station). **[Built]**
- **Builder shows Top speed and Cargo slots** live next to the bars. [Built]
