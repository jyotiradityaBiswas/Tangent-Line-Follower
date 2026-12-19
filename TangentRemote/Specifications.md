# Tangent — Robot & Competition Specifications

## 1. Competition & Arena Constraints (Cyber Genius 2026)
- **Line & Surface:** 16 mm black line on a white Star Flex arena.
- **Max Run Time:** 3 minutes per scored run.
- **Pre-Run & Testing Windows:**
  - 2-minute arena testing round prior to official runs.
  - 20-second pre-start & calibration window before each scored round.
- **Allowed Remote Control:** Start, pause, and stop / PID tuning only (BLE). **No manual driving or steering.**
- **Footprint Limit:** Must fit within **250 × 250 × 250 mm** (target total track width `≤ 245 mm` and length `~197–202 mm` for safety margin).
- **Weight Limit:** **1,000 g – 1,200 g** (target ~1,060–1,100 g using ballast).
- **Track Features:** Zero-radius zig-zags, semi-circles, and intersections/cross-sections (must stay straight across perpendicular cross-sections rather than turning onto crossing branches).

---

## 2. Mechanical & Fabrication Specs
- **Look-Ahead Distance:** **160 mm** from rear wheel/motor axle to the IR sensor array.
- **Ground Clearance:** **4 mm** under the baseplate; **3–6 mm** ride height for the front IR sensor bar (adjustable with M2 shims).
- **Chassis Architecture:** **6 mm** split baseplate (1 primary center plate + 4 secondary plates) sized for **Bambu Lab A1 Mini** printing.
- **Slicing Profile:** **7% infill**, **3–4 wall loops** (estimated ~323–401 g total filament when one secondary plate is ~35 g; reinforce high-stress mounts/bosses locally).
- **Fastening Strategy:**
  - **LFS-16A IR Array:** M2 screws + M2 hex nuts (with optional M2 height shims).
  - **Split Baseplate Seams:** Thru-bolts/hex nuts (or bottom-melted inserts where appropriate) + alignment/lap features for rigidity.
  - **Motor Mounts to Baseplate:** High-strength bolts/nuts (countersunk on underside so nothing snags the track).
  - **Outer Shell to Baseplate:** M3 brass heat-set inserts in perimeter bosses for quick pit-lane removal.

---

## 3. Electronics & Power Architecture
- **Microcontroller:** **ESP32-WROOM-32** (3.3V logic; BLE support for start/stop/PID/telemetry).
- **Line Sensor Array:** **LFS-16A** (16-channel multiplexed IR sensor array).
- **Motor Driver:** **TB6612FNG** dual H-bridge driver (1.2A continuous / 3.2A peak per channel; 20 kHz PWM via `ledcAttach`, 8-bit resolution `0–255`).
- **Buck Converter:** **MP1584** step-down converter stepping battery voltage down to a regulated **5V** rail (up to 3A rating depending on module/thermals).
- **Battery:** **7.4V 2S 600mAh LiPo** via **XT30** connector.
- **Power Switch:** **KCD11** SPST rocker switch on the main positive feed.
- **Wiring & Rails:**
  - **+7.4V Switched Rail:** KCD11 output $\rightarrow$ `TB6612FNG` `VM` (with decoupling capacitors) & `MP1584` `IN+` (use `22AWG` silicone wire for high-current paths).
  - **+5V Regulated Rail:** `MP1584` `OUT+` $\rightarrow$ logic/peripheral 5V feed (verify exact ESP32 `5V/VIN` and `LFS-16A` / `TB6612FNG` `VCC` ratings before powering).
  - **GND Star Rail:** Common ground tying battery negative, `MP1584`, `TB6612FNG`, `ESP32`, and `LFS-16A` together cleanly to minimize motor noise on analog/logic lines.
  - **Stripped Jumper Wires:** Low-current signal/control lines only (`< 500 mA`), never main battery or motor power lines.

---

## 4. ESP32 Pinout & Control Defaults
> Verify physical board silkscreen and sensor module polarity (`SENSOR_EN` active state) before first power-up.

- **LFS-16A Multiplexer Pins:**
  - `SENSOR_SIG` = GPIO `34` (ADC input-only)
  - `SENSOR_S0` = GPIO `25`
  - `SENSOR_S1` = GPIO `26`
  - `SENSOR_S2` = GPIO `27`
  - `SENSOR_S3` = GPIO `14`
  - `SENSOR_EN` = GPIO `13`
- **TB6612FNG Motor Driver Pins:**
  - `PWMA` = GPIO `18`, `AIN1` = GPIO `19`, `AIN2` = GPIO `21`
  - `PWMB` = GPIO `23`, `BIN1` = GPIO `16`, `BIN2` = GPIO `17`
  - `STBY` = GPIO `22`
- **Starter Motion & PID Parameters:**
  - `BASE_SPEED` = `125`, `MAX_SPEED` = `210` (PWM `0–255`)
  - `Kp` = `0.045`, `Ki` = `0.000`, `Kd` = `0.18`
  - Sensor position weights: `-7500` to `+7500` across 16 channels.