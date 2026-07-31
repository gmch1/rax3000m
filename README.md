# CMCC RAX3000M NAND（DDR4）刷入官方 OpenWrt 25.12.5

这是一份经过实机验证的 CMCC RAX3000M NAND 版刷机记录，覆盖第三方 U-Boot/旧版 ImmortalWrt 迁移到官方 OpenWrt 25.12.5、macOS TFTP 恢复、UBI 重建，以及首次启动后的 LAN、中文 LuCI、原生 IPv6-PD 和防火墙配置。

## 所需设备

- CMCC RAX3000M NAND（DDR4）路由器；
- 一台 Mac；
- 一个 macOS 可识别的 USB 有线网卡；Mac 自带 RJ45 时可直接使用；
- 一根正常的网线，用于 Mac 与路由器 LAN 口直连；
- 稳定电源，写入 BL2/FIP 和重建 UBI 时不能断电；
- 可用的 Wi-Fi 或手机热点，仅用于 Mac 下载依赖和保持互联网连接；刷机本身不依赖外网；
- 建议准备 3.3V TTL 串口模块，Bootloader 异常时用于读取启动日志。

Mac 在刷机时使用两条独立链路：Wi-Fi/手机热点负责上网，USB 有线网卡只连接 RAX3000M。USB 网卡不设置网关和 DNS，避免抢走 Mac 的默认路由。

## 适用范围

本文只适用于：

- 型号：CMCC RAX3000M（不是 RAX3000Me）；
- 存储：128 MiB SPI-NAND（不是 eMMC）；
- 内存：DDR4 原版 RAX3000M；
- 分区中存在 `BL2`、`FIP`、`Factory`、`u-boot-env` 和 `ubi`；
- 目标：官方 OpenWrt 25.12.5，target 为 `mediatek/filogic`；
- 刷机电脑：macOS。

本次实机起点是 ImmortalWrt 21.02-SNAPSHOT、Linux 5.4.284 和带 Web failsafe 的第三方 U-Boot 2023.07。若你的起点不同，尤其是原厂 Bootloader，请先查阅 OpenWrt 设备页，不要照搬第 6、7 节。

## 风险提示

1. 写入 BL2 或 FIP 时断电可能导致设备无法启动，需要 3.3V TTL 串口甚至编程器恢复。
2. 必须使用文件名含 `nand-ddr4` 的 BL2/FIP，DDR3、eMMC、RAX3000Me 文件均不可混用。
3. 不要在旧 U-Boot 的 **Firmware Update** 页面直接上传新版 `sysupgrade.itb`；旧、新 UBI 布局不同。
4. 不保留旧配置也必须备份 `Factory`。它包含本机 Wi-Fi 校准数据和 MAC 信息。
5. `Factory.bin`、本机 BL2/FIP 备份和完整备份包都属于单机敏感数据，不能分享；仓库中的 BL2/FIP 是 OpenWrt 官方通用文件，不是设备备份。
6. 分区名、设备型号或校验值有一项不符就停止，不要使用 `sysupgrade -F`。

推荐顺序：

> 识别型号 → 下载并校验 → 备份 → 验证 TFTP → BL2 → FIP → initramfs → 重建 UBI → sysupgrade → 验证

## 1. 固件文件和版本选择

仓库的 [`firmware/`](firmware/) 已包含本次实机验证通过的四个 OpenWrt 25.12.5 官方文件，无需再次下载。

官方目录：

<https://downloads.openwrt.org/releases/25.12.5/targets/mediatek/filogic/>

需要四个文件：

| 用途 | 文件名 |
| --- | --- |
| BL2 / Preloader | [`openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-nand-ddr4-preloader.bin`](firmware/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-nand-ddr4-preloader.bin) |
| FIP / 官方 U-Boot | [`openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-nand-ddr4-bl31-uboot.fip`](firmware/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-nand-ddr4-bl31-uboot.fip) |
| TFTP 临时恢复系统 | [`openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-initramfs-recovery.itb`](firmware/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-initramfs-recovery.itb) |
| 正式系统 | [`openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-squashfs-sysupgrade.itb`](firmware/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-squashfs-sysupgrade.itb) |

### 使用更新版本

OpenWrt 发布支持 RAX3000M 的新稳定版后，可以换用新版本，但要遵守以下规则：

