#include "phonelink.h"

#if XMAS_PHONE_LINK

#include <Arduino.h>
#include <NimBLEDevice.h>
#include <string.h>

namespace phonelink {
namespace {

const char* SERVICE_UUID = "7e1a0001-5a17-4c3b-9d2e-58ad1c0ffee0";
const char* CMD_UUID     = "7e1a0002-5a17-4c3b-9d2e-58ad1c0ffee0";
const char* EVT_UUID     = "7e1a0003-5a17-4c3b-9d2e-58ad1c0ffee0";

NimBLECharacteristic* g_evt       = nullptr;
QueueHandle_t         g_queue     = nullptr;
volatile bool         g_connected = false;

uint32_t rd32(const uint8_t* p) { return p[0] | (p[1] << 8) | (p[2] << 16) | ((uint32_t)p[3] << 24); }
int16_t  rd16(const uint8_t* p) { return (int16_t)(p[0] | (p[1] << 8)); }
void     wr32(uint8_t* p, uint32_t v) {
  p[0] = v;
  p[1] = v >> 8;
  p[2] = v >> 16;
  p[3] = v >> 24;
}

void notify(const uint8_t* data, size_t len) {
  if (!g_connected || !g_evt) return;
  g_evt->setValue(data, len);
  g_evt->notify();
}

class ServerCallbacks : public NimBLEServerCallbacks {
  void onConnect(NimBLEServer* server, ble_gap_conn_desc* desc) override {
    g_connected = true;
    // できるだけ短い接続間隔 (7.5〜15ms) をお願いする。iOS は 15ms 程度になる
    server->updateConnParams(desc->conn_handle, 6, 12, 0, 200);
  }
  void onDisconnect(NimBLEServer*) override {
    g_connected = false;
    NimBLEDevice::startAdvertising();
  }
};

class CmdCallbacks : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* c) override {
    const uint32_t now = micros();
    NimBLEAttValue v   = c->getValue();
    const uint8_t* d   = v.data();
    const size_t   n   = v.length();
    if (n < 1) return;

    if (d[0] == CMD_PING && n >= 5) {
      // 時計合わせは待たせると誤差になるので、ここですぐ返す
      sendPong(rd32(d + 1), now);
      return;
    }
    Command cmd{};
    cmd.type       = d[0];
    cmd.receivedUs = now;
    if (cmd.type == CMD_START && n >= 8) {
      cmd.songZeroUs    = rd32(d + 1);
      cmd.inputOffsetMs = rd16(d + 5);
      cmd.flags         = d[7];
    } else if (cmd.type == CMD_VOLUME && n >= 2) {
      cmd.flags = d[1];
    } else if (cmd.type != CMD_STOP) {
      return;
    }
    if (g_queue) xQueueSend(g_queue, &cmd, 0);
  }
};

}  // namespace

void begin(const char* name) {
  g_queue = xQueueCreate(8, sizeof(Command));
  NimBLEDevice::init(name);
  NimBLEDevice::setPower(ESP_PWR_LVL_P6);
  NimBLEServer* server = NimBLEDevice::createServer();
  server->setCallbacks(new ServerCallbacks());
  NimBLEService* svc = server->createService(SERVICE_UUID);
  NimBLECharacteristic* cmd =
      svc->createCharacteristic(CMD_UUID, NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_NR);
  cmd->setCallbacks(new CmdCallbacks());
  g_evt = svc->createCharacteristic(EVT_UUID, NIMBLE_PROPERTY::NOTIFY);
  svc->start();
  NimBLEAdvertising* adv = NimBLEDevice::getAdvertising();
  adv->addServiceUUID(SERVICE_UUID);
  adv->setScanResponse(true);
  adv->start();
}

bool connected() { return g_connected; }

bool poll(Command& out) { return g_queue && xQueueReceive(g_queue, &out, 0) == pdTRUE; }

void sendPong(uint32_t seq, uint32_t stickUs) {
  uint8_t b[9];
  b[0] = EVT_PONG;
  wr32(b + 1, seq);
  wr32(b + 5, stickUs);
  notify(b, sizeof(b));
}

void sendShake(uint32_t onsetUs, float peakG, bool strong) {
  uint8_t  b[8];
  uint32_t peak = (uint32_t)(peakG * 100.0f);
  if (peak > 65535) peak = 65535;
  b[0] = EVT_SHAKE;
  wr32(b + 1, onsetUs);
  b[5] = peak & 0xFF;
  b[6] = peak >> 8;
  b[7] = strong ? 1 : 0;
  notify(b, sizeof(b));
}

void sendOnset(uint32_t onsetUs) {
  uint8_t b[5];
  b[0] = EVT_ONSET;
  wr32(b + 1, onsetUs);
  notify(b, sizeof(b));
}

void sendVolume(uint8_t level, uint8_t levels) {
  uint8_t b[3] = {EVT_VOLUME, level, levels};
  notify(b, sizeof(b));
}

}  // namespace phonelink

#endif  // XMAS_PHONE_LINK
