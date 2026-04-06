#include <ESP8266WiFi.h>
#include <LittleFS.h>
#include <WebSocketsServer.h>
#include <WiFiUdp.h>
#include <Adafruit_NeoPixel.h>
extern "C" {
#include <user_interface.h>
}

const char *AP_SSID = "MC-Box-Setup";
const char *AP_PASSWORD = "12345678";
const char *WIFI_STORE_FILE = "/wifi_store.txt";
const char *DEVICE_NAME = "MC Box";

const uint8_t MAX_SAVED_NETWORKS = 15;
const uint16_t WEBSOCKET_PORT = 81;
const uint16_t DISCOVERY_PORT = 4210;
const char *DISCOVERY_PROTOCOL = "mc_box_v1";
const unsigned long CONNECT_TIMEOUT_MS = 15000;
const unsigned long RECONNECT_INTERVAL_MS = 30000;
const unsigned long AP_FALLBACK_AFTER_DISCONNECT_MS = 120000;
const uint8_t AP_CHANNEL = 1;
const IPAddress AP_IP(192, 168, 4, 1);
const IPAddress AP_SUBNET(255, 255, 255, 0);

#ifndef D5
#define D5 14
#endif

const uint8_t LED_STRIP_PIN = D5;
const uint16_t LED_STRIP_COUNT = 16;

struct WifiCredential {
    String ssid;
    String password;
};

WifiCredential savedNetworks[MAX_SAVED_NETWORKS];
size_t savedCount = 0;
unsigned long lastReconnectAttemptMs = 0;
unsigned long disconnectedSinceMs = 0;
bool setupApOnlyMode = false;

WebSocketsServer webSocket(WEBSOCKET_PORT);
WiFiUDP discoveryUdp;
WiFiEventHandler onStaDisconnectedHandler;
WiFiEventHandler onStaGotIpHandler;
Adafruit_NeoPixel ledStrip(LED_STRIP_COUNT, LED_STRIP_PIN, NEO_GRB + NEO_KHZ800);
uint8_t activeLedR = 0;
uint8_t activeLedG = 0;
uint8_t activeLedB = 0;

// РџСЂРѕРІРµСЂСЏРµС‚, СЏРІР»СЏРµС‚СЃСЏ Р»Рё СЃРёРјРІРѕР» РїСЂРѕР±РµР»СЊРЅС‹Рј.
bool isWhitespaceChar(char c) {
    return c == ' ' || c == '\t' || c == '\r' || c == '\n';
}

// Р­РєСЂР°РЅРёСЂСѓРµС‚ СЃС‚СЂРѕРєСѓ РїРµСЂРµРґ СЃРѕС…СЂР°РЅРµРЅРёРµРј РІ С„Р°Р№Р» РЅР°СЃС‚СЂРѕРµРє.
String escapeStorage(const String &input) {
    String out;
    out.reserve(input.length() + 8);

    for (size_t i = 0; i < input.length(); i++) {
        const char c = input[i];
        if (c == '\\') {
            out += "\\\\";
        } else if (c == '\n') {
            out += "\\n";
        } else if (c == '\r') {
            out += "\\r";
        } else if (c == '\t') {
            out += "\\t";
        } else {
            out += c;
        }
    }

    return out;
}

// Р’РѕСЃСЃС‚Р°РЅР°РІР»РёРІР°РµС‚ РёСЃС…РѕРґРЅСѓСЋ СЃС‚СЂРѕРєСѓ РёР· СЌРєСЂР°РЅРёСЂРѕРІР°РЅРЅРѕРіРѕ С„РѕСЂРјР°С‚Р° С…СЂР°РЅРµРЅРёСЏ.
String unescapeStorage(const String &input) {
    String out;
    out.reserve(input.length());

    bool escaped = false;
    for (size_t i = 0; i < input.length(); i++) {
        const char c = input[i];
        if (!escaped) {
            if (c == '\\') {
                escaped = true;
            } else {
                out += c;
            }
            continue;
        }

        if (c == 'n') {
            out += '\n';
        } else if (c == 'r') {
            out += '\r';
        } else if (c == 't') {
            out += '\t';
        } else {
            out += c;
        }
        escaped = false;
    }

    return out;
}