1. 首次从旧 Bootloader 迁移时，BL2、FIP、initramfs 和 sysupgrade 应来自同一个官方版本；
2. 文件名必须是 `cmcc_rax3000m`，BL2/FIP 必须是 `nand-ddr4`，不能使用 DDR3、eMMC 或 RAX3000Me 文件；
3. 从新版本官方 `sha256sums` 重新校验，不能沿用本文的 25.12.5 校验值；
4. 新版本若更改了分区布局或安装说明，以 OpenWrt 设备页和 release notes 为准；
5. 已经运行官方 OpenWrt 和官方 U-Boot 后，日常升级通常只需要新的 `squashfs-sysupgrade.itb`，不要每次升级都重刷 BL2/FIP。

以下命令仅用于重新下载本文已验证的 25.12.5 文件：

```sh
BASE_URL='https://downloads.openwrt.org/releases/25.12.5/targets/mediatek/filogic'
mkdir -p firmware

curl -fL "$BASE_URL/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-nand-ddr4-preloader.bin" \
  -o firmware/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-nand-ddr4-preloader.bin
curl -fL "$BASE_URL/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-nand-ddr4-bl31-uboot.fip" \
  -o firmware/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-nand-ddr4-bl31-uboot.fip
curl -fL "$BASE_URL/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-initramfs-recovery.itb" \
  -o firmware/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-initramfs-recovery.itb
curl -fL "$BASE_URL/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-squashfs-sysupgrade.itb" \
  -o firmware/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-squashfs-sysupgrade.itb
```

校验：

```sh
shasum -a 256 -c SHA256SUMS
```

四行都必须显示 `OK`。校验值来自 OpenWrt 官方 `sha256sums`：

```text
f7f11888072a44377296f7097b2d16be921f299393805bfa8f0b9f80bd822fb2  firmware/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-nand-ddr4-preloader.bin
600544c36af4336c227beba97d21d51f761a4f72d960bb199430d1e9fe7e1974  firmware/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-nand-ddr4-bl31-uboot.fip
904c75334ac49ae190cf8e3d6c168e62c801d7966ac8005696cc2830ad8a8c4f  firmware/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-initramfs-recovery.itb
cd194d6ed64f1fa60d1315e9eafa156138c4c58b76817fb22370af26c4946b21  firmware/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-squashfs-sysupgrade.itb
```

## 2. 刷机电脑的有线网络

刷机电脑通过网线直连 RAX3000M 的 LAN 口，不能插 WAN/Internet 口。Wi-Fi/手机热点可继续负责电脑上网，有线网卡不要配置默认网关和 DNS。

先找出 USB 网卡接口名：

```sh
networksetup -listallhardwareports
```

下文以 `en6` 为例，请按实际接口替换：

```sh
USB_IF=en6
sudo ifconfig "$USB_IF" inet 192.168.31.254 netmask 255.255.255.0
sudo ifconfig "$USB_IF" inet 192.168.1.254 netmask 255.255.255.0 alias
ifconfig "$USB_IF"
```

应同时看到 `192.168.31.254/24` 和 `192.168.1.254/24`。其中：

- 旧系统可能使用 `192.168.31.1`；
- 官方 U-Boot、initramfs 和全新 OpenWrt 默认使用 `192.168.1.1`；
- 官方 U-Boot 从 `192.168.1.254` 请求 TFTP 文件。

插入 USB 网卡后若 Mac 上网中断，检查默认路由是否仍走 Wi-Fi：

```sh
route -n get default
```

不要给 USB 网卡设置路由器地址。

## 3. 备份关键分区

在旧系统正常启动时 SSH 登录：

```sh
ssh root@192.168.31.1
cat /proc/mtd
```

必须确认存在 `BL2`、`u-boot-env`、`Factory`、`FIP`、`ubi`。MTD 编号可能随 Bootloader/设备树变化，因此不要从别人的教程硬抄 `/dev/mtd1` 等编号。

使用分区名动态查找并备份：

```sh
. /lib/functions.sh

for part in BL2 u-boot-env Factory FIP; do
  index="$(find_mtd_index "$part")"
  [ -n "$index" ] || { echo "missing partition: $part"; exit 1; }
  dd if="/dev/mtd${index}" of="/tmp/${part}.bin" bs=128k
done

sha256sum /tmp/BL2.bin /tmp/u-boot-env.bin /tmp/Factory.bin /tmp/FIP.bin
```

