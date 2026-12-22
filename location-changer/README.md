# Location Changer

A Windows app that sets the simulated GPS location of your own iPhone over USB. Click a spot on the map, press
**Move my iPhone here**, and apps on the phone see that spot. It uses the location simulation Apple built for
app developers, through [pymobiledevice3](https://github.com/doronz88/pymobiledevice3). No jailbreak.

## Set up

1. Install **Apple Devices** from the Microsoft Store, or iTunes. If Sideloadly already works on the PC, skip this.
2. Download `LocationChanger-Windows.zip` from the
   [releases page](https://github.com/axstrod/treenet-tracker/releases), right-click it and choose **Extract All**. Open
   `LocationChanger.exe` in the extracted folder. It isn't signed, so Windows may say "Windows protected your PC".
   Choose **More info > Run anyway**.
3. Plug in the iPhone, unlock it and tap **Trust**.
4. Turn on **Settings > Privacy & Security > Developer Mode**. The app makes that switch appear and tells you when it
   needs it. The phone restarts once.

The first connection needs internet, to fetch Apple's developer files.

## What to expect

- The fake location lasts while the cable is in and the app is open. Close the window, or press
  **Go back to my real location**, to undo it. If the phone ever stays stuck, restart it.
- **Tested on iOS 26.6**, where Find My stayed on the fake spot too. Others report Find My going back to the real
  location on 26.6 and later, and mixed results on iOS 27.
- Apps can tell that a location is simulated. Games, banks and dating apps may block or ban accounts for it.

The app knows that the phone accepted the spot, not which other apps believe it.

## Use it without the PC

The [iPhone app](../location-changer-ios/README.md) does the same thing from the phone itself. Sideload it, plug the
iPhone in, and press **Set up the iPhone app** here once. That pairs the app with the phone and copies its key over.
The key gives full developer access to that iPhone, so don't share it.

## Work on it

Python 3.13:

```
pip install -r requirements-dev.txt
python -m pytest
python -m location_changer
```

`.github/workflows/build-location-changer.yml` tests and builds the `.exe`. Logs and saved places are in
`%LOCALAPPDATA%\LocationChanger`.

pymobiledevice3 is GPL-3.0-or-later, so this folder is too. Leaflet is BSD-2-Clause. Map data is from OpenStreetMap.