// Р­РєСЂР°РЅРёСЂСѓРµС‚ СЃС‚СЂРѕРєСѓ РґР»СЏ Р±РµР·РѕРїР°СЃРЅРѕР№ РІСЃС‚Р°РІРєРё РІ JSON.
String jsonEscape(const String &input) {
    String out;
    out.reserve(input.length() + 8);

    for (size_t i = 0; i < input.length(); i++) {
        const char c = input[i];
        if (c == '\\') {
            out += "\\\\";
        } else if (c == '"') {
            out += "\\\"";
        } else if (c == '\n') {
            out += "\\n";
        } else if (c == '\r') {
            out += "\\r";
        } else if (c == '\t') {
            out += "\\t";
        } else {
            out += c;
        }
    }

    return out;
}

// РР·РІР»РµРєР°РµС‚ СЃС‚СЂРѕРєРѕРІРѕРµ Р·РЅР°С‡РµРЅРёРµ РїРѕ РєР»СЋС‡Сѓ РёР· JSON-СЃРѕРѕР±С‰РµРЅРёСЏ.
bool extractJsonString(const String &json, const char *key, String &value) {
    const String needle = "\"" + String(key) + "\"";
    const int keyPos = json.indexOf(needle);
    if (keyPos < 0) {
        return false;
    }

    const int colonPos = json.indexOf(':', keyPos + needle.length());
    if (colonPos < 0) {
        return false;
    }

    int valueStart = colonPos + 1;
    while (valueStart < static_cast<int>(json.length()) && isWhitespaceChar(json[valueStart])) {
        valueStart++;
    }

    if (valueStart >= static_cast<int>(json.length()) || json[valueStart] != '"') {
        return false;
    }
    valueStart++;

    value = "";
    bool escaped = false;
    for (int i = valueStart; i < static_cast<int>(json.length()); i++) {
        const char c = json[i];

        if (escaped) {
            if (c == 'n') {
                value += '\n';
            } else if (c == 'r') {
                value += '\r';
            } else if (c == 't') {
                value += '\t';
            } else {
                value += c;
            }
            escaped = false;
            continue;
        }

        if (c == '\\') {
            escaped = true;
            continue;
        }

        if (c == '"') {
            return true;
        }

        value += c;
    }

    return false;
}

// Р’РѕР·РІСЂР°С‰Р°РµС‚ РёРЅРґРµРєСЃ СЃРѕС…СЂР°РЅРµРЅРЅРѕР№ СЃРµС‚Рё РїРѕ SSID, Р»РёР±Рѕ -1 РµСЃР»Рё СЃРµС‚СЊ РЅРµ РЅР°Р№РґРµРЅР°.
// Извлекает целочисленное значение по ключу из JSON-сообщения.
bool extractJsonInt(const String &json, const char *key, int &value) {
    const String needle = "\"" + String(key) + "\"";
    const int keyPos = json.indexOf(needle);
    if (keyPos < 0) {
        return false;
    }

    const int colonPos = json.indexOf(':', keyPos + needle.length());
    if (colonPos < 0) {
        return false;
    }

    int valueStart = colonPos + 1;
    while (valueStart < static_cast<int>(json.length()) && isWhitespaceChar(json[valueStart])) {
        valueStart++;
    }

    if (valueStart >= static_cast<int>(json.length())) {
        return false;
    }

    bool quoted = false;
    if (json[valueStart] == '"') {
        quoted = true;
        valueStart++;
    }

    int valueEnd = valueStart;
    if (valueEnd < static_cast<int>(json.length()) && (json[valueEnd] == '-' || json[valueEnd] == '+')) {
        valueEnd++;
    }

    const int digitsStart = valueEnd;
    while (valueEnd < static_cast<int>(json.length()) && json[valueEnd] >= '0' && json[valueEnd] <= '9') {
        valueEnd++;
    }

    if (valueEnd == digitsStart) {
        return false;
    }

    if (quoted) {
        if (valueEnd >= static_cast<int>(json.length()) || json[valueEnd] != '"') {
            return false;
        }
    }

    value = json.substring(valueStart, valueEnd).toInt();
    return true;
}

int findSavedNetworkIndex(const String &ssid) {
    for (size_t i = 0; i < savedCount; i++) {
        if (savedNetworks[i].ssid == ssid) {
            return static_cast<int>(i);
        }
    }
    return -1;
}

// РЎРѕС…СЂР°РЅСЏРµС‚ С‚РµРєСѓС‰РёР№ СЃРїРёСЃРѕРє Wi-Fi СЃРµС‚РµР№ РІ LittleFS.
bool persistSavedNetworks() {
    File file = LittleFS.open(WIFI_STORE_FILE, "w");
    if (!file) {
        return false;
    }

    for (size_t i = 0; i < savedCount; i++) {
        file.print(escapeStorage(savedNetworks[i].ssid));
        file.print('\t');
        file.println(escapeStorage(savedNetworks[i].password));
    }

    file.close();
    return true;
}

