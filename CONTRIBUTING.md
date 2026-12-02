# Contributing

For installing, see the [README](README.md).

## What the image is

openHC's own image bundle for the board, with its Buildroot root filesystem
replaced by Debian trixie:

- **From openHC, unchanged:** the kernel, the bootstrap kernel and boot-init
  (what the flasher writes to the eMMC slots), the full kernel in `/boot` that
  the bootstrap kexecs into, `/lib/modules`, `/lib/firmware`, the daemons in
  `/opt/ohc` (iod, audiod, sysmond, webd, the Zigbee/Z-Wave/Bluetooth bridges,
  all static binaries), and `/etc` where Debian has nothing of the same name:
  openHC's init scripts, `asound.conf`, udev rules, MQTT and mDNS config.
- **From Debian:** the base system, the programs openHC's scripts start
  (mosquitto, avahi, hostapd, squeezelite, ...), and a compiler.
- **Built in the image, as openHC builds them:** shairport-sync with AirPlay 2
  and nqptp (Debian's shairport-sync is classic AirPlay only), and openHC's
  ALSA tone plugin against Debian's alsa-lib.
- **openHC's on-screen web view,** from its Buildroot root: WPE WebKit with the
  WPE Platform API and Mesa's `sgx` driver, which Debian doesn't ship. The
  image keeps that root (about 290 MB) in `/usr/lib/openhc/display`, and
  `/usr/bin/webview` runs openHC's webview inside it.

openHC's boot scripts run as they do on Buildroot, in order, from one systemd
unit (`openhc.service` → `/usr/lib/openhc/rc`), minus the ones for the base
system that Debian provides. `S00kexec`, the handoff from the bootstrap kernel
to the full one, runs before systemd (`/usr/sbin/init.openhc`), and so does a
first-boot guard: no network address within five minutes of the first boot
puts the box back in openHC's SSH installer instead of leaving it dark.

**The HC-800** is a PC with GRUB, and openHC runs it from a RAM initramfs,
so its Debian root lives somewhere else: a file, `/openhc-root.ext4`, on the
stock Control4 root partition (sda4), next to Control4's own files, which stay
bootable. The image carries:

- openHC's kernel, unchanged, and in place of openHC's initramfs a small
  loader, `openhc-hc800-loader.gz` (openHC's ACPI tables, Debian's static
  busybox, [`debian/hc800/init`](debian/hc800/init)). The flasher writes both
  to sda3 as openHC's kernel and initrd.
- The Debian root as `openhc-hc800-rootfs.ext4.gz`. The flasher copies it to
  sda4 as `/openhc-root.ext4.gz`; at the next boot the loader unpacks it over
  `/openhc-root.ext4`, deletes the `.gz`, loop-mounts the root and switches to
  it, keeping sda4 at `/mnt/ohc-host`. A power cut while it unpacks leaves the
  `.gz`, and the next boot starts again.
- `openhc-growroot.service` grows the root into sda4's free space, keeping
  1 GB free for the next install's `.gz` (an update writes it while the old
  root runs).
- `ths8200`, the component video tool `S47video` runs, built from openHC's
  source.

The flasher installs it boot-once first: if the first boot fails (the
first-boot guard reboots it after five minutes without a network address), the
next boot is Control4's. Once the flasher sees it up, it makes it the default.
Control4's factory restore (the ID button) re-creates sda4, and the root with
it.

**Keeping up with openHC** is a submodule bump: kernel, driver, firmware,
daemon and config changes all come from openHC's bundle for the pinned commit.
This repo only changes when openHC starts a new compiled program (its Debian
package goes in [`debian/packages`](debian/packages)) or adds a base-system
script that systemd replaces (it joins the skip list in
[`debian/overlay/usr/lib/openhc/rc`](debian/overlay/usr/lib/openhc/rc)).

## Building

```sh
git submodule update --init
make image BOARD=ea3-v1          # fetches openHC's bundle for the submodule's commit (gh)
make image BOARD=ea3-v1 OPENHC_BUNDLE=path/to/openhc-ea3-v1-….zip
make boards                      # ea1-v1 ea1-v2 ea1-v2-poe ea3-v1 ea3-v2 ea5-v1 ea5-v2 hc800
```

`make image` runs [`debian/build.sh`](debian/build.sh) in a privileged
`debian:trixie` container (mmdebstrap) and writes
`output/openhc-debian-<board>.zip`. openHC's bundle comes from a published
openHC release of the pinned commit, else openHC's `dev` release, else the CI
run's artifact.

CI ([`images.yml`](.github/workflows/images.yml)) builds every board on
each push to main and publishes them as the rolling `dev` pre-release; a
published release gets the same zips, named with its tag.

Bump openHC:

```sh
git -C openHC fetch && git -C openHC checkout <commit>
git add openHC && git commit -m "openHC: bump to <sha>"
```

## Layers

Another repository builds its image on this one by passing a layer directory:

```sh
debian/build.sh <openhc-bundle.zip> <out.zip> path/to/layer
make image LAYERS=path/to/layer        # the same, through make (the path must be inside this repo's tree, which docker mounts)
```

A layer has any of:

| File | What |
|---|---|
| `name` | one word, appended to `/etc/openhc-release`'s `variant=` line |
| `packages` | more Debian packages, same format as [`debian/packages`](debian/packages) |
| `overlay/` | files copied over the root, after this repo's overlay; an `/etc/init.d/S??name` script starts with openHC's |
| `hook.sh` | run on the build host once the root is in place, with `R` (the root), `O` (openHC's rootfs, unpacked) and `LAYER` (the layer's directory) |

An add-on installed on the running box (as
[c4-ea-homeassistant](https://github.com/The1TrueJoe/c4-ea-homeassistant)
does, with apt and an install script) is often simpler: one image for
everyone, and the add-on updates on its own.
