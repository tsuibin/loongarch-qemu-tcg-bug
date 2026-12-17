# QEMU 8.2 LoongArch64 TCG：guest 用户态程序低地址 SIGSEGV

问题报告与复现证据：**QEMU 8.2 的 LoongArch64 TCG 在模拟本机编译的用户态程序时，大量进程在低地址随机 SIGSEGV**。

这不是 ULoong 发行版、Live ISO 或二进制本身的问题——同一批二进制在本机原生 loongarch64 内核下全部正常运行。

## 一句话结论

- QEMU 8.2.2 (`qemu-system-loongarch64`) + EDK2 OVMF 能正确引导 ULoong Live ISO：UEFI → GRUB 2.14 → 内核解压 → initrd 加载 → systemd 启动并识别 `architecture loongarch64`。
- 但 initramfs 里**所有编译出来的用户态程序**（`dracut-dmsquash`、`systemd generators`、`modprobe`）随即低地址 SIGSEGV，无法进入 live 系统。
- 对照实验：**不含 libc 的手写 syscall 静态 ELF 稳定运行 85 秒无崩溃**；而静态链接的 busybox（gcc 15 编译）和 glibc 2.43 动态程序都立即崩。
- 用 bubblewrap 把同一批二进制放到**本机原生 loongarch64 内核**下跑，全部正常（dpkg/apt/systemd/bash/python/openssl/动态链接/多线程）。

→ 指向 **QEMU 8.2 TCG 对新工具链生成的用户态代码模拟有缺陷**（疑似向量/LSX 指令或特定代码序列），非 guest 内容问题。

## 环境

- 主机：Loongnix Server 23.3 / loongarch64 / 内核 6.6.52（`/dev/kvm` 存在，但 PVE/KVM 栈面向 x86 guest，无法虚拟 loongarch64 guest，故用原生 qemu-system-loongarch64）。
- QEMU：`qemu-system-loongarch64` 8.2.2（Loongnix 源 `2:8.2.0-38.lns23`，含 `qemu-common` 的 efi-virtio.rom）。
- 固件：EDK2 OVMF `QEMU_EFI.fd`（edk2-loongarch64 20260213）。
- Guest：ULoong Resolute 26.04（Ubuntu 26.04 LTS 的 loongarch64 移植，gcc 15 / glibc 2.43 / systemd 259.5）。
- 全部工具用 `dnf download` + `rpm2cpio` 解到用户态，非 root 运行。

## 关键证据

### 1. 引导链成功（QEMU 正常部分）

```text
FSOpen: Open '\EFI\BOOT\BOOTLOONGARCH64.EFI' Success
GNU GRUB  version 2.14
Booting `ULoong Resolute 26.04 (Live)'
EFI stub: Decompressing Linux Kernel...
EFI stub: Loaded initrd from LINUX_EFI_INITRD_MEDIA_GUID device path
EFI stub: Exiting boot services
[    7.x] systemd[1]: Detected virtualization qemu.
[    7.x] systemd[1]: Detected architecture loongarch64.
[    7.x] systemd[1]: Running in initrd.
[    6.7] Run /init as init process
```

### 2. QEMU TCG 崩溃（guest 用户态随机地址 SIGSEGV）

```text
[7.76] do_page_fault(): sending SIGSEGV to dracut-dmsquash for invalid read access from 0x7ffff2d01b8c
[7.77] do_page_fault(): sending SIGSEGV to (generators) for invalid read access from 0x0
[9.49] do_page_fault(): sending SIGSEGV to modprobe for invalid read access from 0x2
[9.72] systemd[1]: Caught <BUS>.
```

完整日志见 [`evidence/vm-boot.log`](evidence/vm-boot.log)。

### 3. 对照实验：手写汇编 vs 编译二进制

把 `/init` 换成一段**手写 raw-syscall 静态 ELF**（[`scripts/mini-static-init.s`](scripts/mini-static-init.s)，不含 libc）：

```asm
_start:
    li.w $t0, 64          /* write syscall */
    li.w $a0, 1
    la.local $a1, msg
    li.w $a2, 20
    syscall 0
loop: b loop
```

结果：稳定运行 85 秒无崩；而 gcc 15 编译的静态 busybox、glibc 2.43 动态程序立即 SIGSEGV。
→ 崩不崩与"静态/动态""有无 libc"无关，与"是不是新工具链编译的代码"相关。

### 4. 跨平台确证：原生内核下全部正常

用 bubblewrap（[`scripts/bwrap-uloong.sh`](scripts/bwrap-uloong.sh)）把同一批二进制放到本机原生内核下：

```text
dpkg 1.23.7 / apt 3.2.0 / systemd 259.5 / bash 5.3.9 / python 3.14.4 / OpenSSL 3.5.5 全部正常
动态链接 ldd 正常；python threading / ssl 正常；dpkg -i 本地 deb 正确进入解包阶段
```

完整报告见 [`reports/CONTAINER-TEST-REPORT.md`](reports/CONTAINER-TEST-REPORT.md) 与
[`reports/VM-TEST-REPORT.md`](reports/VM-TEST-REPORT.md)。

## 排除项

- 不是 ISO 结构问题：修复了早期两个真实 bug（EFI 引导镜像必须是 FAT、GRUB root 用 `search --file`）后，引导链完整走通。
- 不是 rootfs 损坏：容器下 dpkg/apt/systemd/python 全部可用。
- 不是 SMP 或 CPU 模型：`-smp 1`、`-cpu host-loongarch-cpu` 均无效。
- 不是 PATH：`systemd.setenv=PATH=...` 消除了最初断言但 SIGSEGV 仍在。
- 不是 `init=` 覆盖问题：dracut initrd 先跑自身 systemd，崩在进 shell 之前。

## 归因假设

QEMU 8.2 的 LoongArch TCG 后端对新版 GCC（gcc 15，默认可能启用 LSX/向量或特定优化代码序列）生成的
用户态代码翻译有缺陷。内核（按基础 loongarch64 ISA 编译）与手写基础 ISA 汇编能正确执行，编译的
现代用户态代码触发错误翻译。本机源仅有 qemu 8.2，无更新版可立即验证。

## 复现脚本

- [`scripts/vm-test.sh`](scripts/vm-test.sh) — 用 QEMU + OVMF 引导 ISO 并抓串口日志。
- [`scripts/bwrap-uloong.sh`](scripts/bwrap-uloong.sh) — 用 bwrap 在本机内核下跑同一批二进制（对照）。
- [`scripts/mini-static-init.s`](scripts/mini-static-init.s) — 手写 syscall ELF 对照实验。

## 后续建议

1. 用修复了 LoongArch TCG 的更新版 QEMU 复测。
2. 或在真实 loongarch64 UEFI 硬件上验证 Live ISO。
3. 若必须在 QEMU 8.2 验证，用旧工具链（Loongnix gcc 12 / glibc 2.38）重建 base 与 initramfs。

## 关联

- Live ISO 与测试报告：`https://github.com/tsuibin/ULoong-live-iso`
- 知识库条目：`https://github.com/tsuibin/loongarch-kb`（`case/run/qemu-tcg-loongarch-userspace-sigsegv`）
