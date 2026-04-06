# LED Strip Test Firmware

Standalone firmware to test WS2812/NeoPixel strip on ESP8266 without Wi-Fi/WebSocket.

## Files

- `led_strip_test.ino`

## Default setup

- Data pin: `D5` (GPIO14)
- LED count: `16`
- Baud rate: `115200`

If you need to test `D3` instead, change `LED_PIN` in `led_strip_test.ino`.

## What happens on boot

The sketch runs a self-test sequence:

1. Red
2. Green
3. Blue
4. White
5. Chase animation
6. Off

## Serial commands

Open Serial Monitor (`115200`) and send:

- `help`
- `red`, `green`, `blue`, `white`, `off`
- `redstone`, `diamond`, `lapis`, `emerald`
- `rainbow`
- `chase`
- `set R G B` (example: `set 255 80 0`)
- `boot` (run self-test again)
