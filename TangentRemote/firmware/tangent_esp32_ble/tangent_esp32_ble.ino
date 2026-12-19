/**
 * Tangent ESP32 BLE firmware (starter)
 * Board: ESP32-WROOM-32
 * Sensor: LFS-16A (16-channel analog mux)
 * Driver: TB6612FNG
 *
 * BLE protocol matches the Tangent Flutter app:
 *   App -> ESP32 (newline-terminated):
 *     START | STOP | PAUSE | CAL:BEGIN | CAL:SAVE | STATS:RESET
 *     PID:<kp>,<ki>,<kd>
 *     SPEED:<base>,<max>
 *
 *   ESP32 -> App:
 *     ACK:<cmd>
 *     TIME:<ms>                 (on stop / finish)
 *     SENS:<16-bit-hex-mask>    (throttled)
 *     STAT:<pos>,<err>,<loopHz>,<health>
 *     PID:<kp>,<ki>,<kd>
 *     SPEED:<base>,<max>
 *     CAL:RUNNING|READY|SAVED|ERROR
 *
 * Notes:
 * - Do NOT stream 16 raw analog values every loop over BLE.
 * - This is a functional starter; verify pin polarity/wiring before full-speed runs.
 * - SENSOR_EN polarity depends on the LFS-16A module revision. Adjust SENSOR_EN_ACTIVE.
 */

#include <Arduino.h>
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>
#include <EEPROM.h>

// ===================== USER CONFIG =====================
#define DEVICE_NAME "Tangent"

// BLE UUIDs (match Flutter app defaults)
static BLEUUID SERVICE_UUID("0000ffe0-0000-1000-8000-00805f9b34fb");
static BLEUUID RX_UUID     ("0000ffe2-0000-1000-8000-00805f9b34fb"); // write (phone -> ESP32)
static BLEUUID TX_UUID     ("0000ffe1-0000-1000-8000-00805f9b34fb"); // notify (ESP32 -> phone)

// LFS-16A multiplexer pins
static const int SENSOR_SIG = 34; // ADC input-only
static const int SENSOR_S0  = 25;
static const int SENSOR_S1  = 26;
static const int SENSOR_S2  = 27;
static const int SENSOR_S3  = 14;
static const int SENSOR_EN  = 13;
static const bool SENSOR_EN_ACTIVE = LOW; // set HIGH if your module enables on HIGH

// TB6612FNG pins
static const int PWMA = 18;
static const int AIN1 = 19;
static const int AIN2 = 21;
static const int PWMB = 23;
static const int BIN1 = 16;
static const int BIN2 = 17;
static const int STBY = 22;

// PWM
static const int PWM_FREQ = 20000;
static const int PWM_RES  = 8; // 0-255
static const int CH_A = 0;
static const int CH_B = 1;

// Control defaults
float Kp = 0.045f;
float Ki = 0.000f;
float Kd = 0.180f;
int BASE_SPEED = 125;
int MAX_SPEED  = 210;

// Sensor
static const int SENSOR_COUNT = 16;
static const int SENSOR_WEIGHTS[SENSOR_COUNT] = {
  -7500, -6500, -5500, -4500, -3500, -2500, -1500, -500,
    500,  1500,  2500,  3500,  4500,  5500,  6500, 7500
};
static const int ADC_MAX = 4095;
static const int LINE_THRESHOLD_DEFAULT = 2000; // used until calibrated
static const uint16_t EEPROM_MAGIC = 0x54A1;

// Timing
static const uint32_t SENSOR_PERIOD_MS = 10;  // 100 Hz internal read
static const uint32_t BLE_SENS_PERIOD_MS = 66; // ~15 Hz
static const uint32_t BLE_STAT_PERIOD_MS = 200; // 5 Hz
static const uint32_t MAX_RUN_MS = 180000; // 3 minutes

// ===================== STATE =====================
BLECharacteristic* txChar = nullptr;
bool bleConnected = false;
String rxBuffer;

enum RunState { IDLE, RUNNING, PAUSED, STOPPED };
RunState runState = IDLE;

