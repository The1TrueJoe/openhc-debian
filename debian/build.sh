#!/usr/bin/env bash
# Build the Debian image for an openHC board: openHC's own bundle with its
# Buildroot root replaced by a Debian trixie root. The EA boards' root goes in
# the bundle's rootfs.ext2 (p1 on the eMMC); the HC-800's is a file on the
# stock root partition, booted by a small loader initramfs (debian/hc800/).
#
#   debian/build.sh <openhc-bundle.zip|dir> <out.zip> [layer-dir...]
#
# IMAGE_VERSION (the release tag or commit, as in the zip's name) goes in
# /etc/openhc-release as image_version=.
#
# A layer adds to the image (another repository's, built on this one). Each is a
# directory with any of:
#   name       one word, appended to /etc/openhc-release's variant line
#   packages   more Debian packages, in the same format as debian/packages
#   overlay/   files copied over the root, after this repo's overlay
#   hook.sh    run on the build host once the root is in place, with R (the
#              root), O (openHC's rootfs, unpacked) and LAYER (the layer dir)
#
# Runs as root on Debian (in CI and `make image`: a privileged debian:trixie
# container). From openHC's bundle it keeps, unchanged: the kernel, the
# bootstrap and boot-init (the flasher writes those to the eMMC slots), and
# from its rootfs /opt/ohc (the daemons, static), /lib/modules, /lib/firmware,
# /boot (the full kernel S00kexec hands off to) and /etc (no-clobber: openHC's
# init scripts and config, where Debian has nothing of the same name). A newer
# openHC therefore lands here by bumping the submodule; only a new compiled
# userspace program in openHC needs its Debian package added to `packages`.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(dirname "$HERE")
BUNDLE=$1
OUT=$(realpath -m "$2")
shift 2
LAYERS=()
for l in "$@"; do LAYERS+=("$(realpath "$l")"); done
SUITE=${SUITE:-trixie}
MIRROR=${MIRROR:-http://deb.debian.org/debian}
W=$(mktemp -d /tmp/ohc-debian.XXXXXX)
R=$W/rootfs
trap 'umount -R "$R/proc" "$R/sys" "$R/dev" 2>/dev/null || true' EXIT

echo ">> openHC bundle: $BUNDLE"
mkdir -p "$W/in"
if [ -d "$BUNDLE" ]; then cp -a "$BUNDLE/." "$W/in/"; else unzip -q "$BUNDLE" -d "$W/in"; fi
f=$(find "$W/in" \( -name 'rootfs.ext2*' -o -name rootfs.tar \) | head -1)
[ -n "$f" ] || { echo "not an openHC bundle: no rootfs.ext2 or rootfs.tar" >&2; exit 1; }
IN=$(dirname "$f")
# The EA bundles carry openHC's root as rootfs.ext2; the HC-800's (a RAM root,
# no ext2) as rootfs.tar.
if [ -f "$IN/rootfs.ext2" ] || [ -f "$IN/rootfs.ext2.gz" ]; then
    SRC=ext2
    [ -f "$IN/rootfs.ext2" ] || gunzip "$IN/rootfs.ext2.gz"
    need="bzImage boot-init.cpio.gz rootfs.ext2"
else
    SRC=tar
    need="bzImage openhc-initrd.gz rootfs.tar"
fi
for f in $need; do
    [ -f "$IN/$f" ] || { echo "not an openHC bundle: no $f" >&2; exit 1; }
done

# pull <dest> <dir>...: openHC's root's <dir>s into <dest>/<dir>.
pull() {
    dest=$1; shift
    for d in "$@"; do
        mkdir -p "$dest/$(dirname "$d")"
        if [ "$SRC" = ext2 ]; then
            debugfs -R "rdump /$d $dest/$(dirname "$d")" "$IN/rootfs.ext2" 2>/dev/null || true
        else
            tar -xf "$IN/rootfs.tar" -C "$dest" "./$d" 2>/dev/null || true
        fi
    done
}

echo ">> what the image takes from openHC's rootfs"
O=$W/openhc
pull "$O" opt/ohc lib/modules lib/firmware boot etc usr/share/udhcpc usr/bin usr/sbin bin sbin
[ -x "$O/opt/ohc/bin/iod" ] || { echo "openHC rootfs has no /opt/ohc/bin/iod" >&2; exit 1; }
cat "$O/etc/openhc-release"
BOARD=$(sed -n 's/^board=//p' "$O/etc/openhc-release")

echo ">> Debian $SUITE"
pkgs=$(cat "$HERE/packages" $(for l in "${LAYERS[@]}"; do [ -f "$l/packages" ] && echo "$l/packages"; done) \
    | grep -v '^#' | tr -s ' \n' ',' | sed 's/^,//; s/,$//')
mmdebstrap --variant=minbase --include="$pkgs" \
    --aptopt='APT::Install-Recommends "false"' \
    --dpkgopt='path-exclude=/usr/share/doc/*' --dpkgopt='path-include=/usr/share/doc/*/copyright' \
    --dpkgopt='path-exclude=/usr/share/man/*' --dpkgopt='path-exclude=/usr/share/locale/*' \
    "$SUITE" "$R" "$MIRROR"

echo ">> openHC into it"
cp -a "$O/opt/." "$R/opt/"
# (The HC-800's kernel has no modules, and nothing to kexec in /boot.)
for d in modules firmware; do
    if [ -d "$O/lib/$d" ]; then cp -a "$O/lib/$d" "$R/usr/lib/"; fi
done
if [ -d "$O/boot" ]; then cp -a "$O/boot/." "$R/boot/"; fi
[ -d "$O/usr/share/udhcpc" ] && cp -a "$O/usr/share/udhcpc" "$R/usr/share/"
# The on-screen web view: openHC's webview needs WPE WebKit's WPE Platform API
# and Mesa's sgx driver, which Debian doesn't have, so it runs from openHC's own
# root (usr/bin/webview in the overlay chroots into it), minus what it never uses.
D=$R/usr/lib/openhc/display
mkdir -p "$D"
pull "$D" bin sbin lib usr etc
ln -sfn lib "$D/lib64"
rm -rf "$D/lib/modules" "$D/lib/firmware" "$D/usr/bin/node" "$D/usr/lib/node_modules" \
    "$D/usr/bin/librespot" "$D/usr/bin/mpd" "$D/usr/share/zwave-js-config" "$D/usr/include"
find "$D" -name '*.a' -delete
mkdir -p "$D/dev" "$D/proc" "$D/sys" "$D/run" "$D/tmp" "$D/var"
rm -f "$D/etc/resolv.conf"; : > "$D/etc/resolv.conf"
if [ -x "$D/usr/bin/webview" ]; then echo "   display root: $(du -sm "$D" | cut -f1) MB"
else rm -rf "$D"; echo "   no webview in openHC's root: no on-screen view"; fi
# Debian's busybox udhcpc runs /etc/udhcpc/default.script (Buildroot's:
# /usr/share/udhcpc/): without it a lease "succeeds" and sets no address.
mkdir -p "$R/etc/udhcpc"
ln -sf /usr/share/udhcpc/default.script "$R/etc/udhcpc/default.script"
# openHC's own shell tools (ohc-udev-name for the udev rules, ...): every script
# in its bin dirs that Debian has no file of. Its ELF binaries are Buildroot
# glibc builds and can't run here; their Debian packages are in `packages`.
for d in usr/bin usr/sbin bin sbin; do
    [ -d "$O/$d" ] || continue
    for f in "$O/$d"/*; do
        [ -f "$f" ] && [ ! -L "$f" ] && [ "$(head -c2 "$f")" = '#!' ] || continue
        t="$R/$d/${f##*/}"
        [ -e "$t" ] || [ -L "$t" ] || { cp -a "$f" "$t"; echo "   openHC script: /$d/${f##*/}"; }
    done
