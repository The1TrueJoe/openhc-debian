# openhc-debian

[openHC](https://github.com/The1TrueJoe/openHC) on Control4 EA-series
controllers (EA-1, EA-3, EA-5) and the HC-800, with a Debian root filesystem
in place of openHC's small Buildroot one. Everything openHC does still works: its web page,
the IO and radios on MQTT, AirPlay 2 on every audio output, the on-screen web
view on HDMI (component video on the HC-800). On top of that you get Debian: `apt install` whatever you like.

It is the base other projects build on:
[c4-ea-homeassistant](https://github.com/The1TrueJoe/c4-ea-homeassistant) adds
Home Assistant and Music Assistant to it as an add-on (the openHC flasher's
**Home Assistant** choice installs this image, then that).

## Install

You need the controller on your network and a Mac, Windows or Linux computer on the
same network.

1. Download your board's image, `openhc-debian-<board>-<version>.zip`, from the
   [latest release](https://github.com/The1TrueJoe/openhc-debian/releases)
   (until the first release, from **dev (rolling)**). The flasher's
   **Check** screen tells you the board (`ea3-v1`, `ea1-v2`, `hc800`, ...).
2. Download and open **ohc-flasher** from
   [openHC's releases](https://github.com/The1TrueJoe/openHC/releases), and
   pick your controller. The HC-800 needs a flasher that knows this image
   (an older one refuses the zip).
3. On **What should this controller run?**, pick **openHC**, then open **Use
   my own image** and choose the zip.
4. Press **Install**, and leave the box powered until the flasher says it is
   done.

From a terminal: `ohc-flash install <ip> --images openhc-debian-<board>-<version>.zip`.

Then:

- openHC's page: `http://<box address>/`
- SSH: `ssh root@<box address>`, password `openhc` (change it with `passwd`)
- Debian: `apt update && apt install <package>`

On an EA, installing erases the box's system partition. On the HC-800 the
Debian root is one file, `/openhc-root.ext4`, on Control4's root partition,
next to Control4's own system; the first boot is a one-off, and only once it
is up does the flasher make it what the box boots (so a failed first boot
comes back on Control4). The root grows into the partition's free space but
leaves 2.5 GB for `/data` (openHC's data directory on the same partition, kept
across reinstalls; Home Assistant and Music Assistant go there) and the next
install. Control4's factory recovery stays on the box; openHC's
[Recovery](https://the1truejoe.github.io/openHC/shared/recovery/) page explains
how to go back to Control4.

## How it differs from openHC's own image

- **Bigger:** several hundred MB more on the eMMC, and more memory in use.
- **Updates:** Debian's packages update with `apt`. openHC's part (kernel,
  drivers, its programs) updates by installing a newer image of this. On the
  HC-800, openHC's page does that on the box (**System → Software update**,
  following this repo's releases). The Debian root is replaced, so anything
  added with `apt` goes, and `/data` stays. Home Assistant and Music Assistant
  are added back after the reboot, with their settings. On the EAs, install the
  newer image with the flasher.
- **systemd** starts the system; openHC's own services still start from its
  init scripts, in order, as on openHC.

## Building on it

Add to a running box with `apt` and your own files, the way
c4-ea-homeassistant's add-on does, or build an image with your additions in it
(a layer). See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

MIT.