// Р—Р°РіСЂСѓР¶Р°РµС‚ СЃРїРёСЃРѕРє СЃРѕС…СЂР°РЅРµРЅРЅС‹С… Wi-Fi СЃРµС‚РµР№ РёР· LittleFS.
void loadSavedNetworks() {
    savedCount = 0;

    if (!LittleFS.exists(WIFI_STORE_FILE)) {
        return;
    }

    File file = LittleFS.open(WIFI_STORE_FILE, "r");
    if (!file) {
        return;
    }

    while (file.available() && savedCount < MAX_SAVED_NETWORKS) {
        String line = file.readStringUntil('\n');
        line.trim();
        if (line.length() == 0) {
            continue;
        }

        const int separator = line.indexOf('\t');
        if (separator < 0) {
            continue;
        }

        String ssid = unescapeStorage(line.substring(0, separator));
        String password = unescapeStorage(line.substring(separator + 1));
        if (ssid.length() == 0) {
            continue;
        }

        savedNetworks[savedCount].ssid = ssid;
        savedNetworks[savedCount].password = password;
        savedCount++;
    }

    file.close();
}

// Р”РѕР±Р°РІР»СЏРµС‚ РЅРѕРІСѓСЋ СЃРµС‚СЊ РёР»Рё РѕР±РЅРѕРІР»СЏРµС‚ РїР°СЂРѕР»СЊ СЃСѓС‰РµСЃС‚РІСѓСЋС‰РµР№ СЃРµС‚Рё.
bool saveOrUpdateNetwork(const String &ssid, const String &password, String &errorText) {
    if (ssid.length() == 0) {
        errorText = "SSID is empty";
        return false;
    }

    const int index = findSavedNetworkIndex(ssid);
    if (index >= 0) {
        savedNetworks[index].password = password;
    } else {
        if (savedCount >= MAX_SAVED_NETWORKS) {
            errorText = "Storage is full";
            return false;
        }

        savedNetworks[savedCount].ssid = ssid;
        savedNetworks[savedCount].password = password;
        savedCount++;
    }

    if (!persistSavedNetworks()) {
        errorText = "Failed to write filesystem";
        return false;
    }

    return true;
}

// РЈРґР°Р»СЏРµС‚ СЃРµС‚СЊ РёР· СЃРїРёСЃРєР° Рё СЃРѕС…СЂР°РЅСЏРµС‚ РѕР±РЅРѕРІР»РµРЅРЅС‹Рµ РЅР°СЃС‚СЂРѕР№РєРё РІ С„Р°Р№Р».
bool deleteNetwork(const String &ssid, String &errorText) {
    const int index = findSavedNetworkIndex(ssid);
    if (index < 0) {
        errorText = "SSID not found";
        return false;
    }

    for (size_t i = index; i + 1 < savedCount; i++) {
        savedNetworks[i] = savedNetworks[i + 1];
    }

    if (savedCount > 0) {
        savedCount--;
    }

    if (!persistSavedNetworks()) {
        errorText = "Failed to write filesystem";
        return false;
    }

    return true;
}

// РџС‹С‚Р°РµС‚СЃСЏ РїРѕРґРєР»СЋС‡РёС‚СЊСЃСЏ Рє РѕРґРЅРѕР№ Wi-Fi СЃРµС‚Рё СЃ РѕРіСЂР°РЅРёС‡РµРЅРёРµРј РїРѕ РІСЂРµРјРµРЅРё.
bool connectToNetwork(const String &ssid, const String &password) {
    WiFi.mode(WIFI_STA);

    Serial.printf("Connecting to SSID: %s\n", ssid.c_str());
    if (password.length() == 0) {
        WiFi.begin(ssid.c_str());
    } else {
        WiFi.begin(ssid.c_str(), password.c_str());
    }

    const unsigned long startMs = millis();
    while (WiFi.status() != WL_CONNECTED && (millis() - startMs) < CONNECT_TIMEOUT_MS) {
        delay(250);
        yield();
    }

    return WiFi.status() == WL_CONNECTED;
}

