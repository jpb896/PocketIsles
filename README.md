# Pocket Isles

An offline creative sandbox for Android, made with Godot 4.8. No ads, no purchases, and nothing leaves your local network.

## Install the game

1. Copy `PocketIsles.apk` to the tablet and tap it. Allow installs from that app if asked.
2. Or, from a PC with USB debugging on: `adb install -r PocketIsles.apk`

It runs on Android 7 and newer. The APK holds both 64-bit and 32-bit code.
Uninstalling the game deletes its worlds. Installing a newer version over the top keeps them.

## Controls

| Touch | PC keyboard | Does |
|---|---|---|
| Left thumb | W A S D | Move |
| Drag anywhere else | Right-click, then mouse | Look |
| Tap the world | F for flying, right-click to use | Use the thing you tapped, or build there |
| Hold a finger still | | Clear blocks under it |
| Blue cube | Right mouse button | Build at the crosshair |
| Red crossed cube | Left mouse button | Clear at the crosshair |
| Up / down arrows | Space / Shift | Jump, fly up, fly down |
| Wings | F | Fly on or off |
| Curved arrow (top) | Z | Undo |
| Turning arrow | R | Rotate the next item |
| Orange button | E | Open the bag |
| Hold a hotbar slot | | Empty that slot |
| Person / sun | V / T | Third-person view / time of day |

## Emptying and mining

In the bag, tap a slot along the bottom, then pick an item for it, or press **Empty slot** or **Empty all**.
With an empty hand nothing gets built.

Blocks you clear by hand are counted in the bag's **Mined** tab and go into a free hotbar slot.
Building stays unlimited: the counts are a record and do not go down. TNT does not mine.

## Fences and stairs

Fences join to neighbouring fences and gates. Stairs, including roof stairs, turn inner and outer
corners when two runs meet. Both follow the neighbouring blocks, so nothing extra is saved.

## Seeds, copies and world settings

Type a seed when creating a world, or leave it empty for a random one. In a world, open the menu and
**World settings** to copy its seed, such as `Islands:482913`. **Copy** on the title screen duplicates a
world, buildings and all. **Classic quirks** brings back 0.1.1's corners and underwater look for one world.

## Explore and building controls

The eye button (X on a keyboard) switches **Explore** on: nothing can be placed, broken or blown up, but
doors, lamps, seats and animals still work. **World settings** has the hold time to break (0.5 to 3 s),
an optional crack animation, and a switch that hides the Build and Clear buttons. With them hidden, a tap
with a block in hand builds against furniture and seats; use them with an empty hand.

## Playing on a computer

Click to play. WASD moves, the mouse looks, Space jumps and Shift flies down. Left click breaks, right click
builds or uses. The number keys or wheel pick a slot, Q empties it, E opens the bag, Esc pauses and F11
toggles full screen. F fly, Z undo, R turn, V camera, T time of day, X Explore.

Export presets for Windows, Linux and macOS (all x86_64; macOS also arm64) are included. The builds are not
signed by a paid developer account, so Windows and macOS warn the first time. On a Mac,
`tools/make_dmg.sh PocketIsles-macOS.zip` turns the zipped app into a .dmg.

## Sleep and Detailed textures

Use a bed to sleep: from sunset or night you wake in the morning, and a daytime nap wakes you at night.
**Settings** has **Detailed textures** (off by default): 32x32 block textures and glinting water.

## New in the bag

More bricks, planks, obsidian, dark marble and black roofing, each with slabs and stairs (the **Shapes**
tab, with pillars and windows), dark glass, two doors, a metal fence, a fireplace, piano and shelf, farm
equipment, and **Food**: place it, then tap it to eat. Also coloured glass, gold, copper and gem blocks,
sandstone, mossy cobblestone, and more decorations for indoors and out.

## Playing together (0.6, in development)

Two to four players on the same Wi-Fi, all on the same build.

