#include <Arduino.h>
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>

// ==========================================
// PIN DEFINITIONS (ESP32-WROOM-32 Safe Pinout)
// ==========================================
const int SENSOR_SIG = 34;  // ADC1_CH6 (input-only pin)
const int SENSOR_S0  = 16;
const int SENSOR_S1  = 17;
const int SENSOR_S2  = 18;
const int SENSOR_S3  = 19;

// TB6612FNG motor driver pins (STBY tied to +3V3)
const int PWMA = 14;
const int AIN1 = 13;
const int AIN2 = 32; // Moved from strapping pin GPIO 12 -> GPIO 32

const int PWMB = 25;
const int BIN1 = 26;
const int BIN2 = 27;

// Buzzer driver pin (GPIO4 -> 1k -> PN2222A base)
const int BUZZER_PIN = 4;

// ==========================================
// BLE (UART-like Nordic/FFE style)
// ==========================================
static const char* BLE_DEVICE_NAME = "Tangent-ESP32";
static BLEUUID BLE_SERVICE_UUID("0000ffe0-0000-1000-8000-00805f9b34fb");
static BLEUUID BLE_RX_UUID      ("0000ffe2-0000-1000-8000-00805f9b34fb"); // app -> ESP32 (write)
static BLEUUID BLE_TX_UUID      ("0000ffe1-0000-1000-8000-00805f9b34fb"); // ESP32 -> app (notify)

BLECharacteristic* g_bleTx = nullptr;
volatile bool g_bleConnected = false;
volatile bool g_bleConnEvent = false;
volatile bool g_bleDiscEvent = false;

static String g_bleRxAccum = "";
static String g_bleTxBuf = "";
static portMUX_TYPE g_bleMux = portMUX_INITIALIZER_UNLOCKED;
static const int BLE_CMD_QUEUE_MAX = 8;
static String g_bleCmdQueue[BLE_CMD_QUEUE_MAX];
static volatile int g_bleCmdHead = 0;
static volatile int g_bleCmdTail = 0;

static void bleEnqueueCommand(const String& cmd) {
  portENTER_CRITICAL(&g_bleMux);
  int next = (g_bleCmdHead + 1) % BLE_CMD_QUEUE_MAX;
  if (next != g_bleCmdTail) {
    g_bleCmdQueue[g_bleCmdHead] = cmd;
    g_bleCmdHead = next;
  }
  portEXIT_CRITICAL(&g_bleMux);
}

static bool bleDequeueCommand(String& out) {
  bool has = false;
  portENTER_CRITICAL(&g_bleMux);
  if (g_bleCmdTail != g_bleCmdHead) {
    out = g_bleCmdQueue[g_bleCmdTail];
    g_bleCmdTail = (g_bleCmdTail + 1) % BLE_CMD_QUEUE_MAX;
    has = true;
  }
  portEXIT_CRITICAL(&g_bleMux);
  return has;
}

class DualPrint : public Print {
public:
  size_t write(uint8_t c) override {
    Serial.write(c);
    char ch = (char)c;
    if (ch == '\r') return 1;
    if (ch == '\n') {
      flushBleLine();
    } else {
      if (g_bleTxBuf.length() < 240) g_bleTxBuf += ch;
      else { flushBleLine(); g_bleTxBuf += ch; }
    }
    return 1;
  }
  size_t write(const uint8_t *buffer, size_t size) override {
    Serial.write(buffer, size);
    for (size_t i = 0; i < size; i++) writeCharOnlyBle((char)buffer[i]);
    return size;
  }
  using Print::write;
  void flushBleLine() {
    if (g_bleTxBuf.length() == 0) return;
    if (g_bleConnected && g_bleTx != nullptr) {
      String out = g_bleTxBuf + "\n";
      const size_t CHUNK = 20;
      const size_t len = out.length();
      const uint8_t* ptr = (const uint8_t*)out.c_str();
      for (size_t i = 0; i < len; i += CHUNK) {
        size_t n = len - i;
        if (n > CHUNK) n = CHUNK;
        g_bleTx->setValue((uint8_t*)(ptr + i), n);
        g_bleTx->notify();
      }
    }
    g_bleTxBuf = "";
  }
private:
  void writeCharOnlyBle(char ch) {
    if (ch == '\r') return;
    if (ch == '\n') { flushBleLine(); return; }
    if (g_bleTxBuf.length() < 240) g_bleTxBuf += ch;
    else { flushBleLine(); g_bleTxBuf += ch; }
  }
};

