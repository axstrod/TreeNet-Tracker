# Location Changer for iPhone

Changes the simulated location of the iPhone it runs on, with no PC around. Sideloaded, no jailbreak. It uses the
location simulation Apple built for app developers, the same as the [Windows app](../location-changer/README.md).

## Set up, once

1. Turn on **Settings > Privacy & Security > Developer Mode** if it isn't on already.
2. Sideload `LocationChanger.ipa` from the [releases page](https://github.com/axstrod/treenet-tracker/releases)
   (tags that start with `location-changer-ios-build`) with Sideloadly. Keep the bundle ID it suggests.
3. With the iPhone still plugged in, open the Windows app and press **Set up the iPhone app**.
4. On the iPhone, open the app's setup screen, install **Clash Mi** and add the loopback profile. Select it in
   Clash Mi and turn it on.
5. On Wi-Fi, choose a spot and press **Move my iPhone here**. The first time downloads Apple's developer files.

## What to expect

- **Clash Mi has to be on.** iOS only lets an app reach the phone's own developer connection through a VPN. The
  profile is [loopback.yaml](loopback.yaml), which sends other traffic straight out and uses no server.
- **With no Wi-Fi around**, turn on Airplane Mode, change the location, then turn Airplane Mode off. iOS refuses the
  first connection while mobile data is the only network.
- **The app has to stay open in the background.** Swiping it away brings the real location back. If the connection
  drops, the app reconnects, and sends a notification if it can't.
- **After a restart**, do the first change on Wi-Fi.
- **Free Apple ID:** the app expires after 7 days. Sideload it again over the top to keep the setup.
- **Changing the passcode** undoes the pairing. Repeat step 3.
- Apps can tell that a location is simulated. Games, banks and dating apps may block or ban accounts for it.

## How it works

`core/` is a small Rust library on top of [idevice](https://github.com/jkcoxson/idevice). It connects to the phone's
pairing service at `10.7.0.1`, opens a developer tunnel, mounts Apple's developer image when needed and holds the
location. `App/` is the SwiftUI app, which sends the spot again every few seconds and keeps itself running.

The pairing file in the app's Documents folder gives full developer access to that iPhone. Don't share it.

## Work on it

`cargo test` in `core/` runs anywhere. The app needs a Mac with Xcode, Rust and XcodeGen;
`.github/workflows/build-location-changer-ipa.yml` has the steps, and takes screenshots in a simulator with
`-demo setup|on|failed`. A simulator has no developer connection, so real use can only be tested on an iPhone.