// РќР°С…РѕРґРёС‚ РІ СЌС„РёСЂРµ Рё РїРѕРґРєР»СЋС‡Р°РµС‚СЃСЏ Рє РїРµСЂРІРѕР№ РґРѕСЃС‚СѓРїРЅРѕР№ СЃРµС‚Рё РёР· СЃРѕС…СЂР°РЅРµРЅРЅРѕРіРѕ СЃРїРёСЃРєР°.
bool connectToFirstAvailableSavedNetwork() {
    if (savedCount == 0) {
        return false;
    }

    WiFi.mode(WIFI_STA);

    const int foundNetworks = WiFi.scanNetworks();
    if (foundNetworks <= 0) {
        WiFi.scanDelete();
        return false;
    }

    for (size_t i = 0; i < savedCount; i++) {
        bool visible = false;

        for (int j = 0; j < foundNetworks; j++) {
            if (WiFi.SSID(j) == savedNetworks[i].ssid) {
                visible = true;
                break;
            }
        }

        if (!visible) {
            continue;
        }

        if (connectToNetwork(savedNetworks[i].ssid, savedNetworks[i].password)) {
            WiFi.scanDelete();
            setupApOnlyMode = false;
            disconnectedSinceMs = 0;
            Serial.printf("Connected to %s, IP: %s\n", WiFi.SSID().c_str(), WiFi.localIP().toString().c_str());
            return true;
        }
    }

    WiFi.scanDelete();
    return false;
}

// Р—Р°РїСѓСЃРєР°РµС‚ С‚РѕС‡РєСѓ РґРѕСЃС‚СѓРїР° РґР»СЏ РїРµСЂРІРёС‡РЅРѕР№ РЅР°СЃС‚СЂРѕР№РєРё СѓСЃС‚СЂРѕР№СЃС‚РІР°.
void startAccessPointMode() {
    setupApOnlyMode = true;
    WiFi.mode(WIFI_AP);
    WiFi.softAPConfig(AP_IP, AP_IP, AP_SUBNET);
    const bool started = WiFi.softAP(AP_SSID, AP_PASSWORD, AP_CHANNEL, false, 4);
    Serial.printf("AP %s, SSID: %s, IP: %s\n",
                  started ? "started" : "failed to start",
                  AP_SSID,
                  WiFi.softAPIP().toString().c_str());
}

// Выводит в Serial причину отключения от Wi-Fi сети в режиме STA.
void onStationDisconnected(const WiFiEventStationModeDisconnected &event) {
    Serial.printf("STA disconnected from %s, reason=%d\n", event.ssid.c_str(), event.reason);
}

// Выводит в Serial информацию о получении IP в режиме STA.
void onStationGotIp(const WiFiEventStationModeGotIP &event) {
    Serial.printf("STA got IP: %s\n", event.ip.toString().c_str());
}

// Регистрирует обработчики событий Wi-Fi для диагностики обрывов.
void setupWifiEventLogging() {
    onStaDisconnectedHandler = WiFi.onStationModeDisconnected(onStationDisconnected);
    onStaGotIpHandler = WiFi.onStationModeGotIP(onStationGotIp);
}

// Возвращает количество клиентов, подключенных к AP устройства.
uint8_t getAccessPointClientCount() {
    return wifi_softap_get_station_num();
}

// Р¤РѕСЂРјРёСЂСѓРµС‚ JSON СЃРѕ СЃС‚Р°С‚СѓСЃРѕРј Wi-Fi РїРѕРґРєР»СЋС‡РµРЅРёСЏ Рё С‚РѕС‡РєРё РґРѕСЃС‚СѓРїР°.
String buildWifiStatusJson() {
    const bool staConnected = WiFi.status() == WL_CONNECTED;
    const bool apEnabled = (WiFi.getMode() & WIFI_AP) != 0;

    String payload = "{\"type\":\"wifi_status\",\"sta_connected\":";
    payload += staConnected ? "true" : "false";
    payload += ",\"sta_ssid\":\"";
    payload += staConnected ? jsonEscape(WiFi.SSID()) : "";
    payload += "\",\"sta_ip\":\"";
    payload += staConnected ? WiFi.localIP().toString() : "";
    payload += "\",\"ap_enabled\":";
    payload += apEnabled ? "true" : "false";
    payload += ",\"ap_ssid\":\"";
    payload += apEnabled ? jsonEscape(String(AP_SSID)) : "";
    payload += "\",\"ap_ip\":\"";
    payload += apEnabled ? WiFi.softAPIP().toString() : "";
    payload += "\",\"ap_clients\":";
    payload += String(apEnabled ? getAccessPointClientCount() : 0);
    payload += ",\"setup_ap_only\":";
    payload += setupApOnlyMode ? "true" : "false";
    payload += "}";
    return payload;
}

