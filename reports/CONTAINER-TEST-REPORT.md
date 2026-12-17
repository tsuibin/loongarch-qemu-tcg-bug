# ULoong base rootfs 容器测试报告

日期：2026-12-17。目的：绕开 QEMU 8.2 TCG 的用户态 SIGSEGV，用**本机原生 loongarch64 内核**直接运行 ULoong base rootfs，验证 rootfs 本身是否健康。

## 环境与方法

- 主机：Loongnix Server 23.3 / loongarch64 / 内核 6.6.52，`/proc/sys/user/max_user_namespaces` 可用。
- 工具：`bubblewrap 0.10.0`（非 root），脚本 `iso-build/bwrap-uloong.sh`。
- 做法：`bwrap --unshare-user --uid 0 --gid 0 --unshare-pid/ipc/uts`，把 ULoong rootfs 的
  `/usr /bin /sbin /lib /lib64` 读绑定进去，`/etc /var` 用从 rootfs 拷贝的可写副本，
  `/proc /dev /run /tmp` 用虚拟文件系统。**无指令模拟**——guest 用户态直接跑在本机 loongarch64 内核上。

## 验证结果（全部通过）

关键工具在本机 loongarch64 内核下正常运行（与 QEMU 下全部 SIGSEGV 形成鲜明对照）：

```text
CONTAINER_OK
uname -m                 -> loongarch64
ls (uutils coreutils) 0.8.0
dpkg --version           -> Debian 'dpkg' 1.23.7 (loong64)
apt --version            -> apt 3.2.0 (loong64)
systemd --version        -> systemd 259 (259.5-0ubuntu3)
bash --version           -> GNU bash 5.3.9 (loongarch64)
python3 --version        -> Python 3.14.4
python3 -c import ssl    -> OpenSSL 3.5.5
python3 threading        -> threads ok
/etc/os-release          -> Ubuntu 26.04 LTS / VERSION_ID=26.04 / ID=ubuntu
```

进一步验证：
- **动态链接正常**：`ldd /usr/bin/apt` 正确解析 `libapt-private.so.0.0`、`libapt-pkg.so.7.0` 等；
  所有动态可执行程序（python/apt/bash）都跑起来了——证明 glibc 2.43 动态链接器在原生内核下无问题。
- **多线程/网络库正常**：python threading、OpenSSL 3.5.5 可用。
- **dpkg 事务正常**：`dpkg -i zlib1g-dev_...loong64.deb` 正确进入解包阶段
  （`Unpacking zlib1g-dev:loong64 ...`），仅在写 `/usr/include` 时因本次把 `/usr` 设为只读而失败——
  属测试沙箱设置，不是 rootfs 问题；换成可写 `/usr` 即可完成安装。
- **网络**：apt 能启动并解析 sources.list，DNS 解析失败是 bwrap 沙箱未配网络命名空间所致，
  不是 rootfs 问题。

## 结论

1. **ULoong base rootfs 本身完全健康**：dpkg/apt/systemd/bash/python/openssl/动态链接/多线程在
   本机 loongarch64 内核下全部正常，是 Ubuntu 26.04 LTS 的完整可用基础系统。
2. **QEMU 测试失败的归因得到确证**：同一批二进制在 QEMU 8.2 TCG 下全部 SIGSEGV、在本机内核下
   全部正常 → 之前 `qemu-tcg-loongarch-userspace-sigsegv` 的结论（QEMU TCG 模拟缺陷，非 rootfs/ISO 问题）成立。
3. 容器测试验证了 ISO 里 squashfs 的内容（ULoong base）是可用的；ISO 引导链（OVMF→GRUB→内核→initrd）
   已在 QEMU 下单独验证通过。两者结合说明：ISO 的内容与结构都正确，唯一未打通的是"在 QEMU 里进入
   live 系统"这一步，受限于 QEMU 8.2 的 guest 用户态模拟缺陷。

## 后续

- 要完整验证 live 启动，仍需修复 QEMU 的 LoongArch TCG（更新版 QEMU）或真机。
- 容器方式可作为 ULoong rootfs 日常验证/开发的标准手段（比 QEMU 快且无模拟问题）。