DualPrint LOG;

static void handleBleRxBytes(const uint8_t* data, size_t len);

class BleServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer* pServer) override {
    g_bleConnected = true;
    g_bleConnEvent = true;
  }
  void onDisconnect(BLEServer* pServer) override {
    g_bleConnected = false;
    g_bleDiscEvent = true;
    BLEDevice::startAdvertising();
  }
};

class BleRxCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* pCharacteristic) override {
    auto rawVal = pCharacteristic->getValue();
    String v(rawVal.c_str());
    if (v.length() == 0) return;
    handleBleRxBytes((const uint8_t*)v.c_str(), v.length());
  }
};

static void serviceBleEvents() {
  if (g_bleConnEvent) {
    g_bleConnEvent = false;
    LOG.println("[BLE] Client connected");
  }
  if (g_bleDiscEvent) {
    g_bleDiscEvent = false;
    LOG.println("[BLE] Client disconnected");
  }
}

// Optional start/stop/pause switch (GPIO 33 with INPUT_PULLUP; -1 = disabled)
const int START_STOP_PIN = -1;

// Set to true to run Tests 1-5 on boot before calibration
const bool RUN_STARTUP_TESTS = false;

// Set to false during final competition runs to maximize PID loop speed
const bool ENABLE_RUN_TELEMETRY = true;

// ==========================================
// COMPETITION & HARDWARE CONSTANTS
// ==========================================
const int SENSOR_COUNT = 16;
const int ADC_SAMPLES  = 3;     // Balanced speed & averaging
const int SETTLE_US    = 25;    // Mux settling time

const unsigned long MAX_RUN_TIME_MS      = 180000UL;  // 3 minutes max per run
const unsigned long CALIBRATION_TIME_MS  = 5000UL;
const unsigned long CROSSING_HOLD_MS     = 25UL;

// Runtime-adjustable polarity & motor direction flags
bool BLACK_GIVES_LOWER_READING = false;
bool LEFT_MOTOR_REVERSED       = false;
bool RIGHT_MOTOR_REVERSED      = false;

int BASE_SPEED     = 105;  // Safe starting cruise speed
int MAX_SPEED      = 200;  // Now runtime-adjustable via SPEED:base,max
const int MIN_TURN_PWM = -35;  // Prevents harsh reverse wheel-lock jitter
const int SEARCH_SPEED = 70;   // Controlled spin speed when line is lost

// Safe starter PID: tune Kp first, then add small Kd (0.015 - 0.045)
float Kp = 0.020f;
float Ki = 0.000f;
float Kd = 0.000f;

int sensorRaw[16];
int sensorMin[16];
int sensorMax[16];
int sensorNorm[16];  // 0..1000 line strength per channel

long lastError             = 0;
float integral             = 0.0f;
float filteredDerivative   = 0.0f;
unsigned long lastTime     = 0;

unsigned long runStartMs      = 0;
unsigned long crossingHoldEnd = 0;
bool runActive                = false;
bool runFinishedByTimer       = false;

int lastPwmA = 0;
int lastPwmB = 0;
long lastPosition = 99999;
unsigned long splitLockEndMs = 0;
unsigned long lastTelemetryMs = 0;
const unsigned long TELEMETRY_IDLE_INTERVAL_MS = 150;
const unsigned long TELEMETRY_RUN_INTERVAL_MS  = 250;

// Non-blocking buzzer state
unsigned long buzzerOffMs = 0;