// РћС‚РїСЂР°РІР»СЏРµС‚ РєР»РёРµРЅС‚Сѓ WebSocket С‚РµРєСѓС‰РёР№ СЃС‚Р°С‚СѓСЃ Wi-Fi.
// Формирует JSON-ответ для обнаружения устройства в локальной сети.
String buildDiscoveryResponseJson() {
    const bool staConnected = WiFi.status() == WL_CONNECTED;
    const bool apEnabled = (WiFi.getMode() & WIFI_AP) != 0;

    String chipId = String(ESP.getChipId(), HEX);
    chipId.toUpperCase();

    String payload = "{\"type\":\"discover_response\",\"protocol\":\"";
    payload += DISCOVERY_PROTOCOL;
    payload += "\",\"device\":\"";
    payload += DEVICE_NAME;
    payload += "\",\"chip_id\":\"";
    payload += chipId;
    payload += "\",\"ws_port\":";
    payload += String(WEBSOCKET_PORT);
    payload += ",\"sta_connected\":";
    payload += staConnected ? "true" : "false";
    payload += ",\"sta_ip\":\"";
    payload += staConnected ? WiFi.localIP().toString() : "";
    payload += "\",\"ap_enabled\":";
    payload += apEnabled ? "true" : "false";
    payload += ",\"ap_ip\":\"";
    payload += apEnabled ? WiFi.softAPIP().toString() : "";
    payload += "\",\"setup_ap_only\":";
    payload += setupApOnlyMode ? "true" : "false";
    payload += ",\"name\":\"";
    payload += jsonEscape(String(DEVICE_NAME));
    payload += "\"}";
    return payload;
}

// Проверяет, является ли входящее UDP-сообщение запросом поиска устройства.
bool isDiscoveryRequest(const String &message) {
    if (message == "MC_BOX_DISCOVER") {
        return true;
    }

    if (message.indexOf("discover_request") >= 0) {
        return true;
    }

    return false;
}

// Отправляет UDP-ответ с информацией об устройстве.
void sendDiscoveryResponse(const IPAddress &remoteIp, uint16_t remotePort) {
    String payload = buildDiscoveryResponseJson();

    discoveryUdp.beginPacket(remoteIp, remotePort);
    discoveryUdp.write(reinterpret_cast<const uint8_t *>(payload.c_str()), payload.length());
    discoveryUdp.endPacket();
}

// Обрабатывает входящие UDP-пакеты discovery и отвечает на них.
void handleDiscoveryRequests() {
    int packetSize = discoveryUdp.parsePacket();
    while (packetSize > 0) {
        String message;
        message.reserve(packetSize + 1);

        while (discoveryUdp.available()) {
            message += static_cast<char>(discoveryUdp.read());
        }

        message.trim();
        if (isDiscoveryRequest(message)) {
            sendDiscoveryResponse(discoveryUdp.remoteIP(), discoveryUdp.remotePort());
        }

        packetSize = discoveryUdp.parsePacket();
    }
}

// Запускает UDP-сервис для обнаружения ESP в локальной сети.
void startDiscoveryService() {
    bool started = discoveryUdp.begin(DISCOVERY_PORT);
    Serial.printf("UDP discovery %s on port %u\n", started ? "started" : "failed", DISCOVERY_PORT);
}

void applyLedColor(uint8_t r, uint8_t g, uint8_t b) {
    const uint32_t packed = ledStrip.Color(r, g, b);
    for (uint16_t i = 0; i < LED_STRIP_COUNT; i++) {
        ledStrip.setPixelColor(i, packed);
    }
    ledStrip.show();

    activeLedR = r;
    activeLedG = g;
    activeLedB = b;
}

void initializeLedStrip() {
    ledStrip.begin();
    ledStrip.show();
    applyLedColor(0, 0, 0);
}

bool setLedColorRgb(int red, int green, int blue, String &errorText) {
    if (red < 0 || red > 255) {
        errorText = "Field 'r' must be in range 0..255";
        return false;
    }

    if (green < 0 || green > 255) {
        errorText = "Field 'g' must be in range 0..255";
        return false;
    }

    if (blue < 0 || blue > 255) {
        errorText = "Field 'b' must be in range 0..255";
        return false;
    }

    applyLedColor(static_cast<uint8_t>(red), static_cast<uint8_t>(green), static_cast<uint8_t>(blue));
    Serial.printf(
        "LED strip updated: rgb=(%u,%u,%u) leds=%u pin=%u\n",
        activeLedR,
        activeLedG,
        activeLedB,
        LED_STRIP_COUNT,
        LED_STRIP_PIN
    );
    return true;
}

