# ESP8266 WebSocket API

Документ описывает все доступные WebSocket-события (команды) и ответы сервера в текущем скетче.

## Подключение

- Порт WebSocket: `81`
- URL в режиме точки доступа ESP: `ws://192.168.4.1:81`
- URL в режиме STA (если ESP подключилась к роутеру): `ws://<ip_esp_в_вашей_сети>:81`

## Сообщения сразу после подключения

После успешного подключения клиент получает:

1. `{"type":"hello","message":"ESP8266 websocket ready"}`
2. `wifi_status` (см. формат ниже)

---

## Команды клиента

Все команды (кроме `PING`/`ping`) отправляются JSON-строкой с полем `action`.

### 1) `ping`

Запрос:

```json
{"action":"ping"}
```

или с идентификатором:

```json
{"action":"ping","id":"req-42"}
```

Ответ:

```json
{"type":"pong","uptime_ms":123456}
```

или:

```json
{"type":"pong","uptime_ms":123456,"id":"req-42"}
```

### 2) `save_wifi` (алиас: `save_wifi_settings`)

Сохраняет/обновляет сеть.

Запрос:

```json
{"action":"save_wifi","ssid":"MyWiFi","password":"12345678"}
```

Ответы по порядку:

1. `ok`
2. `saved_wifi_list`
3. `wifi_status`

Примечание: после сохранения ESP пытается подключиться к первой доступной сохраненной сети. Если не получилось, остается в AP-режиме.

### 3) `delete_wifi` (алиас: `remove_wifi`)

Удаляет сеть по SSID.

Запрос:

```json
{"action":"delete_wifi","ssid":"MyWiFi"}
```

Ответы по порядку:

1. `ok`
2. `saved_wifi_list`
3. `wifi_status`

### 4) `get_saved_wifi` (алиас: `list_saved_wifi`)

Возвращает список сохраненных сетей.

Запрос:

```json
{"action":"get_saved_wifi"}
```

Ответ:

```json
{"type":"saved_wifi_list","items":["HomeWiFi","OfficeWiFi"]}
```

### 5) `scan_wifi` (алиас: `get_visible_wifi`)

Сканирует эфир и возвращает доступные сети.

Запрос:

```json
{"action":"scan_wifi"}
```

Ответ:

```json
{
  "type":"visible_wifi_list",
  "items":[
    {"ssid":"HomeWiFi","rssi":-57,"secure":true},
    {"ssid":"Guest","rssi":-72,"secure":false}
  ]
}
```

### 6) `wifi_status`

Возвращает текущий сетевой статус устройства.

Запрос:

```json
{"action":"wifi_status"}
```

Ответ:

```json
{
  "type":"wifi_status",
  "sta_connected":true,
  "sta_ssid":"HomeWiFi",
  "sta_ip":"192.168.1.25",
  "ap_enabled":false,
  "ap_ssid":"",
  "ap_ip":"",
  "ap_clients":0,
  "setup_ap_only":false
}
```

### 7) `set_led_color` (алиас: `set_color`)

Устанавливает цвет всей светодиодной ленты (16 LED на `D5`).

Цвет передается напрямую через `r`/`g`/`b` (диапазон `0..255`).

Запрос:

```json
{"action":"set_led_color","r":74,"g":232,"b":224}
```

Ответы по порядку:

1. `ok`
2. `led_state` (рассылается всем подключенным WebSocket-клиентам)

### 8) `get_led_state`

Возвращает текущий цвет ленты.

Запрос:

```json
{"action":"get_led_state"}
```

Ответ:

```json
{"type":"led_state","r":74,"g":232,"b":224}
```

---

## Текстовый ping (не JSON)

Можно отправлять просто текст:

- `PING`
- `ping`

Ответ:

```json
{"type":"pong","uptime_ms":123456}
```

---

## Форматы ответов

### `ok`

```json
{"type":"ok","action":"save_wifi","message":"WiFi saved"}
```

### `error`

```json
{"type":"error","action":"save_wifi","message":"Field 'ssid' is required"}
```

### `saved_wifi_list`

```json
{"type":"saved_wifi_list","items":["HomeWiFi","OfficeWiFi"]}
```

### `visible_wifi_list`

```json
{"type":"visible_wifi_list","items":[{"ssid":"HomeWiFi","rssi":-57,"secure":true}]}
```

### `wifi_status`

Поля:

- `sta_connected` — подключен ли STA к роутеру
- `sta_ssid` — SSID текущей STA-сети (если подключен)
- `sta_ip` — IP в STA-сети (если подключен)
- `ap_enabled` — включена ли точка доступа ESP
- `ap_ssid` — SSID точки доступа ESP
- `ap_ip` — IP точки доступа ESP
- `ap_clients` — число клиентов, подключенных к AP
- `setup_ap_only` — активен ли режим «только AP-настройка»

### `led_state`

- `r`/`g`/`b` — примененные RGB-значения

### `pong`

- `uptime_ms` — uptime устройства в миллисекундах
- `id` — возвращается, если передавался в `ping`

---

## Возможные ошибки (`error.message`)

- `Field 'action' is required`
- `Field 'ssid' is required`
- `Field 'r' is required`
- `Field 'g' is required`
- `Field 'b' is required`
- `Field 'r' must be in range 0..255`
- `Field 'g' must be in range 0..255`
- `Field 'b' must be in range 0..255`
- `Unknown action`
- `SSID is empty`
- `Storage is full`
- `Failed to write filesystem`
- `SSID not found`

---

## Минимальный пример клиента (Browser JS)

```js
const ws = new WebSocket("ws://192.168.4.1:81");

ws.onopen = () => {
  ws.send(JSON.stringify({ action: "ping", id: "boot-check" }));
  ws.send(JSON.stringify({ action: "wifi_status" }));
};

ws.onmessage = (e) => {
  console.log("WS <-", e.data);
};

ws.onerror = (e) => {
  console.error("WS error", e);
};
```
