# Rally improvement plan

Start by turning the existing scripted drive into an automated regression check. It already reproduces the car's handling closely enough to catch unintended changes to steering, tyres and terrain contact. Use that check to qualify a Windows build, then improve frame-rate consistency and player controls.

## What works today

On 2026-12-10, Godot 4.7.2's headless check reported **40 files, 0 failed**. A Forward+ run at 1280×720 on High reproduced the [README drive](../README.md#checks-and-scripted-runs) at frames 45, 245, 305 and 605. Position, yaw and speed matched every published value to the displayed precision. Both checks ran against the project checkout. The standalone export still needs its own smoke test.

## 1. Make verification fail reliably

The [Godot wrapper](../tools/verify/godot.sh) captures the engine's exit status and ends by printing it. The [compile check](../tools/verify/check.sh) and [capture wrapper](../tools/verify/shoot.sh) also end with reporting commands. A failed launch, timeout or missing capture can therefore look like a successful run to automation.

- Propagate engine failures and timeouts through both wrappers. Check the compile summary, shader errors and requested capture frames before returning success.
- Have the [drive harness](../debug/harness.gd) emit frame-indexed pose records. Compare them against one checked-in fixture for the four README checkpoints. Start with tolerances of 0.005 m per position axis, 0.001 rad for yaw and 0.01 m/s for speed. Exercise the checker by perturbing an expected value.
- **Done when** one command passes on the current drive, and a bad engine path, a missing frame or an out-of-tolerance pose each returns a nonzero exit code with a diagnostic naming the failure.

## 2. Prove the Windows export is playable

The README describes a manual export and the repo has no export preset. The game also opens JSON and binary files by path at runtime. Missing data can surface late because the [config loader](../scripts/config.gd), [terrain loader](../scripts/terrain.gd) and [instance loader](../scripts/assets.gd) consume dictionaries or index arrays immediately after reading them.

- Check in a Windows Desktop preset with the runtime JSON and binary files explicitly included. Validate required level keys, four terrain planes of the configured resolution, and 16 floats per source instance row. Report the offending path and expected size before building the stage.
- Export from a fresh checkout with matching templates. Launch the packaged game from a directory outside the checkout and run the four-checkpoint drive. Also switch livery, toggle audio and reset the terrain to exercise resources the drive alone might miss.
- **Done when** the documented export command produces a build that passes the drive and these controls work using only the distributed files.

## 3. Keep handling consistent across frame rates

The [main loop](../scripts/rally.gd) advances the car once per rendered frame and caps the step at 40 ms. A sustained 20 FPS supplies 50 ms per frame, so each real second advances ordinary play by at most 0.8 simulation seconds. The harness forces a fixed delta, which hides this difference. The [suspension](../scripts/car.gd) already has its own smaller substeps.

- Measure a ten-second drive at 20, 30, 60 and 120 FPS with input scheduled by simulation time. Record distance, yaw, speed and simulated time at the same elapsed times.
- Move driving and terrain contact to a fixed 60 Hz tick. Keep the suspension substeps, buffer one-shot inputs once, and update the camera, HUD and texture uploads on render frames. Cover terrain resets and catch-up after a stall.
- **Done when** the four render caps produce the same tick-indexed poses within the step 1 tolerances, a steady 20 FPS keeps pace with elapsed time, and the original 60 Hz drive still passes.

## 4. Profile mud and lighting before tuning quality

In the verified drive, the RTX 3060 Laptop GPU system recorded a 17.00 ms p95 wall-frame interval and 1.66 ms p95 for the game update at the harness's 60 FPS cap. That single run establishes a comparison point. Two places worth measuring are [terrain flush](../scripts/terrain.gd), which recreates and uploads two full 288×288 images on a dirty frame, and the [bloom chain](../scripts/bloom.gd), which allocates a bright pass, ten blur passes and a composite.

- Repeat a driven mud section at locked High and Performance settings, with the same resolution, input and frame cap. Measure terrain flush time, upload frequency, GPU pass times and p95 wall-frame interval across three warmed runs.
- If terrain uploads dominate, track height and surface changes separately and measure the saving. For bloom, test High → Performance while driving past a bright object. Disabling the viewports stops updates while the [grading shader](../shaders/grade.gdshader) continues sampling their output. If a stale glow remains, bypass the bloom contribution when disabled.
- **Done when** any retained optimization improves its measured cost beyond run-to-run variation, the handling check passes, and captures show that ruts reset correctly and bloom follows the current quality setting after switching and resizing.

## 5. Add analogue driving controls

The [input map](../project.godot) binds keyboard keys, and the car converts steering and pedal input to on/off values. Analogue controls would let a player hold a shallow turn or feed in throttle on mud.

- Bind a gamepad stick and triggers to the existing actions. Carry input strength through steering, acceleration, braking and reverse. Keep full-strength keyboard input and scripted inputs compatible with the handling fixture.
- **Done when** quarter, half and full input produce progressively stronger responses, a centered stick holds straight, releasing a trigger gives zero input, and the keyboard replay passes.

## 6. Give the stage an optional timed lap

The [level data](../assets/data/level.json) already defines the start line and its normal, and the [minimap](../scripts/hud.gd) draws it. This makes a timed lap a small first gameplay objective for the existing stage.

- Add ordered checkpoints around the circuit. Start and finish on a forward crossing of the line, show the next checkpoint on the minimap, and display elapsed time and the session best. A car or terrain reset should invalidate the current attempt. Keep free driving available.
- **Done when** a complete forward lap records one result, and a reverse crossing, skipped checkpoint or reset cannot register a best time.

Steps 1 and 2 form the first release milestone. Use the same handling fixture for steps 3–5. Schedule the timed lap once the simulation clock is consistent across render rates.