String buildLedStateJson() {
    String payload = "{\"type\":\"led_state\",\"r\":";
    payload += String(activeLedR);
    payload += ",\"g\":";
    payload += String(activeLedG);
    payload += ",\"b\":";
    payload += String(activeLedB);
    payload += "}";
    return payload;
}

void sendLedState(uint8_t clientNum) {
    String payload = buildLedStateJson();
    Serial.printf("Send led_state to client %u: %s\n", clientNum, payload.c_str());
    webSocket.sendTXT(clientNum, payload);
}

void broadcastLedState() {
    String payload = buildLedStateJson();
    Serial.printf("Broadcast led_state: %s\n", payload.c_str());
    webSocket.broadcastTXT(payload);
}

void sendWifiStatus(uint8_t clientNum) {
    String status = buildWifiStatusJson();
    webSocket.sendTXT(clientNum, status);
}

// РћС‚РїСЂР°РІР»СЏРµС‚ РѕС‚РІРµС‚ pong РґР»СЏ РїСЂРѕРІРµСЂРєРё, С‡С‚Рѕ СѓСЃС‚СЂРѕР№СЃС‚РІРѕ РѕРЅР»Р°Р№РЅ Рё РѕС‚РІРµС‡Р°РµС‚.
void sendPong(uint8_t clientNum, const String &requestId) {
    String payload = "{\"type\":\"pong\",\"uptime_ms\":";
    payload += String(millis());

    if (requestId.length() > 0) {
        payload += ",\"id\":\"";
        payload += jsonEscape(requestId);
        payload += "\"";
    }

    payload += "}";
    webSocket.sendTXT(clientNum, payload);
}

// РћС‚РїСЂР°РІР»СЏРµС‚ РєР»РёРµРЅС‚Сѓ СЃРѕРѕР±С‰РµРЅРёРµ РѕР± РѕС€РёР±РєРµ РґР»СЏ СѓРєР°Р·Р°РЅРЅРѕРіРѕ РґРµР№СЃС‚РІРёСЏ.
void sendError(uint8_t clientNum, const String &action, const String &message) {
    String payload = "{\"type\":\"error\",\"action\":\"";
    payload += jsonEscape(action);
    payload += "\",\"message\":\"";
    payload += jsonEscape(message);
    payload += "\"}";
    webSocket.sendTXT(clientNum, payload);
}

// РћС‚РїСЂР°РІР»СЏРµС‚ РєР»РёРµРЅС‚Сѓ РїРѕРґС‚РІРµСЂР¶РґРµРЅРёРµ СѓСЃРїРµС€РЅРѕРіРѕ РІС‹РїРѕР»РЅРµРЅРёСЏ РґРµР№СЃС‚РІРёСЏ.
void sendOk(uint8_t clientNum, const String &action, const String &message) {
    String payload = "{\"type\":\"ok\",\"action\":\"";
    payload += jsonEscape(action);
    payload += "\",\"message\":\"";
    payload += jsonEscape(message);
    payload += "\"}";
    webSocket.sendTXT(clientNum, payload);
}

// РћС‚РїСЂР°РІР»СЏРµС‚ СЃРїРёСЃРѕРє SSID, СЃРѕС…СЂР°РЅРµРЅРЅС‹С… РІ РїР°РјСЏС‚Рё СѓСЃС‚СЂРѕР№СЃС‚РІР°.
void sendSavedNetworkList(uint8_t clientNum) {
    String payload = "{\"type\":\"saved_wifi_list\",\"items\":[";
    for (size_t i = 0; i < savedCount; i++) {
        if (i > 0) {
            payload += ",";
        }
        payload += "\"";
        payload += jsonEscape(savedNetworks[i].ssid);
        payload += "\"";
    }
    payload += "]}";

    webSocket.sendTXT(clientNum, payload);
}

// РЎРєР°РЅРёСЂСѓРµС‚ СЌС„РёСЂ Рё РѕС‚РїСЂР°РІР»СЏРµС‚ СЃРїРёСЃРѕРє РґРѕСЃС‚СѓРїРЅС‹С… Wi-Fi СЃРµС‚РµР№.
void sendVisibleNetworkList(uint8_t clientNum) {
    const int foundNetworks = WiFi.scanNetworks();

    String payload = "{\"type\":\"visible_wifi_list\",\"items\":[";
    if (foundNetworks > 0) {
        for (int i = 0; i < foundNetworks; i++) {
            if (i > 0) {
                payload += ",";
            }
            payload += "{\"ssid\":\"";
            payload += jsonEscape(WiFi.SSID(i));
            payload += "\",\"rssi\":";
            payload += String(WiFi.RSSI(i));
            payload += ",\"secure\":";
            payload += (WiFi.encryptionType(i) == ENC_TYPE_NONE) ? "false" : "true";
            payload += "}";
        }
    }
    payload += "]}";

    webSocket.sendTXT(clientNum, payload);
    WiFi.scanDelete();
}

