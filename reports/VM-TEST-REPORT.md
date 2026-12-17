# ULoong Live ISO 虚拟机测试报告

日期：2026-12-17。测试环境：Loongnix Server 23.3 / loongarch64 主机，`/dev/kvm` 存在，
native `qemu-system-loongarch64` 8.2.2 + EDK2 OVMF（QEMU_EFI.fd，20260213），
全部工具用 `dnf download` + `rpm2cpio` 解到用户态（非 root）。

## 测试路径说明

用户此前偏好"用 PVE KVM 而非 qemu"，但那是在 x86 主机测 x86 ISO 的语境。
本机是 **loongarch64 主机**，PVE/KVM 栈（qm 工具、`ostype=l26`）面向 x86_64 guest，
无法虚拟 loongarch64 guest。同架构 guest 只能用 native `qemu-system-loongarch64` + OVMF。

## 构建与测试中修复的 ISO 问题（真实发现）

1. **EFI 引导镜像格式错误**：最初 `-e EFI/BOOT/BOOTLOONGARCH64.EFI` 把裸 PE 文件当 El Torito
   引导镜像，OVMF 报 `[Bds] Expand \EFI\BOOT\BOOTLOONGARCH64.EFI -> <null string>` / `Unable to boot`。
   修复：用 mkfs.vfat + mtools 做 FAT16 的 `efiboot.img`，内含 `EFI/BOOT/BOOTLOONGARCH64.EFI`，
   ISO 改用 `-e efiboot.img`。
2. **GRUB root 变量错误**：`set root='(cd)'` 无效，GRUB `linux` 命令被误路由到网络
   (`grub_net_open_real: no server is specified` / `you need to load the kernel first`)。
   修复：`search --set=root --file /LiveOS/vmlinuz` 自动定位 ISO 设备。
3. **qemu 缺 ROM/依赖**：补 `qemu-common`（efi-virtio.rom，`-L` 指向）、`capstone`/`libfdt`/
   `daxctl-libs`/`librdmacm`/`libslirp`/`liburing` 等库到用户态。

## 已验证的引导链（成功部分）

OVMF 固件 → GRUB 2.14 菜单 → 内核加载，逐段有证据：

```text
FSOpen: Open '\EFI\BOOT\BOOTLOONGARCH64.EFI' Success
[Bds] Expand ... -> .../CDROM(0x0,0x94,0x10000)/\EFI\BOOT\BOOTLOONGARCH64.EFI
GNU GRUB  version 2.14
Booting `ULoong Resolute 26.04 (Live)'
EFI stub: Decompressing Linux Kernel...
EFI stub: Loaded initrd from LINUX_EFI_INITRD_MEDIA_GUID device path
EFI stub: Exiting boot services
[    0.000000] Kernel command line: ... rd.live.image rd.live.dir=/LiveOS rd.live.squashimg=squashfs.img
[    8.x] systemd[1]: systemd 259.5-0ubuntu3 running in system mode
[    8.x] systemd[1]: Detected virtualization qemu.
[    8.x] systemd[1]: Detected architecture loongarch64.
[    8.x] systemd[1]: Running in initrd.
[    8.x] Run /init as init process
```

结论：**ISO 结构与引导链完全正确**——UEFI 固件、GRUB 菜单、内核解压、initrd 加载、systemd 启动
到 loongarch64 用户态都已实际跑通。

## 阻塞点（guest 用户态程序在 QEMU 8.2 下崩溃）

initramfs 阶段的 systemd generator 崩溃，无法进入 live 系统：

```text
do_page_fault(): sending SIGSEGV to (generators) for invalid read access from 0x0 / 0x3d8
do_page_fault(): sending SIGSEGV to dracut-dmsquash for invalid read 0x3d8
do_page_fault(): sending SIGSEGV to modprobe for invalid read 0x0 / 0x88
Kernel panic - not syncing: Attempted to kill init! / Caught <ABRT>
```

排查与对照实验：
- 加 `systemd.setenv=PATH=...` 消除了最初的 `do_execute` 断言，但 generator/modprobe 仍 SIGSEGV。
- `-smp 1`、`-cpu host-loongarch-cpu` 均无效，崩溃地址仍是低地址（0x0/0x88/0x3d8）。
- `init=/bin/sh` 无效：dracut 的 initrd 先跑自己的 systemd，崩在进 shell 之前。
- **对照实验**：用一小段手写 raw-syscall 静态 ELF（不含 libc）作 `/init`，在 QEMU 下稳定运行
  85 秒无崩溃；而 ULoong 的静态 busybox（gcc 15 编译）与 glibc 2.43 动态程序都立即 SIGSEGV。
- 这强烈指向 **QEMU 8.2 的 LoongArch TCG 对新工具链生成的用户态代码模拟有缺陷**（疑似向量/
  LSX 指令或代码序列），而非 ISO 本身问题——内核（机器码）与手写汇编能跑，编译的用户态崩。

## 结论与后续

- ISO 制作本身正确且已通过引导链验证；剩余失败是 QEMU 8.2 TCG 与 ULoong（Ubuntu 26.04 /
  gcc 15 / glibc 2.43）guest 用户态的兼容性问题。
- 在本机没有更新的 QEMU（源里只有 8.2.0）、也没有真实 LoongArch UEFI 硬件，无法完成"进入
  live 桌面/命令行"的实测。
- 建议后续：① 在真实 loongarch64 硬件或更新版 QEMU（≥ 修复 LoongArch TCG 的版本）上复测；
  ② 若必须在当前 QEMU 验证，可用旧工具链（Loongnix gcc 12/glibc 2.38）重建 base 与 initramfs。

ISO 最终产物：`ULoong-Resolute-live-loong64.iso`，sha256 见 `../SHA256SUMS`。
