# wifi-changer

macOS app that joins a Wi-Fi network while presenting a custom device name and MAC address.

## Build

```sh
./build.sh
open WiFiChanger.app
```

No Xcode needed, just the command line tools. SPM builds the binary, `build.sh` wraps it in a bundle and ad-hoc signs it.

## What it actually changes

Two separate things the router sees:

| Thing | How | Sticks? |
|---|---|---|
| Device name | `scutil --set ComputerName / LocalHostName / HostName` | Yes, until changed back |
| MAC address | `ifconfig en1 ether ...` | No, resets on reboot |

The device name is sent as the DHCP hostname (option 12) when the interface associates, which is why the app disassociates, sets identity, then joins. Changing the name while already connected does nothing until the next DHCP exchange.

`LocalHostName` gets sanitized to alphanumerics and hyphens because Bonjour requires it. `ComputerName` keeps whatever you typed.

## Wi-Fi is en1 on this machine

Mac mini puts Ethernet on `en0` and Wi-Fi on `en1`. Laptops are usually the reverse. The app reads it from `networksetup -listallhardwareports` at launch instead of hardcoding.

## MAC spoofing on Apple Silicon: read this

**This may not work on your M4.** Apple Silicon Wi-Fi drivers frequently reject `SIOCSIFLLADDR` (the ioctl behind `ifconfig ether`), and when they reject it they often do so silently: the command exits 0 and the address doesn't change.

The app does not trust the exit code. It reads the interface back after setting and shows an error if the driver ignored it. To find out where you stand: launch the app, hit **Random (Apple)**, then **Apply Identity**. It will tell you truthfully.

If the driver refuses, the supported path is Apple's own per-network MAC randomization:
System Settings › Wi-Fi › (network) Details › **Private Wi-Fi Address** › Fixed or Rotating.
That gives a different MAC per SSID and survives reboots, but you don't choose the value.

Old guides tell you to run `airport -z` to disassociate first. That binary was removed in macOS 14. This app uses CoreWLAN's `disassociate()` instead, which is the current equivalent and avoids power-cycling the interface (power-cycling is what usually reverts a spoofed MAC).

## Randomize options

- **Random (Apple)** keeps your real `d4:63:c0` OUI and randomizes the last 3 octets. Looks like a normal Apple device in an OUI lookup.
- **Random (any)** sets the locally-administered bit. Same class of address macOS uses for private Wi-Fi addresses. Some networks treat these differently.
- **Vendor** menu picks a real OUI from another manufacturer.
- **Restore hardware address** goes back to the burned-in MAC, read from IOKit via `networksetup` so it's correct even while spoofed.

Multicast addresses (low bit of the first octet set) are rejected in the field validator since they're never valid as a source.

## Permissions

- **Location Services** is required for Wi-Fi scanning on macOS 14+. Without it, the scan returns zero networks rather than erroring. Grant it when prompted, or in System Settings › Privacy & Security › Location Services.
- **Admin password** is prompted by macOS itself (via `osascript ... with administrator privileges`) for the `ifconfig` and `scutil` calls. The app never sees or stores the password. One prompt per Apply.

Because the bundle is ad-hoc signed, its code identity changes on every rebuild, so macOS re-asks for Location permission after `./build.sh`.

## Notes

- MAC resets on reboot. Device name does not, so restore it manually if you care.
- Restoring the name: the original on this machine was `Alina's Mac mini`.