bool calibrating = false;
uint32_t calStartMs = 0;
static const uint32_t CAL_WINDOW_MS = 4000; // app triggers during 20s pre-start window

int sensorRaw[SENSOR_COUNT] = {0};
int sensorMin[SENSOR_COUNT];
int sensorMax[SENSOR_COUNT];
uint16_t sensorMask = 0;
int lastLinePos = 0;
bool lineSeen = false;

float pidIntegral = 0;
float lastError = 0;
uint32_t lastPidMs = 0;
uint32_t runStartMs = 0;
uint32_t elapsedMs = 0;

uint32_t lastSensorMs = 0;
uint32_t lastSensTxMs = 0;
uint32_t lastStatTxMs = 0;
uint32_t loopCount = 0;
uint32_t lastLoopRateMs = 0;
float loopHz = 0;
uint32_t rxCount = 0;
uint32_t txCount = 0;

struct PersistedConfig {
  uint16_t magic;
  float kp;
  float ki;
  float kd;
  int baseSpeed;
  int maxSpeed;
  int sMin[SENSOR_COUNT];
  int sMax[SENSOR_COUNT];
};

// ===================== UTIL =====================
void bleSend(const String& msg) {
  if (!bleConnected || !txChar) return;
  String out = msg + "\n";
  txChar->setValue(out.c_str());
  txChar->notify();
  txCount++;
  Serial.println("TX: " + msg);
}

void setStandby(bool enabled) {
  digitalWrite(STBY, enabled ? HIGH : LOW);
}

void setMotorRaw(int left, int right) {
  left = constrain(left, -255, 255);
  right = constrain(right, -255, 255);

  // Left motor (A)
  if (left >= 0) { digitalWrite(AIN1, HIGH); digitalWrite(AIN2, LOW); }
  else           { digitalWrite(AIN1, LOW);  digitalWrite(AIN2, HIGH); left = -left; }
  ledcWrite(CH_A, left);

  // Right motor (B)
  if (right >= 0) { digitalWrite(BIN1, HIGH); digitalWrite(BIN2, LOW); }
  else            { digitalWrite(BIN1, LOW);  digitalWrite(BIN2, HIGH); right = -right; }
  ledcWrite(CH_B, right);
}

void stopMotors() {
  ledcWrite(CH_A, 0);
  ledcWrite(CH_B, 0);
  digitalWrite(AIN1, LOW); digitalWrite(AIN2, LOW);
  digitalWrite(BIN1, LOW); digitalWrite(BIN2, LOW);
}

void selectMux(uint8_t channel) {
  digitalWrite(SENSOR_S0, (channel & 0x01) ? HIGH : LOW);
  digitalWrite(SENSOR_S1, (channel & 0x02) ? HIGH : LOW);
  digitalWrite(SENSOR_S2, (channel & 0x04) ? HIGH : LOW);
  digitalWrite(SENSOR_S3, (channel & 0x08) ? HIGH : LOW);
}

int readSensorChannel(uint8_t channel) {
  selectMux(channel);
  delayMicroseconds(80); // mux settle time; tune as needed
  // Simple average for noise reduction.
  uint32_t sum = 0;
  const int N = 4;
  for (int i = 0; i < N; i++) { sum += analogRead(SENSOR_SIG); }
  return (int)(sum / N);
}

void readSensors() {
  for (int i = 0; i < SENSOR_COUNT; i++) {
    sensorRaw[i] = readSensorChannel((uint8_t)i);
  }
}

bool sensorIsOnLine(int i) {
  // Calibrated: use midpoint between captured min/max.
  int minV = sensorMin[i];
  int maxV = sensorMax[i];
  int threshold;
  if (maxV - minV > 200) {
    threshold = minV + (maxV - minV) / 2;
  } else {
    threshold = LINE_THRESHOLD_DEFAULT;
  }
  // On white surface readings are usually lower and on black line higher for many
  // reflective arrays, but this depends on module. Invert if needed.
  return sensorRaw[i] > threshold;
}

