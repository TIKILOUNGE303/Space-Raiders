# Space Raiders City Building Kit

30 modular city meshes and 30 matching PNG previews. The six styles are MARS, EMBER, FROST, VERDAN, CRYSTAL and SKY.

| Piece | Width × height × depth in studs | Placement |
|---|---|---|
| Wall | 4 × 10 × 1 | Solid panel |
| WallWindow | 4 × 10 × 1 | Full-width opening between heights 3 and 7 |
| WallDoor | 4 × 10 × 1 | Header from height 8 to 10 above a full 4 × 8 opening |
| Corner | 1.4 × 10 × 1.4 | Corner post |
| Stairs | 4 × 10 × 14 | Low at the front, high at the back |

Coordinates use one unit per stud. Native Blender uses +Z up and +Y for the street-facing side or low stair end. FBX geometry is baked as +Y up and -Z front. All pivots sit at the center of the exact Bounds box. The door header sits at the top of that box by design.

In Roblox Studio, use the Stud scale, keep meshes separate, and keep the scene origin pivot. Use the `_Main`, `_Accent`, `_Trim`, `_Light` and optional `_Glass` suffixes for recoloring. Set Light to Neon and Glass to your preferred transparency. The frosted and crystal inserts are decorative, and the view through each window remains physically open.

The game provides layout and collisions. Hide the `Bounds` object and disable its collision, touch, query and shadows. Apply the same collision settings to the decorative meshes if the game places its own collision geometry.

All six styles have stepped treads and share the same 4 × 10 × 14 envelope. V2 updates all Frost, Verdan and Crystal models and the Sky stairs.