const int sensorPosition[16] = {
  -7500, -6500, -5500, -4500,
  -3500, -2500, -1500,  -500,
    500,  1500,  2500,  3500,
   4500,  5500,  6500,  7500
};

// ==========================================
// ACTUATOR & SENSOR HELPERS
// ==========================================
void beep(int durationMs = 120) {
  digitalWrite(BUZZER_PIN, HIGH);
  delay(durationMs);
  digitalWrite(BUZZER_PIN, LOW);
  buzzerOffMs = 0;
}

void beepAsync(int durationMs = 70) {
  unsigned long now = millis();
  unsigned long target = now + (unsigned long)durationMs;
  if (target > buzzerOffMs) buzzerOffMs = target;
  digitalWrite(BUZZER_PIN, HIGH);
}

void serviceBuzzer() {
  if (buzzerOffMs != 0 && (long)(millis() - buzzerOffMs) >= 0) {
    digitalWrite(BUZZER_PIN, LOW);
    buzzerOffMs = 0;
  }
}

void setMotorDir(int in1, int in2, int dir) {
  if (dir > 0) {
    digitalWrite(in1, HIGH);
    digitalWrite(in2, LOW);
  } else if (dir < 0) {
    digitalWrite(in1, LOW);
    digitalWrite(in2, HIGH);
  } else {
    digitalWrite(in1, LOW);
    digitalWrite(in2, LOW);
  }
}

void setMotor(int speed, int pwmPin, int in1, int in2, bool reversed) {
  speed = constrain(speed, -255, 255);
  if (reversed) speed = -speed;

  if (speed > 0) {
    setMotorDir(in1, in2, 1);
  } else if (speed < 0) {
    setMotorDir(in1, in2, -1);
  } else {
    setMotorDir(in1, in2, 0);
  }

  ledcWrite(pwmPin, abs(speed));
}

void driveMotors(int leftSpeed, int rightSpeed) {
  leftSpeed = constrain(leftSpeed, -255, 255);
  rightSpeed = constrain(rightSpeed, -255, 255);
  lastPwmA = leftSpeed;
  lastPwmB = rightSpeed;
  setMotor(leftSpeed, PWMA, AIN1, AIN2, LEFT_MOTOR_REVERSED);
  setMotor(rightSpeed, PWMB, BIN1, BIN2, RIGHT_MOTOR_REVERSED);
}

void stopRobot() {
  driveMotors(0, 0);
}

void selectSensor(int channel) {
  channel &= 0x0F;
  digitalWrite(SENSOR_S0, (channel >> 0) & 0x01);
  digitalWrite(SENSOR_S1, (channel >> 1) & 0x01);
  digitalWrite(SENSOR_S2, (channel >> 2) & 0x01);
  digitalWrite(SENSOR_S3, (channel >> 3) & 0x01);
  delayMicroseconds(SETTLE_US);
}

int readSensorAveraged(int channel, int samples = ADC_SAMPLES) {
  selectSensor(channel);
  analogRead(SENSOR_SIG);  // dummy read after mux switch
  long sum = 0;
  for (int i = 0; i < samples; i++) {
    sum += analogRead(SENSOR_SIG);
    delayMicroseconds(4);
  }
  return (int)(sum / samples);
}

void readAllSensors() {
  for (int i = 0; i < SENSOR_COUNT; i++) {
    sensorRaw[i] = readSensorAveraged(i);
  }
}

void printAllSensorsOnce() {
  readAllSensors();
  for (int ch = 0; ch < SENSOR_COUNT; ch++) {
    LOG.print(sensorRaw[ch]);
    if (ch < SENSOR_COUNT - 1) LOG.print("\t");
  }
  LOG.println();
}

void printCsv16(const char* prefix, int *values) {
  LOG.print(prefix);
  for (int i = 0; i < SENSOR_COUNT; i++) {
    LOG.print(values[i]);
    if (i < SENSOR_COUNT - 1) LOG.print(",");
  }
  LOG.println();
}

