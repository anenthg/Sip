# Sip 💧

A macOS menu bar app that plays a gentle water sound every 30 minutes to remind you to drink. It only plays when you're on your home Wi-Fi and inside your active hours.

## Build & install

```sh
./build.sh            # builds build/Sip.app
./build.sh --install  # copies to /Applications and launches
```

On first launch, allow **Location** access. Since macOS 14, apps can only read the Wi-Fi name (SSID) with that permission. Sip never reads or stores your location. Then open **Settings… → Home network → Use current network as home**.

## How reminders fire

A reminder plays when **all** of these are true:
- reminders are on and not paused
- the screen is unlocked (optional)
- the time is inside your active hours and days (windows that run past midnight work)
- the location rule matches: *only at home* (default), *everywhere*, or *only away*

The interval counts from whichever came last: the last reminder, the moment the conditions became true (e.g. you got home), or when you tapped **I drank**.

## Settings
Interval, active hours and days, home SSIDs, location mode, sound (3 synthesized water sounds, macOS Bottle/Submarine/Glass/Pop, or your own file), volume, optional notification banner, sip size, daily goal, menu bar countdown, and launch at login.
