# GyverTwink ESP8266 firmware v1.2 (patched)

This is the original GyverTwink v1.2 sketch with a bounds-safe terminal
calibration step for a full 500-LED strip.

## What changed

When the protocol receives calibration index `cfg.ledAm`, the sketch stores the
previous LED's coordinates as before, but does not try to light that terminal
index. With 500 LEDs, valid array indices are `0...499`; the original code
attempted to write `leds[500]`.

All other calibration packet fields and behavior are unchanged. The final index
is encoded in the original base-100 form, so index 500 is `[5, 0]`.

## Build

Open `GyverTwink_v1.2.ino` with Arduino IDE and install the ESP8266 board core
and libraries listed in the main project README. All files in this directory
must remain together as the sketch.

Upstream source: https://github.com/AlexGyver/GyverTwink
Project documentation: https://alexgyver.ru/gyvertwink/