void printMinMax() {
  LOG.print("SMIN:");
  for (int i = 0; i < SENSOR_COUNT; i++) {
    LOG.print(sensorMin[i]);
    if (i < SENSOR_COUNT - 1) LOG.print(",");
  }
  LOG.println();

  LOG.print("SMAX:");
  for (int i = 0; i < SENSOR_COUNT; i++) {
    LOG.print(sensorMax[i]);
    if (i < SENSOR_COUNT - 1) LOG.print(",");
  }
  LOG.println();
}

void printConfig() {
  LOG.printf("CFG:%d,%d,%d,%d\n",
             BLACK_GIVES_LOWER_READING ? 1 : 0,
             LEFT_MOTOR_REVERSED ? 1 : 0,
             RIGHT_MOTOR_REVERSED ? 1 : 0,
             BASE_SPEED);
  LOG.printf("PID:%.4f,%.4f,%.4f\n", Kp, Ki, Kd);
  LOG.printf("SPEED:%d,%d\n", BASE_SPEED, MAX_SPEED);
}

void emitTelemetry(bool force, bool includeDetails = false) {
  unsigned long nowMs = millis();
  if (runActive && !ENABLE_RUN_TELEMETRY && !force) return;
  unsigned long interval = runActive ? TELEMETRY_RUN_INTERVAL_MS : TELEMETRY_IDLE_INTERVAL_MS;
  if (!force && (nowMs - lastTelemetryMs < interval)) return;
  lastTelemetryMs = nowMs;

  unsigned long elapsed = runActive ? (nowMs - runStartMs) : 0UL;
  const char* state = runFinishedByTimer ? "FINISHED" : (runActive ? "RUNNING" : "PAUSED");
  long err = (lastPosition == 99999 || lastPosition == 88888) ? lastError : lastPosition;

  LOG.printf("TELEM:%s,%lu,%ld,%ld,%d,%d\n", state, elapsed, lastPosition, err, lastPwmA, lastPwmB);
  if (includeDetails || !runActive) {
    printCsv16("RAW:", sensorRaw);
    printCsv16("NORM:", sensorNorm);
    printMinMax();
    printConfig();
  }
}

// ==========================================
// TEST SEQUENCE (Matches Tests 1 - 5)
// ==========================================
void runSingleMotorTest(int pwmPin, int in1, int in2, int dir, int pwmVal, int ms) {
  setMotorDir(in1, in2, dir);
  ledcWrite(pwmPin, pwmVal);
  delay(ms);
  setMotorDir(in1, in2, 0);
  ledcWrite(pwmPin, 0);
}

void runBothMotorsTest(int dirA, int pwmA, int dirB, int pwmB, int ms) {
  setMotorDir(AIN1, AIN2, dirA);
  setMotorDir(BIN1, BIN2, dirB);
  ledcWrite(PWMA, pwmA);
  ledcWrite(PWMB, pwmB);
  delay(ms);
  setMotorDir(AIN1, AIN2, 0);
  setMotorDir(BIN1, BIN2, 0);
  ledcWrite(PWMA, 0);
  ledcWrite(PWMB, 0);
}

void runHardwareTests() {
  stopRobot();
  LOG.println("TEST:START");

  LOG.println("1. Motor A (fwd/rev)...");
  runSingleMotorTest(PWMA, AIN1, AIN2, 1, 100, 500);
  delay(300);
  runSingleMotorTest(PWMA, AIN1, AIN2, -1, 100, 500);
  delay(500);

  LOG.println("2. Motor B (fwd/rev)...");
  runSingleMotorTest(PWMB, BIN1, BIN2, 1, 100, 500);
  delay(300);
  runSingleMotorTest(PWMB, BIN1, BIN2, -1, 100, 500);
  delay(500);

  LOG.println("3. Motor A & B together (fwd/rev)...");
  runBothMotorsTest(1, 100, 1, 100, 500);
  delay(300);
  runBothMotorsTest(-1, 100, -1, 100, 500);
  delay(500);

  LOG.println("4. Buzzer Test...");
  beep(700);
  delay(300);

  LOG.println("5. Sample 16 IR channels...");
  printAllSensorsOnce();
  LOG.println("TEST:DONE");
}