void updateSensorMaskAndPosition() {
  sensorMask = 0;
  long weightedSum = 0;
  int activeCount = 0;

  for (int i = 0; i < SENSOR_COUNT; i++) {
    bool on = sensorIsOnLine(i);
    if (on) {
      sensorMask |= (uint16_t)(1 << (15 - i)); // S0 is MSB in our mask convention
      weightedSum += SENSOR_WEIGHTS[i];
      activeCount++;
    }
  }

  if (activeCount > 0) {
    lastLinePos = (int)(weightedSum / activeCount);
    lineSeen = true;
  } else {
    // Line lost: keep lastLinePos but mark lost.
    lineSeen = false;
  }
}

void resetPid() {
  pidIntegral = 0;
  lastError = 0;
  lastPidMs = millis();
}

void applyPid() {
  uint32_t now = millis();
  float dt = (now - lastPidMs) / 1000.0f;
  if (dt <= 0) dt = 0.001f;
  lastPidMs = now;

  float error = (float)lastLinePos; // target is centered (0)
  pidIntegral += error * dt;
  pidIntegral = constrain(pidIntegral, -5000, 5000); // anti-windup
  float derivative = (error - lastError) / dt;
  float correction = (Kp * error) + (Ki * pidIntegral) + (Kd * derivative);
  lastError = error;

  int left = BASE_SPEED + (int)correction;
  int right = BASE_SPEED - (int)correction;

  // If line is lost, gently turn toward last seen side instead of stopping dead.
  if (!lineSeen) {
    if (lastLinePos > 0) { left = BASE_SPEED; right = -BASE_SPEED / 2; }
    else                 { left = -BASE_SPEED / 2; right = BASE_SPEED; }
  }

  left = constrain(left, -MAX_SPEED, MAX_SPEED);
  right = constrain(right, -MAX_SPEED, MAX_SPEED);
  setMotorRaw(left, right);
}

void sendPid() { bleSend("PID:" + String(Kp, 4) + "," + String(Ki, 4) + "," + String(Kd, 4)); }
void sendSpeed() { bleSend("SPEED:" + String(BASE_SPEED) + "," + String(MAX_SPEED)); }
void sendCal(const String& state) { bleSend("CAL:" + state); }

void sendSensorMask() {
  char buf[16];
  sprintf(buf, "SENS:0x%04X", sensorMask);
  bleSend(String(buf));
}

void sendStat() {
  float health = bleConnected ? 1.0f : 0.0f;
  String msg = "STAT:" + String(lastLinePos) + "," + String((int)lastLinePos) + "," + String(loopHz, 1) + "," + String(health, 2);
  bleSend(msg);
}

void beginRun() {
  runState = RUNNING;
  runStartMs = millis();
  elapsedMs = 0;
  resetPid();
  setStandby(true);
  bleSend("ACK:START");
}

void pauseRun() {
  if (runState == RUNNING) {
    elapsedMs = millis() - runStartMs;
    runState = PAUSED;
    stopMotors();
    bleSend("ACK:PAUSE");
  } else if (runState == PAUSED) {
    runStartMs = millis() - elapsedMs;
    runState = RUNNING;
    resetPid();
    bleSend("ACK:START"); // resume
  }
}

void stopRun(const char* reason = "STOP") {
  if (runState == RUNNING) {
    elapsedMs = millis() - runStartMs;
  }
  runState = STOPPED;
  stopMotors();
  bleSend(String("ACK:") + reason);
  bleSend("TIME:" + String(elapsedMs));
  Serial.print("Run stopped, ms="); Serial.println(elapsedMs);
}

void beginCalibration() {
  calibrating = true;
  calStartMs = millis();
  for (int i = 0; i < SENSOR_COUNT; i++) {
    sensorMin[i] = ADC_MAX;
    sensorMax[i] = 0;
  }
  sendCal("RUNNING");
}