回到 Mac 下载。`-O` 强制旧 SCP 协议，兼容没有 SFTP server 的 Dropbear：

```sh
mkdir -p backup
scp -O root@192.168.31.1:/tmp/BL2.bin backup/
scp -O root@192.168.31.1:/tmp/u-boot-env.bin backup/
scp -O root@192.168.31.1:/tmp/Factory.bin backup/
scp -O root@192.168.31.1:/tmp/FIP.bin backup/
ls -l backup
shasum -a 256 backup/*
```

本次设备的预期大小：

```text
BL2.bin          1048576 bytes
u-boot-env.bin    524288 bytes
Factory.bin      2097152 bytes
FIP.bin          2097152 bytes
```

将 `backup/` 再离线复制一份，不要把设备备份与通用官方固件混在一起。

## 4. 在 macOS 准备兼容 U-Boot 的 TFTP

本次实测 macOS 内置 `tftpd` 没有正确完成官方 U-Boot 的传输，最终使用 Python `tftpy`，并兼容 U-Boot 提出的 `timeout` option。仓库提供了对应脚本。

先运行准备脚本：

```sh
./scripts/prepare-macos-tftp.sh
```

它会：

1. 检查恢复镜像 SHA256；
2. 创建 `/private/tmp/rax3000m-tftp-venv`；
3. 安装 `tftpy`；
4. 把镜像复制并改名到 `/private/tmp/rax3000m-tftp-root/`。

若默认 PyPI 出现 `SSL: UNEXPECTED_EOF_WHILE_READING`，使用镜像重新安装：

```sh
/private/tmp/rax3000m-tftp-venv/bin/python -m pip install \
  -i https://pypi.tuna.tsinghua.edu.cn/simple \
  --timeout 30 \
  tftpy
```

启动服务器需要绑定 UDP 69 端口，因此会请求一次 `sudo`：

```sh
./scripts/start-macos-tftp.sh
```

保持这个终端窗口运行。另开终端观察日志：

```sh
tail -f /private/tmp/rax3000m-tftpy.log
```

U-Boot 请求的文件名必须精确为：

```text
openwrt-mediatek-filogic-cmcc_rax3000m-initramfs-recovery.itb
```

若 TFTP 没有请求，先停止刷写并检查：

- USB 网卡是否为 `192.168.1.254/24`；
- 网线是否直连 LAN 口；
- macOS 防火墙是否阻止 Python；
- 服务是否确实监听 `192.168.1.254:69/UDP`；
- 文件名是否没有版本号。

## 5. 进入旧 U-Boot Web

1. 保持 TFTP 服务运行；
2. 按当前 Bootloader 的方式进入 Web failsafe；
3. 浏览器访问 <http://192.168.1.1/>；
4. 确认存在独立的 `BL2 UPDATE`、`FIP UPDATE`、`FIRMWARE UPDATE`。

不要使用 `FIRMWARE UPDATE`。

## 6. 更新 BL2

在 **BL2 UPDATE** 中上传：

```text
openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-nand-ddr4-preloader.bin
```

等待上传完成，再执行 Update。写入过程中绝对不能断电。完成并重启后，再次进入旧 U-Boot Web，确认它仍可访问后才继续。

如果 BL2 更新失败或旧 U-Boot 不再出现，停止操作，不要写 FIP。

## 7. 更新 FIP / 官方 U-Boot

在 **FIP UPDATE** 中上传：

```text
openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-nand-ddr4-bl31-uboot.fip
```

等待上传完成，再执行 Update。FIP 写完后旧 Web failsafe 消失是正常现象。官方 U-Boot 会使用：

```text
路由器：192.168.1.1
TFTP 服务器：192.168.1.254
文件：openwrt-mediatek-filogic-cmcc_rax3000m-initramfs-recovery.itb
```

旧 UBI 布局与新布局不同，首次启动可能会初始化 UBI、自动重启，再请求 TFTP。等待 3–5 分钟并观察日志，不要因为第一次无响应就反复断电。

日志出现完整的 RRQ/传输完成后，检测：

```sh
ping 192.168.1.1
```

能 Ping 通后再等约 30 秒：

```sh
ssh-keygen -R 192.168.1.1
ssh root@192.168.1.1
```

initramfs 通常没有初始 root 密码。

## 8. 确认进入 initramfs

```sh
ubus call system board
cat /etc/openwrt_release
cat /proc/mtd
mount
```

