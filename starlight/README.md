# StarLight

iPhone app that designs and controls a car starlight headliner driven by an ESP32 running WLED.

- **Lights**: power, brightness, 3 colors, palette, effect, speed, density, how many stars are lit.
- **Design**: place stars on a roof map, color them, preview twinkling, send per-LED colors to the car.
- **Looks**: saved presets. Every look is a Siri phrase ("StarLight Galaxy"), usable by voice on CarPlay.
- **Car**: find/connect the controller, Siri phrase list, connection guide.

Hardware: see [PARTS.md](PARTS.md).

Build: `.github/workflows/build-starlight-ipa.yml` builds an unsigned IPA on a macOS runner and
publishes it as a `starlight-build-N` GitHub release for Sideloadly.
