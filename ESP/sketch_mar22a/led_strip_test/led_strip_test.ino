#include <Adafruit_NeoPixel.h>

// Standalone LED strip test firmware for ESP8266.
// Upload this sketch to verify power, data line, and LED order.

#ifndef D3
#define D3 0
#endif

#ifndef D5
#define D5 14
#endif

// Default test pin is D5 (GPIO14). D3 (GPIO0) is less reliable for data.
const uint8_t LED_PIN = D5;
const uint16_t LED_COUNT = 16;
const uint8_t LED_BRIGHTNESS = 96;

Adafruit_NeoPixel strip(LED_COUNT, LED_PIN, NEO_GRB + NEO_KHZ800);

String inputBuffer;

uint32_t wheel(uint8_t position);

void fillColor(uint8_t r, uint8_t g, uint8_t b) {
  uint32_t packed = strip.Color(r, g, b);
  for (uint16_t i = 0; i < LED_COUNT; i++) {
    strip.setPixelColor(i, packed);
  }
  strip.show();
  Serial.printf("Applied RGB=(%u,%u,%u)\n", r, g, b);
}

void chase(uint8_t r, uint8_t g, uint8_t b, uint16_t delayMs) {
  strip.clear();
  strip.show();

  for (uint16_t i = 0; i < LED_COUNT; i++) {
    strip.clear();
    strip.setPixelColor(i, strip.Color(r, g, b));
    strip.show();
    delay(delayMs);
    yield();
  }
}

void rainbow(uint8_t waitMs) {
  for (uint16_t j = 0; j < 256; j++) {
    for (uint16_t i = 0; i < LED_COUNT; i++) {
      strip.setPixelColor(i, wheel((i + j) & 255));
    }
    strip.show();
    delay(waitMs);
    yield();
  }
}

uint32_t wheel(uint8_t position) {
  position = 255 - position;
  if (position < 85) {
    return strip.Color(255 - position * 3, 0, position * 3);
  }
  if (position < 170) {
    position -= 85;
    return strip.Color(0, position * 3, 255 - position * 3);
  }
  position -= 170;
  return strip.Color(position * 3, 255 - position * 3, 0);
}

void printHelp() {
  Serial.println();
  Serial.println("Commands:");
  Serial.println("  help");
  Serial.println("  red | green | blue | white | off");
  Serial.println("  redstone | diamond | lapis | emerald");
  Serial.println("  rainbow");
  Serial.println("  chase");
  Serial.println("  set R G B   (example: set 255 120 0)");
  Serial.println("  boot        (run startup self-test again)");
  Serial.println();
}

void runBootSelfTest() {
  Serial.println("Self-test: RED");
  fillColor(255, 0, 0);
  delay(700);

  Serial.println("Self-test: GREEN");
  fillColor(0, 255, 0);
  delay(700);

  Serial.println("Self-test: BLUE");
  fillColor(0, 0, 255);
  delay(700);

  Serial.println("Self-test: WHITE");
  fillColor(255, 255, 255);
  delay(700);

  Serial.println("Self-test: CHASE");
  chase(255, 200, 20, 70);

  Serial.println("Self-test: OFF");
  fillColor(0, 0, 0);
}

void handleCommand(String command) {
  command.trim();
  command.toLowerCase();

  if (command.length() == 0) {
    return;
  }

  Serial.printf("Command: %s\n", command.c_str());

  if (command == "help") {
    printHelp();
    return;
  }

  if (command == "red") {
    fillColor(255, 0, 0);
    return;
  }

  if (command == "green") {
    fillColor(0, 255, 0);
    return;
  }

  if (command == "blue") {
    fillColor(0, 0, 255);
    return;
  }

  if (command == "white") {
    fillColor(255, 255, 255);
    return;
  }

  if (command == "off") {
    fillColor(0, 0, 0);
    return;
  }

  if (command == "redstone") {
    fillColor(255, 0, 0);
    return;
  }

  if (command == "diamond") {
    fillColor(74, 232, 224);
    return;
  }

  if (command == "lapis") {
    fillColor(56, 109, 222);
    return;
  }

  if (command == "emerald") {
    fillColor(46, 204, 113);
    return;
  }

  if (command == "rainbow") {
    rainbow(10);
    return;
  }

  if (command == "chase") {
    chase(255, 200, 20, 70);
    return;
  }

  if (command == "boot") {
    runBootSelfTest();
    return;
  }

  if (command.startsWith("set ")) {
    int firstSpace = command.indexOf(' ');
    int secondSpace = command.indexOf(' ', firstSpace + 1);
    int thirdSpace = command.indexOf(' ', secondSpace + 1);

    if (firstSpace > 0 && secondSpace > firstSpace && thirdSpace > secondSpace) {
      int r = command.substring(firstSpace + 1, secondSpace).toInt();
      int g = command.substring(secondSpace + 1, thirdSpace).toInt();
      int b = command.substring(thirdSpace + 1).toInt();

      r = constrain(r, 0, 255);
      g = constrain(g, 0, 255);
      b = constrain(b, 0, 255);
      fillColor(static_cast<uint8_t>(r), static_cast<uint8_t>(g), static_cast<uint8_t>(b));
      return;
    }

    Serial.println("Invalid format. Use: set R G B");
    return;
  }

  Serial.println("Unknown command. Type 'help'.");
}

void setup() {
  Serial.begin(115200);
  delay(100);
  Serial.println();
  Serial.println("LED strip standalone test starting...");
  Serial.printf("Pin=%u, LEDs=%u, Brightness=%u\n", LED_PIN, LED_COUNT, LED_BRIGHTNESS);

  strip.begin();
  strip.setBrightness(LED_BRIGHTNESS);
  strip.clear();
  strip.show();

  printHelp();
  runBootSelfTest();
}

void loop() {
  while (Serial.available() > 0) {
    char c = static_cast<char>(Serial.read());
    if (c == '\n' || c == '\r') {
      if (inputBuffer.length() > 0) {
        handleCommand(inputBuffer);
        inputBuffer = "";
      }
      continue;
    }

    if (inputBuffer.length() < 120) {
      inputBuffer += c;
    }
  }
}