done
# No-clobber: Debian's files win where both exist (passwd, os-release, ...);
# everything only openHC has (init.d/S*, asound.conf, openhc/, udev rules,
# openhc-release, mosquitto and avahi config) comes across.
cp -an "$O/etc/." "$R/etc/"
# ...except these, which openHC must own.
for f in asound.conf mosquitto/mosquitto.conf openhc-release; do
    [ -e "$O/etc/$f" ] && cp -a "$O/etc/$f" "$R/etc/$f"
done
# Buildroot's inittab/fstab mean nothing to systemd; this is the root.
rm -f "$R/etc/inittab"
printf '/dev/mmcblk0p1 / ext4 rw,noatime 0 1\n' > "$R/etc/fstab"   # the HC-800's overlay replaces it
variant="debian-$SUITE"
for l in "${LAYERS[@]}"; do [ -f "$l/name" ] && variant="$variant $(cat "$l/name")"; done
printf 'variant=%s\n' "$variant" >> "$R/etc/openhc-release"
# This image's own version: openHC's updated compares it with this repo's releases.
if [ -n "${IMAGE_VERSION:-}" ]; then printf 'image_version=%s\n' "$IMAGE_VERSION" >> "$R/etc/openhc-release"; fi

echo ">> this repo's overlay"
cp -a "$HERE/overlay/." "$R/"
# A board's own (debian/<board>/overlay): the HC-800's fstab and root growing.
if [ -d "$HERE/$BOARD/overlay" ]; then cp -a "$HERE/$BOARD/overlay/." "$R/"; fi
[ -d "$D" ] || rm -f "$R/usr/bin/webview"