// РћР±СЂР°Р±Р°С‚С‹РІР°РµС‚ РІС…РѕРґСЏС‰РёРµ JSON-РєРѕРјР°РЅРґС‹ WebSocket РѕС‚ РєР»РёРµРЅС‚Р°.
void handleWsCommand(uint8_t clientNum, const String &message) {
    String action;
    if (!extractJsonString(message, "action", action)) {
        sendError(clientNum, "unknown", "Field 'action' is required");
        return;
    }

    if (action == "ping") {
        String requestId;
        extractJsonString(message, "id", requestId);
        sendPong(clientNum, requestId);
        return;
    }

    if (action == "save_wifi" || action == "save_wifi_settings") {
        String ssid;
        String password;

        if (!extractJsonString(message, "ssid", ssid)) {
            sendError(clientNum, action, "Field 'ssid' is required");
            return;
        }
        extractJsonString(message, "password", password);

        String errorText;
        if (!saveOrUpdateNetwork(ssid, password, errorText)) {
            sendError(clientNum, action, errorText);
            return;
        }

        sendOk(clientNum, action, "WiFi saved");
        sendSavedNetworkList(clientNum);

        if (connectToFirstAvailableSavedNetwork()) {
            setupApOnlyMode = false;
            WiFi.mode(WIFI_STA);
        } else {
            startAccessPointMode();
        }

        sendWifiStatus(clientNum);
        return;
    }

    if (action == "delete_wifi" || action == "remove_wifi") {
        String ssid;
        if (!extractJsonString(message, "ssid", ssid)) {
            sendError(clientNum, action, "Field 'ssid' is required");
            return;
        }

        String errorText;
        if (!deleteNetwork(ssid, errorText)) {
            sendError(clientNum, action, errorText);
            return;
        }

        sendOk(clientNum, action, "WiFi deleted");
        sendSavedNetworkList(clientNum);

        if (savedCount == 0 && WiFi.status() != WL_CONNECTED) {
            startAccessPointMode();
        }

        sendWifiStatus(clientNum);
        return;
    }

    if (action == "get_saved_wifi" || action == "list_saved_wifi") {
        sendSavedNetworkList(clientNum);
        return;
    }

    if (action == "scan_wifi" || action == "get_visible_wifi") {
        sendVisibleNetworkList(clientNum);
        return;
    }

    if (action == "set_led_color" || action == "set_color") {
        int red = 0;
        int green = 0;
        int blue = 0;

        if (!extractJsonInt(message, "r", red)) {
            sendError(clientNum, action, "Field 'r' is required");
            return;
        }

        if (!extractJsonInt(message, "g", green)) {
            sendError(clientNum, action, "Field 'g' is required");
            return;
        }

        if (!extractJsonInt(message, "b", blue)) {
            sendError(clientNum, action, "Field 'b' is required");
            return;
        }

        Serial.printf("WS set_led_color request from client %u: rgb=(%d,%d,%d)\n", clientNum, red, green, blue);

        String errorText;
        if (!setLedColorRgb(red, green, blue, errorText)) {
            Serial.printf("WS set_led_color failed for client %u: %s\n", clientNum, errorText.c_str());
            sendError(clientNum, action, errorText);
            return;
        }

        Serial.printf(
            "WS set_led_color applied for client %u: rgb=(%u,%u,%u)\n",
            clientNum,
            activeLedR,
            activeLedG,
            activeLedB
        );

        sendOk(clientNum, action, "LED color applied");
        broadcastLedState();
        return;
    }

    if (action == "get_led_state") {
        sendLedState(clientNum);
        return;
    }

    if (action == "wifi_status") {
        sendWifiStatus(clientNum);
        return;
    }

    sendError(clientNum, action, "Unknown action");
}