必须确认：

- 型号为 `CMCC RAX3000M`；
- 版本为 OpenWrt 25.12.5；
- 根文件系统在 `tmpfs`/initramfs，而不是旧 UBI rootfs；
- `/proc/mtd` 中存在名称为小写 `ubi` 的分区。

若仍显示旧系统，停止操作。

## 9. 上传恢复和正式镜像

在 Mac 的另一个终端执行：

```sh
scp -O firmware/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-initramfs-recovery.itb \
  root@192.168.1.1:/tmp/

scp -O firmware/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-squashfs-sysupgrade.itb \
  root@192.168.1.1:/tmp/
```

在路由器验证：

```sh
sha256sum /tmp/openwrt-25.12.5-*.itb
sysupgrade -T /tmp/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-squashfs-sysupgrade.itb
```

必须看到前述 SHA256 和 `Signature check OK`。

## 10. 重建 UBI

这一步会永久删除旧系统与配置。再次确认当前运行的是 initramfs。

```sh
. /lib/functions.sh
UBI_MTD="$(find_mtd_index ubi)"
echo "ubi is mtd${UBI_MTD}"
cat /proc/mtd
```

`UBI_MTD` 必须是非空数字，对应分区名必须是 `"ubi"`。确认后执行：

```sh
ubidetach -p "/dev/mtd${UBI_MTD}" 2>/dev/null || true
ubiformat -y "/dev/mtd${UBI_MTD}"
ubiattach -p "/dev/mtd${UBI_MTD}"

ubimkvol /dev/ubi0 -n 0 -N ubootenv -s 128KiB
ubimkvol /dev/ubi0 -n 1 -N ubootenv2 -s 128KiB
ubimkvol /dev/ubi0 -n 2 -N recovery -s 20MiB
ubiupdatevol /dev/ubi0_2 \
  /tmp/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-initramfs-recovery.itb

ubinfo -a
sync
```

`ubinfo -a` 至少应显示：

```text
ubootenv
ubootenv2
recovery
```

本次实机 NAND 为 912 个 eraseblock、0 个坏块。其他设备出现少量出厂坏块不一定异常，但 UBI 报错或坏块快速增加时应停止。

## 11. 安装正式 OpenWrt

再次兼容性检查：

```sh
sysupgrade -T /tmp/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-squashfs-sysupgrade.itb
```

正式写入且不保留旧配置：

```sh
sysupgrade -n /tmp/openwrt-25.12.5-mediatek-filogic-cmcc_rax3000m-squashfs-sysupgrade.itb
```

看到以下信息后 SSH 断开属于正常现象：

```text
Signature check OK
upgrade: Commencing upgrade. Closing all shell sessions.
```

客户端随后可能显示 `ubus ... (Connection failed)`。本次实机会继续完成升级并自动启动；此时不要断电，等待 5 分钟，再通过第 12 节验证最终状态。若设备一直不重启，应回到 TFTP recovery 检查，而不是重复刷 BL2/FIP。

## 12. 首次启动验证

默认管理地址：<http://192.168.1.1/>。

```sh
ping 192.168.1.1
ssh-keygen -R 192.168.1.1
ssh root@192.168.1.1
```

验证：

```sh
cat /etc/openwrt_release
uname -a
cat /proc/mtd
ubinfo -a
mount
```

本次成功状态为：

- OpenWrt 25.12.5，target `mediatek/filogic`；
- `/rom` 为只读 squashfs；
- `/overlay` 为 UBIFS；
- UBI 中有 `ubootenv`、`ubootenv2`、`recovery`、`fit`、`rootfs_data`；
- `rootfs_data` 正常挂载；
- 0 个坏物理 eraseblock。

立即设置 root 密码，并按需加入 SSH 公钥：

```sh
passwd
```

## 13. LAN、WAN 和无线

### 修改 LAN 为 192.168.31.1

LuCI：**网络 → 接口 → LAN → 编辑 → IPv4 地址**，填写：

```text
192.168.31.1/24
```

IPv4 gateway 和 broadcast 留空，保存应用后改用 <http://192.168.31.1/>。

CLI 等价命令：

```sh
uci set network.lan.ipaddr='192.168.31.1/24'
uci commit network
/etc/init.d/network restart
```

### 正确接线

