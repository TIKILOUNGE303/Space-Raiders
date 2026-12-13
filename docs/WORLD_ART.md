# World art names the game looks for

Import these into ReplicatedStorage.PartModels (names are case-insensitive). Anything missing keeps the built-in look. The prompt below is what was sent to the modeler.

```
Please make a set of WORLD and ENVIRONMENT models for my Roblox game "Space Raiders". Use the same style, export settings and conventions as the ship parts you already made for me (All_Ship_FBX_v5 / Ship_Expansion_V4): chunky, low-poly, colourful, kid-friendly (ages 8+), cartoon sci-fi. No realistic gore or scary horror looks.

OBJECTS IN EVERY FBX (separate mesh objects, named exactly like this)
<FileName>_Main   = the main body, NEUTRAL GRAY (the game recolours it: planet colour for rocks and buildings, the player's paint for station pieces)
<FileName>_Accent = second colour
<FileName>_Trim   = dark details
<FileName>_Light  = glowing parts (the game recolours them; use white or the colour listed)
<FileName>_Glass  = see-through parts (optional; leave it out if there is no glass)
<FileName>_Bounds = an invisible box, EXACTLY the size listed below, centred at the origin
Nothing may stick out of the Bounds box. Fill the box well (the game fits the Bounds box to the spot in the world, so the proportions must match the sizes below).

SIZES
All sizes are in Roblox studs, W x H x L = width (left-right) x height (up) x length (front-back). Use 1 Blender unit = 1 stud, same scale as the ship parts. The bottom of the Bounds box is the ground unless it says otherwise.

FACING (must match the ship parts)
Orient everything exactly like the v4/v5 ship parts: "front" points the same way as the front of the ship cockpits, "back" points the way the engine nozzles point, up is up. Do NOT change the export axes or rotation. Things with a front: hut doorways, the cave mouth, wreck noses, drone eyes, turret barrels, crate glow strips.

TRIANGLES (it must run on phones)
Rocks, crates, drones, small props: under 3,000 triangles per model.
Huts, wrecks, ruins, turrets: under 8,000 per model.
Cave hill and station hub: under 15,000 per model.
Never more than 10,000 triangles in one object.

----------------------------------------------------------------
BATCH 1: ROCKS (untiered; Main is the rock, recoloured per planet: Mars red, moon gray, ice blue)
Rock_Boulder_1 .. Rock_Boulder_4   6 x 4 x 6       four different chunky boulders
Rock_Asteroid_1 .. Rock_Asteroid_4 44 x 42 x 44    floating space rocks, round-ish all over, with a FLAT landing area on top (at least 60% of the width; loot crates sit there). Accent = crystal veins or craters.
Rock_Slab                           88 x 34 x 104   floating rock platform: perfectly flat top face (the whole top of the box), rough rocky underside tapering down
Rock_IceShard_1, Rock_IceShard_2    3 x 8 x 4       tall jagged ice crystal spikes (Glass or Light for the shine)
= 11 models

BATCH 2: PLACES (loot sites on Mars, moons and the asteroid belt)
POI_Hut_1, POI_Hut_2, POI_Hut_3     16 x 10.5 x 14  rundown outpost huts, three different looks. OPEN FRONT (no front wall; players walk inside and loot crates sit inside). Slightly sloped roof, a Light lamp strip over the doorway.
POI_Antenna                         4 x 36 x 4      tall radio mast with a blinking Light on top (red)
POI_FuelTanks                       20 x 5 x 5      three fat fuel tanks lying side by side (long axis along the width), on a little stand
POI_RadarDish                       14 x 21 x 14    big radar dish on a mast, dish tilted up toward the sky
POI_Wreck_Fighter                   44 x 12 x 48    a crashed small spaceship lying on the ground: nose at the FRONT, tilted, one wing broken off and lying beside it, scorch marks
POI_Wreck_Freighter                 44 x 12 x 48    a crashed cargo freighter (boxier, cargo containers spilling out), same rules
POI_Wreck_Frozen                    44 x 12 x 48    the crashed fighter covered in snow and ice (Glass ice chunks)
POI_CaveHill                        80 x 34 x 74    a big rocky hill with a CAVE MOUTH at the bottom centre of the FRONT face. Keep the inside EMPTY: a tunnel 8 wide x 10 tall running from the mouth 30 studs back, then a room 46 wide x 22 tall x 34 long behind it. The game builds the tunnel and room walls itself; your hill is only the outside shell around them, open at the bottom. Glowing Light mushrooms or crystals around the mouth.
POI_CaveHill_Mars                   80 x 34 x 74    same, Mars canyon look (layered red rock, Accent sand)
POI_Ruins_Pillar                    4.2 x 16 x 4.2  alien stone pillar with a glowing Light glyph band near the top (teal)
POI_Ruins_PillarBroken              4.2 x 6 x 4.2   the same pillar snapped off, rubble on top
POI_Ruins_Arch                      22 x 23 x 5.2   alien stone archway you walk through front to back (opening about 12 wide x 19 tall), Light glyphs on the top beam
POI_Ruins_Altar                     12 x 3 x 12     low square alien altar with Light runes
POI_CrystalCluster                  4 x 5 x 4       mining spot: a rock base (Main, about 1.2 tall) with 4-6 crystals. ALL crystals must be in _Light (the game hides _Light when the spot is mined, the base stays)
= 16 models

BATCH 3: DRONES AND CRATES
Guard drones float (no legs), cute-but-tough robot style, one big glowing eye at the FRONT. Light = eye and glow strips (game colours: tier 1 red, tier 2 orange, tier 3 purple).
Drone_Guardian_T1                   4.5 x 3.6 x 3.6    Scout Drone: small shooter, one little gun under the eye
Drone_Guardian_T2                   5.4 x 4.3 x 4.3    Guard Drone: armored shooter, two guns
Drone_Guardian_T3                   6.3 x 5.0 x 5.0    Elite Drone: heavy shooter, big cannon (it also shoots ships)
Drone_Melee_T1                      4.5 x 4.5 x 4.5    Bumper Drone: round ball with soft bumper spikes all around (no guns)
Drone_Melee_T2                      5.4 x 5.4 x 5.4    Spike Drone: spiky ball, glowing spike tips
Drone_Melee_T3                      6.3 x 6.3 x 6.3    Saw Drone: ball with a spinning saw ring around the middle (cartoon, not bloody)
Crate_S                             3.15 x 2.5 x 3.15  loot crate, common (glow strip on the FRONT in Light)
Crate_M                             3.15 x 2.5 x 3.15  loot crate, better (more metal bands)
Crate_L                             3.15 x 2.5 x 3.15  loot crate, rare (fancy, gold-ish trim)
Crate_Legendary                     5.7 x 4.5 x 5.7    the Legendary Cache: big glowing treasure chest, lots of Light
StorageCrate_S                      3.6 x 2.9 x 3.6    a player's storage crate at their base (lock panel on the FRONT)
StorageCrate_M                      4.3 x 3.5 x 4.3
StorageCrate_L                      5.4 x 4.4 x 5.4
= 13 models

BATCH 4: PLAYER BASE PIECES
Station_Hub_SP, Station_Hub_RA, Station_Hub_NN, Station_Hub_CC, Station_Hub_SS   77 x 18.75 x 77
    The round centre deck where players spawn, one per design line (SP Star Patrol modern, RA Rocket Age retro, NN Neon Nova futuristic, CC Cosmic Critter alien bug, SS Space Shark aggressive).
    The walking floor is a flat disc 76 across, 15.5 studs above the bottom of the box. Under it: a tapered underside with Light rings.
    Around the edge: a 3-stud-tall glass railing (Glass) with an Accent top bar, with SIX openings 15 studs wide: one straight at the FRONT and one every 60 degrees around (walkways attach there).
    Keep the middle 14-stud circle flat and empty (the game puts the command tower there).
Station_Walkway                     14 x 4.45 x 16
    A straight walkway: flat floor whose top is 1.2 above the bottom of the box, glass guard rails 3 tall along the left and right sides, both ends open (back end joins the hub, front end joins the build pad). Light strips along the floor edges.
Station_BuildPad                    19 x 4.45 x 19
    A round platform 18 across (floor top 1.2 above the bottom of the box) with a glass rail ring around the edge, open at the BACK (about a quarter of the circle) where the walkway joins. Keep the middle 11-stud circle flat and empty (the game draws the glowing green "build here" button there).
= 7 models

BATCH 5: BASE DEFENSE TURRETS (5 design lines x 5 tiers, base + head)
Turret_Base_<L>_T#                  3.95 x 2.45 x 3.95   the round mount bolted to the deck
Turret_Head_<L>_T#                  3.65 x 2.8 x 6.9     the turning gun head; barrel(s) point to the FRONT
Replace <L> with SP, RA, NN, CC, SS and # with 1-5. Tier 1 is plain with one barrel; each tier adds detail; tier 4-5 have twin barrels and look premium. Same box for all tiers. Light = sensor eye / barrel glow.
= 50 models

TOTAL: 97 models

OUTPUT
One FBX per model, named exactly as above.
One zip per batch, each with:
  fbx/      every FBX flat in this one folder (no subfolders)
  renders/  a few lineup PNGs
  README.md a short list of what's included
No OBJ, .blend or script files in the zip.
```

## Farm crops (Dec 12)
Built-in crop looks now follow the loot icons. Optional imported models replace them, named
Crop_<Glowmoss|Starbloom|Voidpepper>_S1..S4 (S1 seedling ... S4 ripe), growing up from the
soil (bottom of the _Bounds box = soil). The older Plant_*_S# models are no longer used.
Prompt: /mnt/project-files/world-art/PROMPT_crops.txt


## City building kit (Dec 13)
Cities are built in code from 4-stud wall pieces and 10-stud stories (POIService cityBuilding).
Each piece is swapped for imported art when present (built-in parts stay as invisible collision):
City_<STYLE>_Wall / _WallWindow / _WallDoor (4 x 10 x 1), _Corner (1.4 x 10 x 1.4, one per floor),
_Stairs (4 x 10 x 14, low end at the front). STYLE = MARS, EMBER, FROST, VERDAN, CRYSTAL, SKY.
Outside face of walls = front (-Z in Roblox, +Y in Blender). Full prompt:
/mnt/project-files/world-art/PROMPT_cities.txt