for l in "${LAYERS[@]}"; do
    echo ">> layer $l"
    [ -d "$l/overlay" ] && cp -a "$l/overlay/." "$R/"
    [ -f "$l/hook.sh" ] && R="$R" O="$O" LAYER="$l" bash "$l/hook.sh"
done

echo ">> AirPlay 2 sources"
SPS_VERSION=${SPS_VERSION:-5.6.3} NQPTP_VERSION=${NQPTP_VERSION:-1.2.9}
mkdir -p "$R/tmp/src"
curl -fsSL "https://github.com/mikebrady/shairport-sync/archive/refs/tags/$SPS_VERSION.tar.gz" | tar xz -C "$R/tmp/src"
curl -fsSL "https://github.com/mikebrady/nqptp/archive/refs/tags/$NQPTP_VERSION.tar.gz" | tar xz -C "$R/tmp/src"

# openHC's librespot (Spotify Connect endpoints): the EA boards' is a dynamic
# glibc binary from Buildroot, kept if Debian's glibc has every symbol version
# it needs. The HC-800's userspace is musl, so its librespot is built here from
# openHC's pinned version and patch, against Debian's alsa-lib.
LIBRESPOT_SRC=
if [ -f "$O/usr/bin/librespot" ]; then
    cp "$O/usr/bin/librespot" "$R/tmp/librespot"
    need=$(chroot "$R" objdump -T /tmp/librespot | grep -o 'GLIBC_[0-9.]*' | sort -Vu | tail -1 || true)
    have=$(chroot "$R" getconf GNU_LIBC_VERSION | cut -d" " -f2)
    if [ -z "$need" ]; then
        rm "$R/tmp/librespot"
        LIBRESPOT_SRC=$(sed -n 's/^LIBRESPOT_VERSION *= *//p' "$REPO/openHC/packages/librespot/librespot.mk")
        echo "   librespot is not a glibc binary: building $LIBRESPOT_SRC"
        mkdir -p "$R/tmp/librespot-src"
        curl -fsSL "https://github.com/librespot-org/librespot/archive/refs/tags/$LIBRESPOT_SRC.tar.gz" \
            | tar xz --strip-components=1 -C "$R/tmp/librespot-src"
        cp "$REPO"/openHC/packages/librespot/*.patch "$R/tmp/librespot-src/"
    elif [ "$(printf '%s\n%s\n' "${need#GLIBC_}" "$have" | sort -V | tail -1)" = "$have" ]; then
        mv "$R/tmp/librespot" "$R/usr/bin/librespot"; echo "   librespot kept ($need <= glibc $have)"
    else
        rm "$R/tmp/librespot"
        echo "   librespot left out (needs $need, Debian has glibc $have): Spotify Connect endpoints won't start"
    fi
fi

echo ">> configure in the root"
mount -t proc proc "$R/proc"; mount -t sysfs sys "$R/sys"; mount --bind /dev "$R/dev"
cp "$REPO/openHC/packages/alsa-ohceq/ohceq.c" "$R/tmp/"
# The HC-800's component video tool (S47video), as openHC builds it.
THS=$REPO/openHC/board/hc800/packages/ths8200/ths8200.c
if [ "$BOARD" = hc800 ]; then cp "$THS" "$R/tmp/"; fi
chroot "$R" /bin/sh -eux <<'CHROOT'
if [ -f /tmp/ths8200.c ]; then
    gcc -O2 -Wall -o /usr/bin/ths8200 /tmp/ths8200.c
    rm /tmp/ths8200.c
    systemctl enable openhc-growroot.service
fi
# openHC's ALSA tone plugin (asound.conf's coax/HDMI chains), against Debian's alsa-lib
mkdir -p /usr/lib/x86_64-linux-gnu/alsa-lib
gcc -O2 -shared -fPIC -DPIC -Wall -o /usr/lib/x86_64-linux-gnu/alsa-lib/libasound_module_pcm_ohceq.so /tmp/ohceq.c -lasound -lm
rm /tmp/ohceq.c
# librespot from source (only when openHC's binary is not glibc; see above).
# Features as openHC's librespot.mk: ALSA only, built-in mDNS, rustls.
if [ -d /tmp/librespot-src ]; then
    apt-get update -q && apt-get install -y -q --no-install-recommends cargo rustc
    cd /tmp/librespot-src
    for p in *.patch; do patch -p1 < "$p"; done
    CARGO_HOME=/tmp/cargo cargo build -q --release --locked --no-default-features \
        --features alsa-backend,with-libmdns,rustls-tls-webpki-roots
    install -m 755 target/release/librespot /usr/bin/librespot
    cd / && rm -rf /tmp/librespot-src /tmp/cargo
    apt-get purge -y -q --autoremove cargo rustc
    librespot --version
fi
# AirPlay 2 for openHC's AirPlay endpoints, configured as openHC's Buildroot does
cd /tmp/src/nqptp-*
autoreconf -fi >/dev/null && ./configure -q --prefix=/usr && make -s -j"$(nproc)" && make -s install
cd /tmp/src/shairport-sync-*
autoreconf -fi >/dev/null
./configure -q --prefix=/usr --sysconfdir=/etc --with-alsa --with-metadata --with-pipe --with-stdout \
    --with-avahi --with-libdaemon --with-ssl=openssl --with-airplay-2 --with-ffmpeg \
    --with-dbus-interface --with-mpris-interface --with-soxr
make -s -j"$(nproc)" && make -s install
cd / && rm -rf /tmp/src
shairport-sync -V
# busybox applets openHC's scripts use that Debian lacks (udhcpc, logread, devmem...)
mkdir -p /usr/lib/openhc/busybox
busybox --install -s /usr/lib/openhc/busybox
# PID 1: S00kexec first, then systemd (usr/sbin/init.openhc)
dpkg-divert --local --rename --divert /usr/sbin/init.systemd --add /usr/sbin/init
ln -sf init.openhc /usr/sbin/init
# openHC's scripts start these themselves
systemctl mask mosquitto.service avahi-daemon.service avahi-daemon.socket dnsmasq.service \
    hostapd.service squeezelite.service ksmbd.service wpa_supplicant.service
systemctl enable openhc.service ssh.service systemd-timesyncd.service
echo root:openhc | chpasswd
echo openhc > /etc/hostname
rm -f /etc/resolv.conf && touch /etc/resolv.conf
# kexec-tools must not take over reboots
rm -f /etc/default/kexec
apt-get clean; rm -rf /var/lib/apt/lists/* /var/cache/* /var/log/*.log
CHROOT
umount -R "$R/proc" "$R/sys" "$R/dev"

mb=$(( $(du -sm "$R" | cut -f1) * 5 / 4 + 256 ))
if [ "$BOARD" = hc800 ]; then
    echo ">> HC-800: loader initramfs and root image"
    # The loader: Debian's static busybox, debian/hc800/init, and what the
    # kernel's built-in drivers load before the root is up (the HDA codec
    # hints). openHC's ACPI tables go in front, as in its own initrd.
    L=$W/loader
    mkdir -p "$L/bin" "$L/dev" "$L/proc" "$L/sys" "$L/host" "$L/root" "$L/lib/firmware"
    (cd "$W" && apt-get download -q busybox-static >/dev/null)
    dpkg-deb -x "$W"/busybox-static_*.deb "$W/bbs"
    cp "$(find "$W/bbs" -type f -name busybox | head -1)" "$L/bin/busybox"
    for a in sh mount umount switch_root findfs gunzip mv rm mkdir sleep sync reboot; do
        "$L/bin/busybox" --list | grep -qx "$a" || { echo "busybox-static has no $a" >&2; exit 1; }
        ln -s busybox "$L/bin/$a"
    done
    install -m 755 "$HERE/hc800/init" "$L/init"
    if [ -f "$O/lib/firmware/hda-hc800.fw" ]; then cp "$O/lib/firmware/hda-hc800.fw" "$L/lib/firmware/"; fi
    mknod -m 600 "$L/dev/console" c 5 1
    # Its own name, not openHC's openhc-initrd.gz: a flasher that doesn't know
    # this image must refuse it rather than install the loader without a root.
    # A flasher that does writes it to sda3 as openhc-initrd.gz.
    rm -f "$IN/openhc-initrd.gz"
    { [ ! -f "$IN/acpi-tables.cpio" ] || cat "$IN/acpi-tables.cpio"
      (cd "$L" && find . | cpio -o -H newc -R 0:0 --quiet | gzip -9); } > "$IN/openhc-hc800-loader.gz"
    echo "   loader: $(wc -c < "$IN/openhc-hc800-loader.gz") bytes"
    # The root, gzipped: the flasher puts it on the stock root partition as
    # /openhc-root.ext4.gz, and the loader unpacks it at the next boot. The
    # box grows it into the partition (growroot).
    rm -f "$IN"/rootfs.cpio "$IN"/rootfs.cpio.gz "$IN"/rootfs.tar
    mke2fs -q -t ext4 -L openhc -d "$R" "$W/root.ext4" "${mb}M"
    gzip -c "$W/root.ext4" > "$IN/openhc-hc800-rootfs.ext4.gz"
    rm -f "$W/root.ext4"
    echo "   root: ${mb} MB, $(( $(wc -c < "$IN/openhc-hc800-rootfs.ext4.gz") / 1048576 )) MB gzipped"
else
    echo ">> rootfs.ext2"
    # openHC's other p1 roots are Buildroot's: drop them so nothing installs one
    # instead of this (rootfs.ext2.gz is the flasher's self-install, staged in a
    # 16 MiB gap this root can't fit). rootfs.cpio.gz stays: the RAM netboot.
    rm -f "$IN"/rootfs.ext2 "$IN"/rootfs.ext2.gz "$IN"/rootfs.ext4 "$IN"/rootfs.cpio "$IN"/rootfs.tar
    mke2fs -q -t ext4 -L openhc -d "$R" "$IN/rootfs.ext2" "${mb}M"
    echo "   ${mb} MB (the box grows it to the whole partition on first boot)"
fi

echo ">> $OUT"
mkdir -p "$(dirname "$OUT")"
rm -f "$OUT"
(cd "$IN" && zip -q -r "$OUT" .)
ls -la "$OUT"