刷机结束后，光猫/上级路由器的网线必须插 RAX3000M 的 **WAN/Internet** 口；电脑、交换机、NAS/PVE 插 LAN 口。

如果上级网线误插 LAN，IPv6 RA 会二层穿透到客户端，绕过 OpenWrt 防火墙，而 OpenWrt 自身的 WAN/WAN6 会显示 down。不要把这种状态误认为正常的 IPv6-PD。

正确接线后检查：

```sh
ubus call network.interface.wan status
ubus call network.interface.wan6 status
ip -4 route
ip -6 route
```

本次上级光猫通过 DHCP 提供 IPv4，并通过 DHCPv6-PD 下发 `/64` 到 LAN，无需 IPv6 Relay 或 NAT66。

### 无线

官方 OpenWrt 首次启动默认关闭无线。在 LuCI 的 **网络 → 无线** 中启用 2.4 GHz/5 GHz、设置 SSID 和 WPA2/WPA3 密码。不要恢复旧 ImmortalWrt 的整包配置。

## 14. 中文 LuCI

先确认 WAN 已联网，再安装：

```sh
apk update
apk add luci-i18n-base-zh-cn luci-i18n-firewall-zh-cn
uci set luci.main.lang='zh_cn'
uci commit luci
/etc/init.d/uhttpd restart
```

不要在 WAN 尚未获得默认路由时盲目更换镜像站；`wget ... Operation not permitted` 或 `Network unreachable` 首先应检查 WAN 接线、地址和默认路由。

如果路由器暂时不能联网，可以由 Mac 下载本次验证过的 25.12 分支语言包。软件包版本会滚动更新；下面是 2026-08-01 实测可安装于 OpenWrt 25.12.5 的版本：

```sh
curl -fL \
  'https://downloads.openwrt.org/releases/packages-25.12/aarch64_cortex-a53/luci/luci-i18n-base-zh-cn-26.209.73834~b61f907.apk' \
  -o /tmp/luci-base-zh-cn.apk

curl -fL \
  'https://downloads.openwrt.org/releases/packages-25.12/aarch64_cortex-a53/luci/luci-i18n-firewall-zh-cn-26.209.73834~b61f907.apk' \
  -o /tmp/luci-firewall-zh-cn.apk
```

若文件已被软件源更新替换，请进入对应 `packages-25.12/aarch64_cortex-a53/luci/` 目录选择最新的同名包，不要跨 OpenWrt 大版本使用。上传时加 `-O`，因为精简版 Dropbear 没有 SFTP server：

```sh
scp -O /tmp/luci-*-zh-cn.apk root@192.168.31.1:/tmp/
```

先离线模拟，确认只新增两个语言包：

```sh
apk --no-network add --allow-untrusted --simulate \
  /tmp/luci-base-zh-cn.apk /tmp/luci-firewall-zh-cn.apk
```

模拟输出应只新增 `luci-i18n-base-zh-cn` 和 `luci-i18n-firewall-zh-cn`。确认后安装并切换语言：

```sh
apk --no-network add --allow-untrusted \
  /tmp/luci-base-zh-cn.apk /tmp/luci-firewall-zh-cn.apk
uci set luci.main.lang='zh_cn'
uci commit luci
/etc/init.d/uhttpd restart
```

刷新 LuCI；如果仍显示英文，退出重新登录或强制刷新浏览器。不要执行整机 `apk upgrade`。

## 15. IPv6 全转发与路由器自身防护

以下配置只适用于明确需要从公网直接访问 NAS、PVE 和虚拟机，并且每台主机都启用了自身防火墙的环境。

目标策略：

- WAN → LAN：允许全部 IPv6 转发；
- WAN → 路由器：`REJECT`；
- IPv4 继续 NAT，不开放入站；
- DHCPv6、邻居发现、ICMPv6 和 PMTU 保持允许。

执行：

