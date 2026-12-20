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

## Open in Xcode

Open `GyverTwink.xcodeproj`, select an iPhone simulator or a connected iPhone, set your signing Team, then build. The app requests Local Network permission at first discovery.

## Build with xtool

From this directory, build the iOS app with:

```sh
xtool dev build
```

To install and run it on a connected iPhone over USB:

```sh
xtool dev run --usb
```

Device deployment may require signing setup with `xtool setup`. This source package does not include a signed IPA or provisioning profile.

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
