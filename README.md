# openhc-debian

[openHC](https://github.com/The1TrueJoe/openHC) on Control4 EA-series
controllers (EA-1, EA-3, EA-5), with a Debian root filesystem in place of
openHC's small Buildroot one. Everything openHC does still works: its web page,
the IO and radios on MQTT, AirPlay 2 on every audio output, the on-screen web
view on HDMI. On top of that you get Debian: `apt install` whatever you like.

It is the base other projects build on, such as
[c4-ea-homeassistant](https://github.com/The1TrueJoe/c4-ea-homeassistant).

## Install

You need the EA on your network and a Mac, Windows or Linux computer on the
same network.

1. Download your board's image, `openhc-debian-<board>-<version>.zip`, from the
   [latest release](https://github.com/The1TrueJoe/openhc-debian/releases)
   (until the first release, from **dev (rolling)**). The flasher's
   **Check** screen tells you the board (`ea3-v1`, `ea1-v2`, ...).
2. Download and open **ohc-flasher** from
   [openHC's releases](https://github.com/The1TrueJoe/openHC/releases), and
   pick your EA.
3. On **What should this controller run?**, pick **openHC**, then open **Use
   my own image** and choose the zip.
4. Press **Install**, and leave the box powered until the flasher says it is
   done.

From a terminal: `ohc-flash install <ip> --images openhc-debian-<board>-<version>.zip`.

Then:

- openHC's page: `http://<box address>/`
- SSH: `ssh root@<box address>`, password `openhc` (change it with `passwd`)
- Debian: `apt update && apt install <package>`

Installing erases the box's system partition. Control4's factory recovery stays
on the box; openHC's
[Recovery](https://the1truejoe.github.io/openHC/shared/recovery/) page explains
how to go back to Control4.

## How it differs from openHC's own image

- **Bigger:** several hundred MB more on the eMMC, and more memory in use.
- **Updates:** Debian's packages update with `apt`. openHC's part (kernel,
  drivers, its programs) updates by installing a newer image of this.
- **systemd** starts the system; openHC's own services still start from its
  init scripts, in order, as on openHC.

## Building on it

Another repository adds to this image with a layer: Debian packages, files and
a build hook. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

MIT.