// РћР±СЂР°Р±Р°С‚С‹РІР°РµС‚ СЃРѕР±С‹С‚РёСЏ WebSocket: РїРѕРґРєР»СЋС‡РµРЅРёРµ Рё С‚РµРєСЃС‚РѕРІС‹Рµ СЃРѕРѕР±С‰РµРЅРёСЏ.
void onWebSocketEvent(uint8_t clientNum, WStype_t type, uint8_t *payload, size_t length) {
    if (type == WStype_DISCONNECTED) {
        Serial.printf("WS client %u disconnected\n", clientNum);
        return;
    }

    if (type == WStype_CONNECTED) {
        Serial.printf("WS client %u connected\n", clientNum);
        webSocket.sendTXT(clientNum, "{\"type\":\"hello\",\"message\":\"MC Box websocket ready\"}");
        sendWifiStatus(clientNum);
        sendLedState(clientNum);
        return;
    }

    if (type == WStype_TEXT) {
        String message;
        message.reserve(length);
        for (size_t i = 0; i < length; i++) {
            message += static_cast<char>(payload[i]);
        }

        Serial.printf("WS text from client %u: %s\n", clientNum, message.c_str());

        if (message == "PING" || message == "ping") {
            String emptyId = "";
            sendPong(clientNum, emptyId);
            return;
        }

        handleWsCommand(clientNum, message);
        return;
    }
}

// РџРѕРґРґРµСЂР¶РёРІР°РµС‚ СЃРІСЏР·СЊ: РїСЂРё РїРѕС‚РµСЂРµ Wi-Fi РІРєР»СЋС‡Р°РµС‚ AP Рё РїРµСЂРёРѕРґРёС‡РµСЃРєРё РїРµСЂРµРїРѕРґРєР»СЋС‡Р°РµС‚СЃСЏ.
void maintainConnectivity() {
    if (WiFi.status() == WL_CONNECTED) {
        setupApOnlyMode = false;
        disconnectedSinceMs = 0;
        return;
    }

    if (setupApOnlyMode) {
        if ((WiFi.getMode() & WIFI_AP) == 0) {
            startAccessPointMode();
        }
        return;
    }

    if (savedCount == 0) {
        startAccessPointMode();
        return;
    }

    if (disconnectedSinceMs == 0) {
        disconnectedSinceMs = millis();
    }

    if ((WiFi.getMode() & WIFI_STA) == 0) {
        WiFi.mode(WIFI_STA);
    }

    const unsigned long now = millis();
    if ((now - lastReconnectAttemptMs) >= RECONNECT_INTERVAL_MS) {
        lastReconnectAttemptMs = now;
        if (connectToFirstAvailableSavedNetwork()) {
            setupApOnlyMode = false;
            disconnectedSinceMs = 0;
            WiFi.mode(WIFI_STA);
            return;
        }
    }

    if ((now - disconnectedSinceMs) >= AP_FALLBACK_AFTER_DISCONNECT_MS) {
        startAccessPointMode();
    }
}

// Р’С‹РїРѕР»РЅСЏРµС‚ РёРЅРёС†РёР°Р»РёР·Р°С†РёСЋ С„Р°Р№Р»РѕРІРѕР№ СЃРёСЃС‚РµРјС‹, Wi-Fi Рё WebSocket СЃРµСЂРІРµСЂР°.
void setup() {
    Serial.begin(115200);
    Serial.println();
    Serial.println("Booting...");

    WiFi.persistent(false);
    WiFi.setAutoConnect(true);
    WiFi.setAutoReconnect(true);
    WiFi.setSleepMode(WIFI_NONE_SLEEP);
    setupWifiEventLogging();
    initializeLedStrip();

    if (!LittleFS.begin()) {
        Serial.println("LittleFS mount failed");
    }

    loadSavedNetworks();

    bool connected = false;
    if (savedCount > 0) {
        connected = connectToFirstAvailableSavedNetwork();
    }

    if (!connected) {
        startAccessPointMode();
    } else {
        setupApOnlyMode = false;
        WiFi.mode(WIFI_STA);
    }

    webSocket.begin();
    webSocket.onEvent(onWebSocketEvent);
    startDiscoveryService();

    Serial.printf("WebSocket server started on port %u\n", WEBSOCKET_PORT);
    Serial.println(buildWifiStatusJson());
    Serial.println(buildLedStateJson());
}

// РћСЃРЅРѕРІРЅРѕР№ С†РёРєР» РѕР±СЂР°Р±РѕС‚РєРё WebSocket Рё РєРѕРЅС‚СЂРѕР»СЏ Wi-Fi РїРѕРґРєР»СЋС‡РµРЅРёСЏ.
void loop() {
    webSocket.loop();
    handleDiscoveryRequests();
    maintainConnectivity();
}
