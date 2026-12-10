# SEGA RALLY // Mud & Terrain — Godot 4.7.2

A rally game for **Godot 4.7.2** (Forward+): a stage of mud, grass and water that ruts and splashes
under the wheels, car physics, lighting, post-processing, audio and an interface. It began as a
three.js game for the browser. The web build was removed on 2026-12-10; `assets/` is what it left
behind.

Two things were added in Godot after the port:

- **Pneumatic tyres** (`scripts/tire.gd`). Each wheel is a lathed carcass with its tread cut in and
  moulded sidewall lettering, standing on the air inside it: the gas law gives the pressure for the
  amount of air, its temperature and how far the tread is pressed in. The body rides on the four
  tyres and their springs (`car.gd`): it squats, dives, rolls and hops over the terrain, the rubber
  flattens under the patch and the flank swells beside it (visible in the tyre pressure slider of the
  panel, which also shows each tyre's pressure and temperature).
- **The grass sward** (`scripts/grass_field.gd`). Three rings of blade tufts follow the car, placed
  on the GPU and fixed in the world. They stand wherever the terrain's own maps grow grass and
  nowhere else: not in mud, water, on the track, in carved ruts, under rocks or along a car's tyre
  marks, which is why driving through grass leaves a trail.

## Run

Open `project.godot` in Godot 4.7.2 stable and press F5.

| Key | Action |
| --- | --- |
| `W` / `↑` | throttle |
| `S` / `↓` | brake, reverse |
| `A` `D` / `←` `→` | steer |
| `Space` | handbrake |
| `C` | next camera (chase, hood, cinematic) |
| `R` / `T` | reset the car / the terrain deformation |
| `M` | audio on / off |
| `H` | hide the interface |

The panel on the right switches the time of day, car livery, driving aids, camera, quality and the
tyres' cold pressure from 0 to 3.2 bar: a soft tyre squashes further, sits lower, rolls heavier and
grips better in soft ground; slides overheat it and it lets go.

## Export a standalone build

1. Install the export templates once: editor menu *Editor → Manage Export Templates → Download and
   Install* (the 4.7.2 stable templates).
2. *Project → Export → Add… → Windows Desktop*, choose an output path, *Export*. The main scene
   (`scenes/rally.tscn`) is already set in the project.

The templates were not installed on the machine this was built on, so no export has been built or
tested yet.

## Layout

| Path | Content |
| --- | --- |
| `scenes/rally.tscn` | the only scene: HDR `SubViewport` with the stage and camera, bloom chain, grading pass, HUD, test harness |
| `scripts/` | one script per module of the game (`rally.gd` assembles the world and runs the main loop, then `car.gd`, `terrain.gd`, `water.gd`, …). `config.gd` is the `Config` autoload holding every setting. `tire.gd` and `grass_field.gd` were added after the port |
| `shaders/` | terrain, car paint, foliage, grass blades, the tyre, water, sky and the post-processing passes |
| `assets/` | meshes, textures, audio and level data, exported from the three.js build before it was removed |
| `debug/` | `check.gd` (compile check) and `harness.gd` (scripted runs); both are inert during normal play |
| `tools/tire_textures.py` | draws the tyre's albedo, roughness and normal maps (needs Pillow) |
| `tools/verify/` | compile check, scripted captures, image helpers |

## The assets

`assets/` holds the meshes, textures, audio and level data. They were exported from the three.js
build before it was removed, and the exporter went with it: these files are the source now. Godot
re-imports changed files the next time the project is opened.

- The tyre maps are not among them: `python tools/tire_textures.py` (from `godot/`) redraws them and
  their import settings, then open the project once to import them.

## Checks and scripted runs

`tools/verify` drives the game without a player: it compiles everything and runs scripted drives that
save screenshots and print the car's pose. Requirements: Godot 4.7.2 stable and Python (with Pillow
for the image helpers). The commands below are run from `godot/`.

```bash
tools/verify/check.sh            # compiles every script and shader; expect "0 failed" and "shader compile failures: 0"

# scripted drive, screenshots at frames 45 / 245 / 305 / 605 -> $TEMP/rally-godot/drive/
tools/verify/shoot.sh drive at=45,245,305,605 keys=throttle:45-244,steer_left:245-304 dt=0.0166667 hud=0
```

- **Poses.** The harness prints the car's position, yaw and speed with every screenshot. The drive
  above is the handling's regression check: x, z, yaw and speed should match this table (to a few
  millimetres in position). They are the three.js build's own; y is the height the ride gives today.

  | Frame | x | y | z | yaw | speed (m/s) |
  | --- | --- | --- | --- | --- | --- | --- |
  | 45 | -13.6069 | -0.1269 | -41.8399 | 1.5568 | 0.0709 |
  | 245 | 39.6640 | 3.6841 | -43.4002 | 1.5568 | 17.8294 |
  | 305 | 44.8868 | 5.5666 | -42.6639 | 1.7689 | 3.6929 |
  | 605 | 25.1936 | 0.4242 | -41.7879 | 1.5830 | 1.7535 |

  An input span `keys=throttle:45-244` is held from the frame *after* 45 until 245.
- **The ride.** `ride=40-604` on a run prints every wheel's load, squash and travel and the body's
  height above the road (`air`), speed and attitude per frame: `air` stays within a small hop
  (0.45 m at most, whatever the car is thrown over) and the body is back on the road within a few
  frames. `reset=300` resets the terrain's deformation at that frame. `spawn=x,z,yaw` starts the car
  elsewhere, `tire=0.5` sets the pressure, `camera=Hood` picks a camera.
- **Time of day.** `tools/verify/shoot.sh dusk at=611 keys=… dt=0.0166667 hud=0 time=Dusk` starts in
  a preset; `presets=605:Midday,611:Dawn,617:Dusk` with `at=611,617,623` replays switching presets
  while driving, which gives slightly different light than starting in a preset.
- **Bloom chain.** `bloomdump=<prefix>` on a run whose first screenshot is frame 245 dumps every
  step of the bloom chain; `bloomlag.py` checks that every step shows the same frame.
- **Other sizes.** `RES=1280x720 tools/verify/shoot.sh …`
- **Looking at frames.** `crop.py`, `tile.py` and `shrink.py` put matching regions or whole frames
  side by side, e.g. of the same pose before and after a change; `compare.py` tints a frame where it
  differs from another (red = brighter, blue = darker) and prints the mean brightness of a 6×4 grid
  of cells for both; `gain.py` brightens a dark frame; `rawtopng.py` turns a float dump into a PNG.
- **Dust.** Dust and spray are random, so two runs of the same pose never show them in the same
  places: pixels that differ only around the car are dust, not a regression.

All switches of a scripted run are listed at the top of `debug/harness.gd` (screenshots, input,
presets, window resize, dumps) and `scripts/rally.gd` (time of day, quality, livery, camera,
individual lights and shadow settings, `debug=` views that isolate one lighting term).

## For the record: differences from the three.js build

The web build is gone, so none of this can be measured against it any more. It is what was left when
it was removed:

- The terrain's speckle is computed per pixel, so its fine pattern differed from the web's, and its
  mean brightness by up to ~15 % at 1280×720.
- At Dawn and Dusk the darkest areas were up to ~15 % off the web's brightness.
- Godot's Ultra and High quality presets use MSAA (4× / 2×); the web build rendered without
  antialiasing. A scripted run can force it off with `msaa=0`.
- The interface scales with the window in Godot; on the web page it kept its CSS pixel size.
