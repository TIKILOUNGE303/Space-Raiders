# Space Raiders sounds (original, made from scratch, free to use)

13 sounds. The game finds each one by its NAME in ReplicatedStorage > Audio.

| Name | What it is |
|---|---|
| Music_Calm | 64 s soft space music, loops |
| Music_Combat | 32 s action music, fades in near guardian drones, loops |
| Blaster_Shot, Scatter_Shot, Sword_Swing | on-foot weapons |
| Ship_Laser, Ship_Missile | ship weapons |
| Drone_Shot, Explosion, Hit | drones and booms |
| Engine_Loop | rocket engine hum on every ship (pitch rises with speed), loops |
| Flight_Wind | wind while you fly, loops |
| Jetpack_Loop | booster pack, loops |

## Put them in the game
1. Roblox Studio: View > Asset Manager > Bulk Import. Pick all 13 .ogg files from the sounds folder.
2. In Asset Manager > Audio, right-click each sound > Insert. It appears in Workspace.
3. In Explorer, add a Folder in ReplicatedStorage named **Audio** and drag all 13 Sounds into it.
   Keep the names exactly as above (Music_Calm, Blaster_Shot...).
4. Play. Any sound that's missing just stays quiet, so you can add them a few at a time.

Want a different track? Put any Sound (your upload or a Roblox library sound) in the Audio
folder with the same name, for example Music_Calm.

Rebuild or tweak the sounds: `python3 tools/make_sounds.py <out folder> [names...]` (needs numpy + ffmpeg).
