Build a Flutter mobile app for my autonomous line-following robot named **Tangent**, competing in **29th Cyber Genius 2026** (16 mm black line on white Star Flex arena, max 3-minute lap, start/stop/pause allowed remotely, NO manual steering/driving controls allowed).

### 1. Visual Aesthetic & Skeuomorphism
- **Theme:** Premium dark matte black (`#0E1013` / `#14171C` / `#181B20`) as the primary surface—avoid flat generic Material cards or glossy neon gradients.
- **Matte Skeuomorphism:** Craft tactile physical-feeling surfaces: subtle micro-grain/matte finish, recessed bezels/wells, realistic inner shadows and soft top-left specular bevel highlights, physical-looking push buttons (`START`, `STOP`, `PAUSE`, `-`, `--`, `+`, `++`) that depress/sink with inset shadows on press, and engraved/stenciled industrial labels.
- **Seven-Segment Display Styling:** Implement a crisp seven-segment (or authentic LED/LCD segment-styled) readout widget for:
  - The main run stopwatch (`MM:SS.mmm` or `SS.mmm`)
  - The `Kp`, `Ki`, `Kd` constant labels/readouts in the Calibration section

### 2. Navigation & Slide-Out Side Menu
- Provide a **toggleable side menu (drawer/rail)** that slides/toggles in and out cleanly when tapping a **small compact toggle button** in the top bar (and can also close cleanly on selection or outside tap).
- Navigate between three primary sections:
  1. **Main Screen** (Run Control & Stopwatch)
  2. **Calibration** (PID tuning & arena calibration)
  3. **Statistics** (16-sensor IR array visualizer & telemetry stats)
- Include a compact BLE connection status indicator (`ESP32-WROOM-32` / `Tangent`) in the header/menu with scan/connect/disconnect controls.

### 3. Section Specifications

#### Section 1: Main Screen
- Prominent **START** and **STOP** (plus optional **PAUSE**) physical-style controls to start/stop the robot's autonomous run.
- **Seven-segment display stopwatch** that starts when **START** is triggered and stops when **STOP** is triggered (or when a finish/stop event is received from the ESP32), displaying elapsed time clearly on a matte recessed segment panel.

#### Section 2: Calibration
- Tune the three PID constants: **`Kp`**, **`Ki`**, and **`Kd`**.
- Use **seven-segment display styled labels** showing each constant (`KP`, `KI`, `KD`) alongside its current numerical value.
- For **each** constant (`Kp`, `Ki`, `Kd`), provide four tactile adjustment buttons:
  - `--` (large decrement)
  - `-` (fine decrement)
  - `+` (fine increment)
  - `++` (large increment)
- **Additional Calibration Features to Include:**
  - **Sensor Min/Max Calibration Trigger** (for the **LFS-16A** 16-channel IR array): A button to trigger a quick calibration sweep during the **20-second pre-start window** or **2-minute testing round** on white Star Flex and the 16 mm black line, plus a **Save to Flash / Defaults** action.
  - **Base Speed (`BASE_SPEED`) & Max Speed (`MAX_SPEED`)** fine-tuning control (helpful alongside `Kp`, `Ki`, `Kd` before locking a run).
  - **Calibration Notes / Status** indicating whether values are synced with the ESP32.

#### Section 3: Statistics
- **16-Dot IR Array Visualizer:** Render a physical horizontal bar/array shape representing the **16 IR emitter/sensor pairs** (`S0`–`S15` on the LFS-16A). Each of the 16 dots should light up dynamically when active/detecting (and note clearly in code/UI how live 16-channel streaming over BLE works vs. simulated/throttled updates so it doesn't lag or flood BLE).
- **Additional Statistics Features to Include:**
  - **Run History / Lap Log:** List of past run times (start-to-stop durations), best lap time, and total runs in the session.
  - **Line / Track Telemetry Summary:** Estimated line position/error indicator, loop/sample rate or BLE packet health, and quick "Reset Stats" button.

### 4. Competition Rules & Functional Caveats (Important)
- **NO Manual Steering / Joystick / D-Pad:** Strictly obey the rulebook—remote control is only for starting/pausing/stopping the robot, **never** manual driving or steering. Do not add directional drive buttons.
- **BLE & Real-Time Loop Caveat:** On ESP32, sending 16 raw analog sensor values every loop over BLE can cause latency or congestion. Design the BLE protocol cleanly (e.g., compact/throttled packets or bitmask/summary + event messages like `START`, `STOP`, `TIME:<ms>`, `PID:<kp>,<ki>,<kd>`, `CAL`) and structure the Flutter app with a clean **BLE service abstraction** (including a **Mock/Simulator mode** so I can test the full UI, seven-segment displays, and 16-dot IR array even when disconnected from the ESP32).
- Keep code modular, well-organized, and ready to wire up with `flutter_blue_plus` for ESP32 BLE communication.