// ==========================================
// CALIBRATION & LINE POSITION
// ==========================================
void calibrateSensors() {
  stopRobot();
  LOG.println("CAL:RUNNING");
  LOG.println("CALIBRATION STARTED (5s): Sweep across WHITE Star Flex and BLACK line.");
  beep(100);

  for (int i = 0; i < SENSOR_COUNT; i++) {
    sensorMin[i] = 4095;
    sensorMax[i] = 0;
    sensorNorm[i] = 0;
  }

  unsigned long start = millis();
  unsigned long lastProgressMs = 0;
  while (millis() - start < CALIBRATION_TIME_MS) {
    readAllSensors();
    for (int i = 0; i < SENSOR_COUNT; i++) {
      if (sensorRaw[i] < sensorMin[i]) sensorMin[i] = sensorRaw[i];
      if (sensorRaw[i] > sensorMax[i]) sensorMax[i] = sensorRaw[i];
    }
    unsigned long now = millis();
    if (now - lastProgressMs >= 250) {
      lastProgressMs = now;
      int pct = (int)((now - start) * 100UL / CALIBRATION_TIME_MS);
      if (pct > 99) pct = 99;
      LOG.printf("CAL:RUNNING,%d\n", pct);
    }
    serviceBuzzer();
    delay(5);
  }

  LOG.println("CAL:RUNNING,100");
  beep(200);
  LOG.println("CALIBRATION COMPLETE");
  for (int i = 0; i < SENSOR_COUNT; i++) {
    LOG.printf("Ch %2d | Min: %4d | Max: %4d | Span: %4d\n",
               i, sensorMin[i], sensorMax[i], sensorMax[i] - sensorMin[i]);
  }
  printMinMax();
  LOG.println("CAL:READY");
}

long calculateLinePosition() {
  readAllSensors();

  int activeSensors = 0;
  for (int i = 0; i < SENSOR_COUNT; i++) {
    int range = sensorMax[i] - sensorMin[i];
    if (range < 150) {
      sensorNorm[i] = 0;
      continue;
    }

    int strength = BLACK_GIVES_LOWER_READING
      ? map(sensorRaw[i], sensorMin[i], sensorMax[i], 1000, 0)
      : map(sensorRaw[i], sensorMin[i], sensorMax[i], 0, 1000);

    strength = constrain(strength, 0, 1000);
    if (strength < 150) strength = 0;
    sensorNorm[i] = strength;

    if (strength > 450) {
      activeSensors++;
    }
  }

  // 1. Wide horizontal crossbar (inside Diamond IV or top of Triangle VIII)
  if (activeSensors >= 9) {
    lastPosition = 88888;
    return 88888;
  }

  // 2. Group contiguous active sensors into clusters (sorted Left -> Right)
  long clusterPos[8];
  int clusterCount = 0;

  bool inCluster = false;
  long wSum = 0;
  long tWeight = 0;

  for (int i = 0; i < SENSOR_COUNT; i++) {
    if (sensorNorm[i] > 0) {
      inCluster = true;
      wSum += (long)sensorNorm[i] * sensorPosition[i];
      tWeight += sensorNorm[i];
    } else if (inCluster) {
      if (tWeight >= 350 && clusterCount < 8) {
        clusterPos[clusterCount++] = wSum / tWeight;
      }
      inCluster = false;
      wSum = 0;
      tWeight = 0;
    }
  }
  if (inCluster && tWeight >= 350 && clusterCount < 8) {
    clusterPos[clusterCount++] = wSum / tWeight;
  }

  if (clusterCount == 0) {
    lastPosition = 99999;
    return 99999; // Line lost
  }

  // 3. Single line visible: normal PID tracking
  if (clusterCount == 1) {
    lastPosition = clusterPos[0];
    return lastPosition;
  }

  // 4. THREE lines visible (Diamond IV or Triangle VIII):
  // clusterPos[0] = Left outer edge, clusterPos[1] = Middle line, clusterPos[2] = Right outer edge
  if (clusterCount >= 3) {
    lastPosition = clusterPos[1];
    return lastPosition;
  }

  // 5. TWO lines visible (angled entry into Diamond IV or one outer edge dropped out):
  // If clusterPos[0] is straight ahead (left wall) and clusterPos[1] branches right (middle line), pick clusterPos[1]
  if (abs(clusterPos[0]) < 1200 && clusterPos[1] > 2000) {
    lastPosition = clusterPos[1];
  } else {
    lastPosition = (abs(clusterPos[0]) < abs(clusterPos[1])) ? clusterPos[0] : clusterPos[1];
  }

  return lastPosition;
}