```sh
cp /etc/config/firewall /etc/config/firewall.bak-ipv6-forward

WAN_ZONE="$(uci show firewall | sed -n "s/^\(firewall\.[^.]*\)\.name='wan'$/\1/p")"
[ -n "$WAN_ZONE" ] || { echo 'wan zone not found'; exit 1; }

uci set "${WAN_ZONE}.input=REJECT"
uci -q delete firewall.allow_ipv6_wan_to_lan_all || true
uci set firewall.allow_ipv6_wan_to_lan_all='rule'
uci set firewall.allow_ipv6_wan_to_lan_all.name='Allow-IPv6-WAN-to-LAN-All'
uci set firewall.allow_ipv6_wan_to_lan_all.family='ipv6'
uci set firewall.allow_ipv6_wan_to_lan_all.src='wan'
uci set firewall.allow_ipv6_wan_to_lan_all.dest='lan'
uci set firewall.allow_ipv6_wan_to_lan_all.proto='all'
uci set firewall.allow_ipv6_wan_to_lan_all.target='ACCEPT'
uci commit firewall

fw4 check && /etc/init.d/firewall restart
```

验证生成的 nftables 规则：

```sh
uci show firewall.allow_ipv6_wan_to_lan_all
nft list chain inet fw4 forward_wan
nft list chain inet fw4 input_wan
```

`forward_wan` 应包含：

```text
meta nfproto ipv6 ... jump accept_to_lan ... Allow-IPv6-WAN-to-LAN-All
```

`input_wan` 最终应跳转到 `reject_from_wan`。注意：此策略会暴露 LAN 内所有公网 IPv6 主机，而不只是 NAS/PVE。

## 16. 本地主机名映射

LuCI：**网络 → DHCP/DNS → 主机名（Hostnames）**。

同一主机的 IPv4 和 IPv6 分别添加一条同名记录，例如 `nas`。默认本地域为 `lan`，客户端可使用 `nas.lan`。如果还需要固定 IPv4 地址，在 **静态租约** 中填写主机名、MAC 和地址。

公网域名的 AAAA 记录不在这里设置，应在权威 DNS 服务商处配置，动态前缀环境可使用 DDNS。

## 17. 停止 TFTP 和清理 Mac 临时地址

在 TFTP 前台窗口按 `Ctrl-C`。确认进程退出：

```sh
sudo lsof -nP -iUDP:69
```

移除 USB 网卡临时 alias，或直接拔掉该网卡：

```sh
USB_IF=en6
sudo ifconfig "$USB_IF" -alias 192.168.1.254
sudo ifconfig "$USB_IF" -alias 192.168.31.254
```

若客户端还保留接线错误时从光猫直接收到的旧 IPv6 前缀，断开并重新连接一次 Wi-Fi/网线即可刷新地址和 RA。

## 18. 故障判断

### BL2 后旧 U-Boot 打不开

不要继续刷 FIP或反复断电。连接 3.3V TTL 串口读取启动日志。

### FIP 后没有 TFTP 请求

检查 USB 网卡地址、LAN 直连、UDP 69、macOS 防火墙和无版本号的恢复文件名。不要重新刷 BL2/FIP。

### TFTP 传完但 192.168.1.1 不响应

等待至少 5 分钟。查看 TFTP 日志是否确实传输完成；仍无响应时需要串口日志。

### `scp` 报 `sftp-server: not found`

使用：

```sh
scp -O source root@192.168.1.1:/tmp/
```

### sysupgrade 兼容性检查失败

不要使用 `-F`，保留完整错误输出并停止。

### 无线消失或 MAC 异常

不要写入网上下载的 Factory，使用本机备份分析或恢复。

### IPv6 慢

先分别测试路由器直连和客户端实际选路。macOS 上 Clash Verge、Surge 等 TUN 模式会用 `utun` 接管 IPv4/IPv6；即使 OpenWrt 原生 IPv6 延迟正常，代理节点仍可能引入数百毫秒延迟。

```sh
route -n get -inet6 2606:4700:4700::1111
ping6 -c 10 2606:4700:4700::1111
```

## 官方参考

- [OpenWrt CMCC RAX3000M 设备页](https://openwrt.org/toh/cmcc/rax3000m)
- [OpenWrt 25.12.5 Filogic 固件目录](https://downloads.openwrt.org/releases/25.12.5/targets/mediatek/filogic/)
- [OpenWrt 25.12.5 官方 SHA256](https://downloads.openwrt.org/releases/25.12.5/targets/mediatek/filogic/sha256sums)
- [OpenWrt DHCP/DNS 示例](https://openwrt.org/docs/guide-user/base-system/dhcp_configuration)

## 免责声明

刷写 Bootloader 和重建 NAND 分区具有变砖风险。本文记录的是一台已确认硬件版本设备的成功过程，不构成对其他批次、改版或存储类型的保证。操作前必须独立核对设备型号、分区和固件校验值。
