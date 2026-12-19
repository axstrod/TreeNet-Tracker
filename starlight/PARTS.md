# StarLight: car starlight headliner parts list

This is the hardware for the StarLight iPhone app. The app controls an ESP32 running
[WLED](https://kno.wled.ge) (free firmware) over Wi-Fi. Siri runs your saved looks by voice,
including while the phone is on CarPlay.

Prices are rough US street prices (Amazon / AliExpress, late 2026). Check before you buy.

## Pick a build

| | A. Per-star control (recommended) | B. Classic fiber kit |
|---|---|---|
| Light source | Addressable RGB pixels, each lighting a small bundle of fibers | One RGB(W) light engine for all fibers |
| "How many turn on", per-star colors, Designer tab | Yes | No (whole sky is one color) |
| Colors, brightness, effects, speed, Siri | Yes | Yes |
| Difficulty | Medium | Easy |
| Rough cost | $110–170 | $70–120 |

## Build A: addressable pixels + fiber bundles (recommended)

Each LED pixel is one "star group". Push 4–8 fibers into each pixel's lens with heat-shrink,
so 50 pixels gives 200–400 stars, and every group can have its own color and twinkle.

| # | Part | Qty | ~Price | Notes |
|---|---|---|---|---|
| 1 | **QuinLED Dig-Uno** pre-assembled WLED controller (ESP32) | 1 | $30–45 | Built for WLED: onboard fuse, level shifter, screw terminals. [quinled.info](https://quinled.info/pre-assembled-quinled-dig-uno/). Budget alternative: Athom or Gledopto WLED controller, or a bare ESP32 dev board + parts in row 9. |
| 2 | WS2812B (or WS2811) 12 mm 5 V pixel string, 50 pcs | 1–2 | $15–25 each | 5 V version. Each pixel = one star group. 50 is good for a sedan, 100 for an SUV. |
| 3 | PMMA end-glow fiber optic strand, 0.75 mm, ~2–3 m long | 300–500 strands | $20–35 | Sold as "fiber optic star ceiling" bundles. Mix of 0.5/0.75/1.0 mm gives star size variety. |
| 4 | 12 V → 5 V DC-DC buck converter, 10 A, waterproof | 1 | $12–18 | 50 pixels at full white is ~3 A, 100 pixels ~6 A. WLED's brightness limiter keeps it lower. |
| 5 | Add-a-circuit fuse tap (match your fuse type: ATO/mini/low-profile mini/micro2) | 1 | $8–12 | Pick an **accessory/ignition** fuse so lights turn off with the car. |
| 6 | Inline blade fuse holder + 7.5 A fuse | 1 | $5 | On the 12 V feed, close to the fuse tap. |
| 7 | 18 AWG two-conductor wire, ~5 m | 1 | $8 | 12 V feed from the fuse box to the buck converter. |
| 8 | JST-SM 3-pin pigtails + heat-shrink + Wago 221 lever nuts | 1 kit | $10 | Lets you unplug the headliner. |
| 9 | (Only with a bare ESP32) 74AHCT125 level shifter, 330 Ω resistor, 1000 µF 10 V capacitor | 1 each | $5 | Dig-Uno already has these. |
| 10 | Heat-shrink tubing, 8–10 mm | 1 pack | $6 | Holds a fiber bundle onto each pixel. |
| 11 | Headliner tools: thin awl or 1 mm drill bit, E6000 or hot glue, flush cutters | — | $10–15 | Poke fibers through, glue on the back, trim flush on the front. |

## Build B: classic fiber kit with an RGB engine

| # | Part | Qty | ~Price | Notes |
|---|---|---|---|---|
| 1 | Car starlight kit with a 12 V RGB or RGBW light engine (many include a twinkle wheel) | 1 | $40–80 | Throw away its remote/app module, keep the LED engine. |
| 2 | QuinLED **An-Penta** (analog PWM WLED controller) or ESP32 + 3–4 logic-level MOSFETs (IRLZ44N) | 1 | $15–45 | Drives the engine's R, G, B, W channels. |
| 3 | Rows 5–8 and 11 from Build A | — | ~$35 | Same power and install parts. No buck converter needed if the engine is 12 V. |

Twinkle wheels spin on their own, so the app's Speed slider changes the WLED effect speed,
not the wheel.

## Wiring (Build A)

```
Fuse box (ACC) ─ fuse tap ─ 7.5 A inline fuse ─ 18 AWG ─► Buck 12V→5V ─► Dig-Uno 5V in
                                                                     │
Car ground (body bolt) ──────────────────────────────────────────────┘
Dig-Uno LED out (5V, GND, DATA) ─► JST plug ─► pixel 0 ─► pixel 1 ─► … (snake front to back)
```

- Ground the buck converter to a bare-metal body bolt.
- Run the chain in rows that alternate direction (the Designer's Scatter does the same, so LED numbers match).
- Inject 5 V and ground again at the far end if you go past ~100 pixels.

## Setup

1. Flash WLED from [install.wled.me](https://install.wled.me) in Chrome on a PC (Dig-Uno ships with WLED already).
2. In WLED: **Config → LED Preferences**, set LED count and type WS281x, the data GPIO from your controller's manual (GPIO 16 on the Dig-Uno LED1 output). Set the current limit to your buck converter's rating minus ~20%.
3. In WLED: **Config → WiFi**, join your iPhone's Personal Hotspot (turn on *Maximize Compatibility*), or use the car's Wi-Fi hotspot if it has one.
4. Open StarLight, go to the **Car** tab, connect, and allow Local Network access when iOS asks.
5. Siri phrases: "Turn on StarLight", "StarLight Galaxy", "Next StarLight look", "Slow down StarLight".

## Things to know

- **CarPlay screen buttons aren't possible with a sideloaded app.** Apple only gives the CarPlay entitlement to approved developer accounts. Siri voice control works in CarPlay instead.
- If Siri doesn't recognize the built-in phrases (sideloaded apps can be flaky here), open the Shortcuts app, add a StarLight action such as "Set Starlight Look → Galaxy", and name the shortcut "Galaxy lights". Siri runs shortcuts by their name.
- A Sideloadly install with a free Apple ID expires after 7 days. Re-sideload to renew; your looks and design stay saved.
- Check local laws on interior lighting while driving; keep red/blue flashing effects off on the road.