// ==========================================
// RUN STATE & LINE FOLLOWING
// ==========================================
void startRun() {
  if (runFinishedByTimer) {
    LOG.println("Max 3-minute run time reached. Reset or recalibrate for a new run.");
    return;
  }
  integral = 0.0f;
  filteredDerivative = 0.0f;

  // Seed lastError from current sensor position if visible
  long initialPos = calculateLinePosition();
  lastError = (initialPos != 99999 && initialPos != 88888) ? initialPos : 0;

  lastTime = micros();
  runStartMs = millis();
  crossingHoldEnd = 0;
  runActive = true;
  beep(120);
  LOG.println("ACK:START");
  LOG.println("AUTONOMOUS RUN STARTED");
  emitTelemetry(true, true);
}

void pauseRun(const char* reason) {
  stopRobot();
  runActive = false;
  LOG.println("ACK:PAUSE");
  LOG.printf("RUN PAUSED/STOPPED (%s)\n", reason);
  emitTelemetry(true, true);
}

void handleSerialCommand(char cmd) {
  if (cmd == 's' || cmd == 'S') {
    startRun();
  } else if (cmd == 'p' || cmd == 'P') {
    pauseRun("serial command");
  } else if (cmd == 'c' || cmd == 'C') {
    pauseRun("recalibrating");
    runFinishedByTimer = false;
    calibrateSensors();
    emitTelemetry(true, true);
  } else if (cmd == 't' || cmd == 'T') {
    pauseRun("hardware test");
    runHardwareTests();
    emitTelemetry(true, true);
  }
}

static void handleCommandLine(String cmd) {
  cmd.trim();
  if (cmd.length() == 0) return;
  if (cmd.length() == 1) {
    handleSerialCommand(cmd[0]);
    return;
  }

  if (cmd.startsWith("PID:")) {
    float nkp = Kp, nki = Ki, nkd = Kd;
    if (sscanf(cmd.c_str(), "PID:%f,%f,%f", &nkp, &nki, &nkd) == 3) {
      bool changed = (nkp != Kp) || (nki != Ki) || (nkd != Kd);
      Kp = nkp; Ki = nki; Kd = nkd;
      if (changed) {
        integral = 0.0f;
        filteredDerivative = 0.0f;
        beepAsync(65);
      }
      LOG.printf("PID:%.4f,%.4f,%.4f\n", Kp, Ki, Kd);
    }
  } else if (cmd.startsWith("SPEED:")) {
    int nb = BASE_SPEED, nm = MAX_SPEED;
    if (sscanf(cmd.c_str(), "SPEED:%d,%d", &nb, &nm) == 2) {
      nm = constrain(nm, 50, 255);
      nb = constrain(nb, 0, nm);
      bool changed = (nb != BASE_SPEED) || (nm != MAX_SPEED);
      BASE_SPEED = nb;
      MAX_SPEED = nm;
      if (changed) {
        beepAsync(90);
      }
      LOG.printf("SPEED:%d,%d\n", BASE_SPEED, MAX_SPEED);
    }
  } else if (cmd.startsWith("INV:")) {
    int inv = 0;
    if (sscanf(cmd.c_str(), "INV:%d", &inv) == 1) {
      BLACK_GIVES_LOWER_READING = (inv != 0);
      printConfig();
    }
  } else if (cmd.startsWith("DIR:")) {
    int revL = 0, revR = 0;
    if (sscanf(cmd.c_str(), "DIR:%d,%d", &revL, &revR) == 2) {
      LEFT_MOTOR_REVERSED = (revL != 0);
      RIGHT_MOTOR_REVERSED = (revR != 0);
      printConfig();
    }
  } else if (cmd == "CFG?" || cmd == "cfg?") {
    printConfig();
  } else if (cmd == "CAL:BEGIN") {
    handleSerialCommand('c');
  } else if (cmd == "STOP") {
    handleSerialCommand('p');
  } else if (cmd == "START") {
    handleSerialCommand('s');
  }
}