void updateCalibration() {
  if (!calibrating) return;
  for (int i = 0; i < SENSOR_COUNT; i++) {
    if (sensorRaw[i] < sensorMin[i]) sensorMin[i] = sensorRaw[i];
    if (sensorRaw[i] > sensorMax[i]) sensorMax[i] = sensorRaw[i];
  }
  if (millis() - calStartMs >= CAL_WINDOW_MS) {
    calibrating = false;
    sendCal("READY");
  }
}

void saveCalibration() {
  PersistedConfig cfg;
  cfg.magic = EEPROM_MAGIC;
  cfg.kp = Kp; cfg.ki = Ki; cfg.kd = Kd;
  cfg.baseSpeed = BASE_SPEED; cfg.maxSpeed = MAX_SPEED;
  for (int i = 0; i < SENSOR_COUNT; i++) { cfg.sMin[i] = sensorMin[i]; cfg.sMax[i] = sensorMax[i]; }
  EEPROM.put(0, cfg);
  EEPROM.commit();
  sendCal("SAVED");
}

void loadCalibration() {
  PersistedConfig cfg;
  EEPROM.get(0, cfg);
  if (cfg.magic != EEPROM_MAGIC) {
    for (int i = 0; i < SENSOR_COUNT; i++) { sensorMin[i] = 0; sensorMax[i] = ADC_MAX; }
    return;
  }
  Kp = cfg.kp; Ki = cfg.ki; Kd = cfg.kd;
  BASE_SPEED = cfg.baseSpeed; MAX_SPEED = cfg.maxSpeed;
  for (int i = 0; i < SENSOR_COUNT; i++) { sensorMin[i] = cfg.sMin[i]; sensorMax[i] = cfg.sMax[i]; }
}

void handleCommand(String cmd) {
  cmd.trim();
  if (cmd.length() == 0) return;
  Serial.println("RX: " + cmd);
  String upper = cmd;
  upper.toUpperCase();

  if (upper == "START") {
    beginRun();
  } else if (upper == "STOP") {
    stopRun("STOP");
  } else if (upper == "PAUSE") {
    pauseRun();
  } else if (upper == "CAL:BEGIN") {
    beginCalibration();
  } else if (upper == "CAL:SAVE") {
    saveCalibration();
  } else if (upper == "STATS:RESET") {
    loopCount = 0; txCount = 0; rxCount = 0;
    bleSend("ACK:STATS:RESET");
  } else if (upper.startsWith("PID:")) {
    // PID:kp,ki,kd
    String payload = cmd.substring(4);
    float vals[3] = {Kp, Ki, Kd};
    int idx = 0; int start = 0;
    for (int i = 0; i <= payload.length() && idx < 3; i++) {
      if (i == payload.length() || payload[i] == ',') {
        vals[idx++] = payload.substring(start, i).toFloat();
        start = i + 1;
      }
    }
    Kp = vals[0]; Ki = vals[1]; Kd = vals[2];
    sendPid();
  } else if (upper.startsWith("SPEED:")) {
    String payload = cmd.substring(6);
    int vals[2] = {BASE_SPEED, MAX_SPEED};
    int idx = 0; int start = 0;
    for (int i = 0; i <= payload.length() && idx < 2; i++) {
      if (i == payload.length() || payload[i] == ',') {
        vals[idx++] = payload.substring(start, i).toInt();
        start = i + 1;
      }
    }
    BASE_SPEED = constrain(vals[0], 0, 255);
    MAX_SPEED  = constrain(vals[1], 0, 255);
    if (BASE_SPEED > MAX_SPEED) BASE_SPEED = MAX_SPEED;
    sendSpeed();
  } else {
    bleSend("ACK:UNKNOWN");
  }
}

// ===================== BLE CALLBACKS =====================
class ServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer* pServer) override {
    bleConnected = true;
    Serial.println("BLE connected");
  }
  void onDisconnect(BLEServer* pServer) override {
    bleConnected = false;
    Serial.println("BLE disconnected");
    BLEDevice::startAdvertising();
  }
};

class RxCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* characteristic) override {
    // Arduino-ESP32 core v2 returns Arduino String; v3 may return std::string.
    // This line compiles on the common Arduino ESP32 core.
    String value = characteristic->getValue();
    if (value.length() == 0) return;
    rxCount++;
    for (size_t i = 0; i < value.length(); i++) {
      char c = value[i];
      if (c == '\n' || c == '\r') {
        if (rxBuffer.length() > 0) {
          String cmd = rxBuffer;
          rxBuffer = "";
          handleCommand(cmd);
        }
      } else {
        rxBuffer += c;
        if (rxBuffer.length() > 128) rxBuffer = ""; // guard
      }
    }
  }
};

void setupBle() {
  BLEDevice::init(DEVICE_NAME);
  BLEServer* server = BLEDevice::createServer();
  server->setCallbacks(new ServerCallbacks());

  BLEService* service = server->createService(SERVICE_UUID);

  txChar = service->createCharacteristic(TX_UUID, BLECharacteristic::PROPERTY_NOTIFY);
  txChar->addDescriptor(new BLE2902());

  BLECharacteristic* rxChar = service->createCharacteristic(
    RX_UUID,
    BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR
  );
  rxChar->setCallbacks(new RxCallbacks());

  service->start();
  BLEAdvertising* advertising = BLEDevice::getAdvertising();
  advertising->addServiceUUID(SERVICE_UUID);
  advertising->setScanResponse(true);
  BLEDevice::startAdvertising();
  Serial.println("BLE advertising as 'Tangent'");
}

// ===================== SETUP / LOOP =====================
void setup() {
  Serial.begin(115200);
  delay(200);

  // Pins
  pinMode(SENSOR_S0, OUTPUT);
  pinMode(SENSOR_S1, OUTPUT);
  pinMode(SENSOR_S2, OUTPUT);
  pinMode(SENSOR_S3, OUTPUT);
  pinMode(SENSOR_EN, OUTPUT);
  digitalWrite(SENSOR_EN, SENSOR_EN_ACTIVE ? HIGH : LOW);

  pinMode(AIN1, OUTPUT); pinMode(AIN2, OUTPUT);
  pinMode(BIN1, OUTPUT); pinMode(BIN2, OUTPUT);
  pinMode(STBY, OUTPUT);
  setStandby(true);
  stopMotors();

  // PWM (Arduino-ESP32 API; if using core v3, switch to ledcAttach(pin,freq,res))
  ledcSetup(CH_A, PWM_FREQ, PWM_RES);
  ledcSetup(CH_B, PWM_FREQ, PWM_RES);
  ledcAttachPin(PWMA, CH_A);
  ledcAttachPin(PWMB, CH_B);

  // EEPROM
  EEPROM.begin(sizeof(PersistedConfig));
  loadCalibration();

  setupBle();

  lastPidMs = millis();
  lastLoopRateMs = millis();
  Serial.println("Tangent ready.");
}

void loop() {
  uint32_t now = millis();
  loopCount++;

  // Loop rate measurement
  if (now - lastLoopRateMs >= 1000) {
    loopHz = (float)loopCount * 1000.0f / (float)(now - lastLoopRateMs);
    loopCount = 0;
    lastLoopRateMs = now;
  }

  // Read sensors at fixed rate
  if (now - lastSensorMs >= SENSOR_PERIOD_MS) {
    lastSensorMs = now;
    readSensors();
    updateCalibration();
    updateSensorMaskAndPosition();
  }

  // Run control
  if (runState == RUNNING) {
    elapsedMs = now - runStartMs;
    if (elapsedMs >= MAX_RUN_MS) {
      stopRun("STOP"); // 3-minute limit
    } else {
      applyPid();
    }
  }

  // Throttled BLE telemetry (compact, no 16 raw analogs)
  if (now - lastSensTxMs >= BLE_SENS_PERIOD_MS) {
    lastSensTxMs = now;
    sendSensorMask();
  }
  if (now - lastStatTxMs >= BLE_STAT_PERIOD_MS) {
    lastStatTxMs = now;
    sendStat();
  }

  // Small yield to let BLE stack breathe
  delay(1);
}
