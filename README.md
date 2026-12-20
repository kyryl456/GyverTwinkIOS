# GyverTwink iOS

Native SwiftUI iPhone client and patched ESP8266 firmware for GyverTwink.

## Included

- UDP broadcast discovery on port `8888` using the original `GT` packet header.
- Read original controller settings.
- Power, brightness, LED count, automatic/random effect switching, interval and sleep timer.
- All 22 original effect slots (11 palettes × gradient/noise modes).
- Per-effect favorite, scale and speed controls.
- Dark SwiftUI interface.
- Automatic camera calibration using the original Android/Processing brightness-grid algorithm.
- Bundled original v1.2 firmware with a safe 500-LED calibration boundary fix.

## Important protocol facts from the supplied original source

- UDP port: `8888`.
- Every packet starts with bytes `0x47 0x54` (`GT`).
- Discovery request payload: `[0]`; ESP response payload: `[0, lastIPv4Octet]`.
- Settings request payload: `[1]`; response payload has 10 bytes.
- General settings commands use payload `[2, command, value]`.
- LED count uses `[2, 0, ledCount / 100, ledCount % 100]`.
- Effect selection uses `[4, 0, effectIndex]`; response returns favorite, scale and speed.
- Effect parameters use `[4, 1|2|3, value]`.

## Download and sideload

Download the latest [GyverTwink.ipa](https://github.com/kyryl456/GyverTwinkIOS/releases/latest/download/GyverTwink.ipa).
The IPA is **unsigned** and has no provisioning profile, so it cannot be installed
by opening it in Files. Sign and install it with a sideloading tool such as
[Sideloadly](https://sideloadly.io/) or [AltStore](https://altstore.io/).

### Sideloadly (Windows or Mac)

1. Install Sideloadly from its [official site](https://sideloadly.io/).
2. Connect the iPhone to your computer, unlock it, and tap **Trust This Computer**
   if prompted.
3. Open Sideloadly, choose the downloaded `GyverTwink.ipa`, enter your Apple ID,
   and click **Start**. Sideloadly signs the app for your device and installs it.
4. If iOS asks, enable Developer Mode as described below, then retry installation.
5. After installation, open GyverTwink and allow Local Network access when asked.

A free Apple ID signing usually expires after 7 days; refresh/reinstall the app
with the sideloading tool when needed. A paid Apple Developer account provides a
longer signing period.

### Enable Developer Mode (iOS 16 and later)

1. On the iPhone, open **Settings → Privacy & Security → Developer Mode** and
   turn it on. The setting may appear after the iPhone has been paired with a
   computer or an installation has been attempted.
2. Tap **Restart** and wait for the iPhone to reboot.
3. Confirm **Turn On** in the post-restart prompt and enter the iPhone passcode.

Developer Mode permits locally installed development-signed apps to run. Only
install IPAs from sources you trust. See [Apple's Developer Mode guide](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device).

## First test

1. Connect iPhone and the ESP8266 to the same Wi-Fi network.
2. Allow the Local Network permission prompt.
3. Tap the scan button.
4. Select the controller if multiple devices appear.
5. Try power, brightness and an effect.

## Camera calibration

The calibration screen follows the original Android/Processing workflow: it
captures a baseline brightness grid, asks the ESP8266 to pulse LEDs sequentially,
selects the grid cell with the greatest positive brightness change, and includes
that cell with the next LED index in the original `GT` calibration packet. Keep
the phone fixed and frame the whole garland during the sequence. The grid is 60
columns wide, as in the original client; repeated grid cells are shown because
the original algorithm does not deduplicate them.

The original v1.2 firmware writes `leds[500]` while processing the terminal
calibration step for a 500-LED strip. The bundled patch stores LED 499's
coordinates but skips lighting the out-of-range terminal index. **Flash the
patched firmware in `firmware/GyverTwink_v1.2` to calibrate a full 500 LEDs.**
The firmware source and dependencies are included; use Arduino IDE/CLI with the
ESP8266 core and listed libraries to build and flash it.

## Firmware source

- Original project: https://github.com/AlexGyver/GyverTwink
- Project documentation: https://alexgyver.ru/gyvertwink/
- Patched sketch: `firmware/GyverTwink_v1.2/`
- Bundled libraries: `firmware-libraries/`

In Arduino IDE, copy `firmware-libraries` into the Arduino libraries directory
or install the same libraries through Library Manager, then open
`firmware/GyverTwink_v1.2/GyverTwink_v1.2.ino`. Keep all sketch files together.
Preserve the upstream notices in the firmware and dependency folders.

## Known limitations

- Calibration matches the original algorithm's 60-column grid and brightest-cell selection; glare, camera movement, or LEDs sharing a grid cell can affect coordinates.
- No custom scenes, music analysis, widgets, Shortcuts or new effects.
- The old firmware has no API for custom effects; new effects require compatible controller firmware. This project keeps the old protocol path separate so legacy units remain supported.
- The firmware reports settings but does not report the currently active effect, so the app starts by loading effect slot 0.
- Discovery depends on UDP broadcast being allowed by the Wi-Fi network. Guest/client-isolated networks may block it.

## Licensing

The original firmware and each bundled dependency retain their respective license
notices in their source folders. The iOS client is an independent implementation;
review licensing before redistribution.

## Установка на iPhone (инструкция на русском)

Скачайте последнюю версию [GyverTwink.ipa](https://github.com/kyryl456/GyverTwinkIOS/releases/latest/download/GyverTwink.ipa).
Файл **не подписан**, поэтому установить его обычным открытием в приложении
«Файлы» нельзя. Для установки используйте программу для sideload, например
[Sideloadly](https://sideloadly.io/) или [AltStore](https://altstore.io/).

### Установка через Sideloadly (Windows или Mac)

1. Скачайте и установите Sideloadly с [официального сайта](https://sideloadly.io/).
2. Подключите iPhone к компьютеру, разблокируйте его и нажмите «Доверять этому
   компьютеру», если появится запрос.
3. Откройте Sideloadly, выберите скачанный `GyverTwink.ipa`, введите Apple ID и
   нажмите **Start**. Sideloadly подпишет приложение для вашего устройства и
   установит его.
4. Если iOS попросит включить режим разработчика, выполните шаги ниже и
   повторите установку.
5. Запустите GyverTwink и разрешите доступ к локальной сети для поиска ESP8266.

При бесплатной подписи Apple ID приложение обычно нужно обновлять/переподписывать
примерно каждые 7 дней через программу sideload. С платной учётной записью
Apple Developer срок подписи дольше.

### Как включить режим разработчика (iOS 16 и новее)

1. На iPhone откройте **Настройки → Конфиденциальность и безопасность → Режим
   разработчика** и включите его. Пункт может появиться после подключения
   устройства к компьютеру или первой попытки установки.
2. Нажмите **Перезагрузить** и дождитесь перезапуска iPhone.
3. После перезагрузки подтвердите включение режима разработчика кнопкой
   **Включить** и введите код-пароль iPhone.

Режим разработчика нужен для запуска локально установленных приложений с
подписью разработчика. Устанавливайте IPA только из источников, которым доверяете.
Подробнее — в [инструкции Apple](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device).