static void handleBleRxBytes(const uint8_t* data, size_t len) {
  for (size_t i = 0; i < len; i++) {
    char c = (char)data[i];
    if (c == '\r') continue;
    if (c == '\n') {
      String cmd = g_bleRxAccum;
      g_bleRxAccum = "";
      cmd.trim();
      if (cmd.length() > 0) bleEnqueueCommand(cmd);
      continue;
    }
    if (g_bleRxAccum.length() < 120) g_bleRxAccum += c;
    else g_bleRxAccum = "";
  }
  if (g_bleRxAccum.length() == 1 && strchr("sSpPcCtT", g_bleRxAccum[0])) {
    String cmd = g_bleRxAccum;
    g_bleRxAccum = "";
    bleEnqueueCommand(cmd);
  }
}

void handleSerialCommands() {
  static String line = "";
  while (Serial.available() > 0) {
    char c = (char)Serial.read();
    if (c == '\r') continue;
    if (c == '\n') {
      String cmd = line;
      line = "";
      cmd.trim();
      if (cmd.length() > 0) handleCommandLine(cmd);
      continue;
    }
    if ((c == 's' || c == 'S' || c == 'p' || c == 'P' ||
         c == 'c' || c == 'C' || c == 't' || c == 'T') && line.length() == 0) {
      handleSerialCommand(c);
      continue;
    }
    line += c;
    if (line.length() > 120) line = "";
  }

  String bleCmd;
  while (bleDequeueCommand(bleCmd)) {
    handleCommandLine(bleCmd);
  }
}

void handleStartStopControls() {
  handleSerialCommands();

  if (START_STOP_PIN >= 0) {
    static unsigned long lastBtnMs = 0;
    static int lastState = HIGH;
    int reading = digitalRead(START_STOP_PIN);
    if (reading == LOW && lastState == HIGH && (millis() - lastBtnMs > 250)) {
      lastBtnMs = millis();
      if (runActive) {
        pauseRun("button press");
      } else {
        startRun();
      }
    }
    lastState = reading;
  }
}

