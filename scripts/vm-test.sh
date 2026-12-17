#!/usr/bin/env bash
# Boot the ULoong Live ISO in native qemu-system-loongarch64 with OVMF.
# Headless: serial console to log, VNC :0 for graphical access.
set -e
D="$HOME/iso-build"
Q="$D/qemu-root/usr/bin/qemu-system-loongarch64"
L="$D/qemu-root/usr/lib64:$D/qemu-root/usr/lib"
FW="$D/qemu-root/usr/share/edk2/loongarch64/QEMU_EFI.fd"
VARS="$D/vm-vars.fd"
ISO="$HOME/uloong-iso/ULoong-Resolute-live-loong64.iso"
LOG="$D/vm-boot.log"

# copy a fresh varstore
[ -f "$VARS" ] || cp "$D/qemu-root/usr/share/edk2/loongarch64/QEMU_VARS.fd" "$VARS"

export LD_LIBRARY_PATH="$L"
echo "=== boot $(date) ===" | tee "$LOG"
timeout 120 "$Q" -L qemu-root/usr/share/qemu -M virt -m 2048 -smp 1 \
  -drive if=pflash,format=raw,unit=0,file="$FW",readonly=on \
  -drive if=pflash,format=raw,unit=1,file="$VARS" \
  -cdrom "$ISO" \
  -nographic -serial mon:stdio \
  \
  >>"$LOG" 2>&1 || true
echo "=== exit $(date) ===" | tee -a "$LOG"
echo "=== log tail ==="; tail -40 "$LOG"
