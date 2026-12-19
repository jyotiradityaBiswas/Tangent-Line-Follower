# Tangent Remote (Real BLE)

Flutter app for the Tangent ESP32 line-following robot, wired to **real hardware over Bluetooth LE** (no mock/simulated data path).

## Real firmware interface (`TangentCode.cpp`)
- Serial (USB debug): `115200`
- BLE device: `Tangent-ESP32` (Nordic UART-style)
  - Service: `0000FFE0-0000-1000-8000-00805F9B34FB`
  - RX (app -> ESP32 write): `0000FFE2-0000-1000-8000-00805F9B34FB`
  - TX (ESP32 -> app notify): `0000FFE1-0000-1000-8000-00805F9B34FB`
- Commands (same as serial): `s` start/resume, `p` pause/stop, `c` recalibrate, `t` hardware tests 1-5
- Optional line commands: `PID:<kp>,<ki>,<kd>`, `SPEED:<base>,<max>`, `CFG?`
- Live telemetry (newline-delimited, sent over USB serial and BLE notify): `TELEM`, `RAW`, `NORM`, `SMIN/SMAX`, `CFG`, `PID`, `SPEED`, `ACK:*`, `CAL:RUNNING|READY`

## Run (end-to-end)
1. Flash the updated `TangentCode.cpp` to the ESP32 (keep existing pinouts/core behavior).
2. Install/run the Flutter app on an Android phone:
   ```powershell
   C:\Users\ACER\develop\flutter\bin\flutter.bat pub get
   C:\Users\ACER\develop\flutter\bin\flutter.bat run -d <android-device>
   ```
3. Power on the robot. In the app open **Connect** -> **REFRESH** -> select `Tangent-ESP32` -> **CONNECT**.
4. Use controls:
   - `START` sends `s`, `PAUSE/RESUME` sends `p`/`s`, `STOP` sends `p`
   - `CALIBRATE` sends `c` (5s sweep), `TESTS` sends `t`
   - PID/Speed edits send `PID:<kp>,<ki>,<kd>` / `SPEED:<base>,<max>`
5. Open **Console** to see whatever the robot prints (live BLE stream of firmware logs/telemetry).

## Notes
- No mock/simulated sensor/run data is used by the app.
- Manual steering is not provided (competition rule).
- The app launcher icon is generated from `AppIcon.svg`; regenerate Android and Windows icons with `python tools/generate_app_icons.py` after editing the SVG.
- Android BLE permissions are declared in `android/app/src/main/AndroidManifest.xml` (grant Bluetooth/Location as required by Android version).
