# MC Box Flutter App

Flutter client for ESP8266 devices with the custom MC Box firmware.

## Features

- UDP broadcast discovery of ESP devices in local network.
- Device list screen with manual IP connection fallback.
- Device screen with WebSocket connection status, `ping`, and live event log.
- Minecraft ore-style control buttons (Redstone, Diamond, Lapis, Emerald) that
  send `set_led_color` over WebSocket with explicit `r/g/b`.
- Real-time LED color sync: when one client changes color, all connected
  clients receive `led_state` and update selected color in UI.
- Settings screen:
    - View current device status.
    - List saved Wi-Fi networks.
    - Edit/delete saved networks.
    - Scan visible Wi-Fi networks and save selected network.

## Discovery Protocol

The app sends UDP broadcast to port `4210`:

```json
{"type":"discover_request","protocol":"mc_box_v1"}
```

ESP should answer with:

```json
{
  "type":"discover_response",
  "protocol":"mc_box_v1",
  "device":"ESP8266",
  "chip_id":"ABC123",
  "ws_port":81
}
```

## Run

```powershell
cd flutter_app
C:\Users\Rewbed\tools\flutter\bin\flutter.bat run
```

## App Icon (Single Source)

- Source file: `assets/icon/app_icon.png`
- Regenerate icons for all platforms:

```powershell
cd flutter_app
C:\Users\Rewbed\tools\flutter\bin\flutter.bat pub run flutter_launcher_icons
```

## Platforms

- Windows desktop
- Android
