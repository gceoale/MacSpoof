# MacSpoof

macOS app that joins a Wi-Fi network while presenting a custom device name and MAC address.

(Repo folder is still `wifi-changer`; the built app is `MacSpoof.app`.)

## Build

```sh
./build.sh
open MacSpoof.app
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

## Profiles and restore

- **Save current configuration** snapshots the live MAC, device name, and advertised model into a named profile. Applying it later re-sets all three in one click. Saved to `~/Library/Application Support/MacSpoof/profiles.json`, so they survive quitting.
- **Turn spoofer off** kills the *active* spoofs: reverts the MAC to the hardware address and stops the Bonjour model advertisement. It leaves the device name alone, because a renamed machine has no "real" name stored anywhere on disk. If you want a specific name back, save it as a profile and apply that. The button greys out when there's nothing to turn off.

Applying a profile prompts once for admin (MAC + name changes need it). Turn-spoofer-off only prompts if the MAC actually needs reverting; stopping the model advertisement is in-process and free.

## Device type on scanners

Changes what network scanners (Fing, router client lists, other Apple devices) show as the *device type* — the "Mac mini" label and icon, not just the name.

**How it works:** the app publishes a `_device-info._tcp` Bonjour record with a `model=` value you pick. That TXT record is exactly what scanners read to choose the device type and icon. Apple model identifiers (`iPhone16,1`, `AppleTV14,1`, ...) render as that specific device; arbitrary strings show as generic. Presets are provided plus a custom field. Runs in userspace, no root or password needed.

**Honest limits:**
- It works cleanly **only while macOS Sharing is off** (System Settings › General › Sharing). With Sharing on, the system publishes its own `model=Mac16,10` record for the same host and a scanner may see both. This machine currently has Sharing off, so the field is clear.
- It does **not** rewrite the system's built-in advertisement. That comes from `hw.model` through IOKit and can't be changed without disabling SIP, which this app won't do. It publishes an additional record, not a replacement.
- The DHCP fingerprint (option 55/60, used by Fingerbank-based tools) is still stock macOS and isn't spoofable through supported APIs. The dominant signal for most consumer scanners is the MAC OUI, which the MAC section already controls, so pairing a vendor OUI with a matching model is the convincing combo.
- The record lives only while the app is running. Quit the app and it deregisters, same as the MAC resetting on reboot.

## Randomize options

- **Random (Apple)** keeps your real `d4:63:c0` OUI and randomizes the last 3 octets. Looks like a normal Apple device in an OUI lookup.
- **Random (any)** sets the locally-administered bit. Same class of address macOS uses for private Wi-Fi addresses. Some networks treat these differently.
- **Vendor** menu picks a real OUI from another manufacturer.
- **Restore hardware address** goes back to the burned-in MAC, read from IOKit via `networksetup` so it's correct even while spoofed.

Multicast addresses (low bit of the first octet set) are rejected in the field validator since they're never valid as a source.

## Permissions

### Location Services

Required for scanning on macOS 14+. Without it the scan returns zero networks instead of erroring, which is a confusing failure if you don't know to look for it.

CoreWLAN needs the permission but never asks for it, so the app makes an explicit CoreLocation request on launch. That's what puts it in the Settings list: **an app only appears under Privacy & Security › Location Services after it has requested authorization at least once.** Launch the app first, then the switch exists.

- **First launch:** a dialog appears, click Allow. Done.
- **Missed or denied it:** the orange banner in the app has an **Open Settings** button, or go to System Settings › Privacy & Security › Location Services and switch on MacSpoof. Only `notDetermined` can re-prompt; once denied, the switch is the only way back.
- **Not in the list at all:** the app hasn't successfully launched and requested yet. See Gatekeeper below.
- **Global toggle:** Location Services itself must be on at the top of that same pane, or no per-app switch does anything.

Because the bundle is ad-hoc signed, its code identity changes on **every** `./build.sh`, so macOS treats each rebuild as a different app and re-asks. Annoying but expected.

### Gatekeeper

Ad-hoc signed apps get quarantined. If it refuses to open, right click › Open, or:

```sh
xattr -dr com.apple.quarantine MacSpoof.app
```

An app killed by Gatekeeper never requests location, which is the usual reason it's missing from the list.

### Admin password

Prompted by macOS itself (via `osascript ... with administrator privileges`) for the `ifconfig` and `scutil` calls. The app never sees or stores it. One prompt per Apply, since all privileged steps are batched into a single call.

## Notes

- MAC resets on reboot. Device name does not, so restore it manually if you care.
- Restoring the name: the original on this machine was `Alina's Mac mini`.