- **Host:** open a world, then pause, **Play together**, **Turn server on**.
- **Others:** **Join a game** on the title screen, then pick the game or type the host's address.
- **Keep running when I leave:** when on, the host's **Save and leave** goes to the title screen and the others play on. The app must stay open and on screen, because Android pauses it otherwise. **Turn server off** sends everyone out.

The world is saved only on the host's device. Guests can build, break, use things and sleep. Undo and Explore belong to the host, and Explore applies to everyone.

The Android build asks for network permissions for this. No socket is opened until you turn a server on or open **Join a game**. On Windows, allow the game through the firewall on private networks if asked.

## Signs, chat and emotes (0.6, in development)

- **Signs** are in the Furniture tab. Place one on the ground or on the side of a block, then type up to four lines of 15 characters. Tap a sign to change it. In Explore it can only be read. Only the nearest 24 signs show their text, to keep the frame rate up.
- **Chat** (LAN only): the speech bubble, or Enter.
- **Emotes** (wave, cheer, dance, bow): the face button, or B. Moving ends one.

The host can turn chat and emotes off under **Play together**. Emotes in solo worlds are off unless switched on in World settings.

## Open the project in Godot

1. Download Godot 4.8 (the standard version, not .NET) from https://godotengine.org/download.
2. Unzip this project. In Godot choose **Import** and pick `project.godot`.
3. Press **F5** to play it on the PC.

Everything is built in code, so the scene view looks empty. Click **Script** at the top to see the game.

## Where things are

| File | What it holds |
|---|---|
| `scripts/block_db.gd` | The list of every block and prop. Start here |
| `scripts/tile_factory.gd` | Block textures, painted in code |
| `scripts/terrain.gd` | Landscapes and trees |
| `scripts/world.gd` | Stores blocks, builds chunks, collision, ray casting |
| `scripts/mesher.gd` | Turns a chunk into one mesh, with baked shading |
| `scripts/player.gd` | Walking, flying, camera |
| `scripts/game.gd` | Building, clearing, undo, TNT, time of day |
| `scripts/mobs.gd` | Animals: shapes, speeds, behaviour |
| `scripts/hud.gd` | Touch controls and hotbar |
| `scripts/menus.gd` | Title, bag, pause, settings |
| `scripts/save_manager.gd` | Saving and loading |
| `scripts/main.gd` | Start-up and switching between menu and world |
| `shaders/` | Four small shaders |
| `tests/` | Automated playtest and benchmark. Not in the APK |

## Your first change

Open `scripts/block_db.gd` and find this line:

    _add("marble", "Marble", B, {"tile": "marble"})

Add one below it, starting with a Tab like its neighbours:

    _add("gold", "Gold", B, {"tile": "metal", "tint": "ffcc33"})

Press F5. Gold is now in the bag, with its icon made for you. Old worlds still load.

Furniture is a list of boxes: `_box(x0, y0, z0, x1, y1, z1, colour)`. A block is 16 units wide.

## Build the APK yourself

1. Install Android Studio once, so you have the Android SDK and Java.
2. In Godot: **Editor > Editor Settings > Export > Android**. Set the Java SDK and Android SDK paths.
3. **Editor > Manage Export Templates > Download**.
4. **Project > Export > Android**. Under Keystore, set Release to your own keystore file, user and password.
5. Raise **Version > Code** for each release, then **Export Project** with "Export With Debug" off.

Keep your keystore and its password private, outside this folder or in `signing/`, which Git ignores.
Android only updates an installed game if the new APK is signed with the same key.

## If it runs below 60 FPS

The numbers at the top of the screen show frame rate, draw calls and memory. In Settings, lower
**3D resolution** first, then **View distance**. "Lower resolution if it slows down" does the first one for you.

## Limits

Each world is 256 x 256 blocks and 64 high, with up to 80 creatures. Undo remembers 80 steps,
but not creatures, doors or lamps. Water does not flow, apart from the sea filling holes dug beside it.

## Licence

Apache License 2.0. See `LICENSE`. The Godot Engine has its own licence, in `THIRD_PARTY_NOTICES.md`.