void followLine() {
  unsigned long nowMs = millis();

  if (nowMs - runStartMs >= MAX_RUN_TIME_MS) {
    stopRobot();
    runActive = false;
    runFinishedByTimer = true;
    beep(300);
    LOG.println("ACK:STOP");
    LOG.println("3-MINUTE LIMIT REACHED - STOPPED");
    emitTelemetry(true, true);
    return;
  }

  if (nowMs < crossingHoldEnd) {
    driveMotors(BASE_SPEED, BASE_SPEED);
    emitTelemetry(false, false);
    return;
  }

    long position = calculateLinePosition();

  // Crossbar (88888) or 3-way Vertex Apex (77777): drive straight so outer diagonals don't pull the robot
    if (position == 88888) {
    crossingHoldEnd = nowMs + CROSSING_HOLD_MS;
    driveMotors(BASE_SPEED, BASE_SPEED);
    emitTelemetry(false, false);
    return;
  }

  if (position == 99999) {
    integral = 0.0f;
    filteredDerivative = 0.0f;
    if (lastError > 0) {
      driveMotors(SEARCH_SPEED, -SEARCH_SPEED);
    } else if (lastError < 0) {
      driveMotors(-SEARCH_SPEED, SEARCH_SPEED);
    } else {
      driveMotors(SEARCH_SPEED, -SEARCH_SPEED);
    }
    emitTelemetry(false, false);
    return;
  }

  long error = position;
  unsigned long nowUs = micros();
  float dt = (nowUs - lastTime) / 1000000.0f;
  if (dt <= 0.0f || dt > 0.1f) {
    dt = 0.01f;
  }
  lastTime = nowUs;

  integral += error * dt;
  integral = constrain(integral, -5000.0f, 5000.0f);

  float rawDerivative = (error - lastError) / dt;
  filteredDerivative = 0.70f * filteredDerivative + 0.30f * rawDerivative;
  float correction = (Kp * error) + (Ki * integral) + (Kd * filteredDerivative);
  correction = constrain(correction, -(float)MAX_SPEED, (float)MAX_SPEED);
  lastError = error;

  int leftSpeed  = constrain(BASE_SPEED + (int)correction, MIN_TURN_PWM, MAX_SPEED);
  int rightSpeed = constrain(BASE_SPEED - (int)correction, MIN_TURN_PWM, MAX_SPEED);

  driveMotors(leftSpeed, rightSpeed);
  emitTelemetry(false, false);
}

void setup() {
  Serial.begin(115200);

  BLEDevice::init(BLE_DEVICE_NAME);
  BLEServer* server = BLEDevice::createServer();
  server->setCallbacks(new BleServerCallbacks());
  BLEService* service = server->createService(BLE_SERVICE_UUID);
  g_bleTx = service->createCharacteristic(BLE_TX_UUID, BLECharacteristic::PROPERTY_NOTIFY | BLECharacteristic::PROPERTY_READ);
  g_bleTx->addDescriptor(new BLE2902());
  BLECharacteristic* rx = service->createCharacteristic(BLE_RX_UUID, BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR);
  rx->setCallbacks(new BleRxCallbacks());
  service->start();
  BLEAdvertising* advertising = BLEDevice::getAdvertising();
  advertising->addServiceUUID(BLE_SERVICE_UUID);
  advertising->setScanResponse(true);
  BLEDevice::startAdvertising();
  LOG.println("[BLE] Advertising as Tangent-ESP32 (service 0000ffe0...)");

  pinMode(SENSOR_S0, OUTPUT);
  pinMode(SENSOR_S1, OUTPUT);
  pinMode(SENSOR_S2, OUTPUT);
  pinMode(SENSOR_S3, OUTPUT);

  pinMode(AIN1, OUTPUT);
  pinMode(AIN2, OUTPUT);
  pinMode(BIN1, OUTPUT);
  pinMode(BIN2, OUTPUT);
  pinMode(BUZZER_PIN, OUTPUT);
  digitalWrite(BUZZER_PIN, LOW);

  if (START_STOP_PIN >= 0) {
    pinMode(START_STOP_PIN, INPUT_PULLUP);
  }

  ledcAttach(PWMA, 20000, 8);
  ledcAttach(PWMB, 20000, 8);

  stopRobot();
  LOG.println("\nCYBER GENIUS LINE FOLLOWER READY");
  delay(500);

  if (RUN_STARTUP_TESTS) {
    runHardwareTests();
  }

  calibrateSensors();
  LOG.println("Send 's' over Serial (or press start button) to begin autonomous run.");
  emitTelemetry(true, true);
}

void loop() {
  serviceBleEvents();
  serviceBuzzer();
  handleStartStopControls();

  if (runActive) {
    followLine();
  } else {
    stopRobot();
    static unsigned long lastIdleSampleMs = 0;
    unsigned long nowMs = millis();
    if (nowMs - lastIdleSampleMs >= TELEMETRY_IDLE_INTERVAL_MS) {
      lastIdleSampleMs = nowMs;
      lastPosition = calculateLinePosition();
      emitTelemetry(true, true);
    }
  }
}