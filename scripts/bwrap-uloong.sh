#!/usr/bin/env bash
# Run a command inside the ULoong base rootfs via bubblewrap (native loongarch64 kernel,
# no CPU emulation), with isolated /etc /var /run so it doesn't touch the host.
set -euo pipefail
R=/home/username/uloong-chroot/live-rootfs
S=/home/username/iso-build/uloong-sandbox
mkdir -p "$S/etc" "$S/var" "$S/run" "$S/tmp" "$S/home"

PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

exec bwrap \
  --unshare-user --uid 0 --gid 0 \
  --unshare-pid --unshare-ipc --unshare-uts \
  --ro-bind "$R/usr" /usr \
  --ro-bind "$R/bin" /bin \
  --ro-bind "$R/sbin" /sbin \
  --ro-bind "$R/lib" /lib \
  --ro-bind "$R/lib64" /lib64 \
  --bind "$S/etc" /etc \
  --bind "$S/var" /var \
  --tmpfs /run \
  --tmpfs /tmp \
  --dev /dev \
  --proc /proc \
  --bind /home/username/iso-build/uloong-sandbox/test.deb /test.deb \
  --setenv PATH "$PATH" \
  --setenv HOME /root \
  --setenv LANG C.UTF-8 \
  --setenv LC_ALL C.UTF-8 \
  "$@"
