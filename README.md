# grubfm-plus

grub2-filemanager 增强版：给 [a1ive/grub2-filemanager](https://github.com/a1ive/grub2-filemanager)
加上 Batocera / OpenWrt `.img` 直接启动、Ventoy 引擎启动（iso/wim/img/vhd/vhdx）、
主流系统 ISO 检测等能力。镜像文件放在 NTFS / exFAT / FAT32 分区上即可启动，
不需要 Ventoy 的专用分区布局，也不需要把镜像写进 U 盘分区表。

两条线并行维护，功能基本一致，按需选一条：

| 线 | 目录 | 基础 | 当前版 |
|---|---|---|---|
| 原版线 | `original/` | a1ive/grub2-filemanager（GRUB 2.11）+ 自编 ventoy.mod | v19 |
| Aromatic 线 | `aromatic/` | [Aromatic05/grub](https://github.com/Aromatic05/grub)（集成 Ventoy 的 GRUB fork）+ grubfm 脚本树 | v9 |

## 功能

- **Batocera `.img`（懒人包）直接启动**：自动识别 boot/share 分区，hook 注入后
  loop 挂载，存档写回 img 内的 share 分区；宿主分区支持 NTFS/exFAT/FAT32
  （静态 ntfs-3g / exfat-fuse 兜底）。官方 x86_64 v29–v42 多个版本实测进系统。
- **OpenWrt `.img` 直接启动**：宿主 NTFS/exFAT/FAT32 均可。hook 按 img 自带
  内核模块精确匹配加载（老版本如 2019 r1445、23.05.5、25.12.7 均实测），
  配置/overlay 写回 img。注意：不要在这种启动方式下跑 sysupgrade。
- **Ventoy 引擎启动**：菜单默认 ventoy 方式、旧方式备选，runtime 内嵌 memdisk，
  不用往分区根目录放 ventoy 文件夹。
  - `.iso`：官方 Ventoy 流程
  - `.wim`：官方 wimboot 流程（bootmgr/BCD 插件需自备放镜像所在分区 `/ventoy/`，
    与官方 Ventoy 一致，不打包微软文件）
  - `.img/.vhd/.vdi/.vtoy`：raw 虚拟盘；Linux img（OpenWrt/Batocera）走官方
    cpio + device-mapper hook 真启动（已修复官方 hook 只认 Ventoy 专用盘布局、
    普通盘认不出宿主盘的问题）
  - `.vhdx`：vhdboot 模板流程（插件自备，同 wim）
  - **VentoyVlnk 假体兼容**：官方格式的 `.vtoy` 假文件可指向其他盘上的真镜像
- **主流 ISO 检测**：Alpine、Debian、Rocky、Manjaro、Void 等检测启动；
  OPNsense 经 ventoy **Legacy** 方式进到 FreeBSD 配置导入界面
  （其 ISO 无 EFI 启动文件，UEFI 下走 legacy 菜单，不要指望 UEFI ventoy）。
- 全架构成品：x64 / ia32 / aarch64 efi + 三个 iso（multiarch / pc / grubfm）
  + elf，UEFI 与传统 Legacy/BIOS 均保留。

## 已验证 / 未验证

已验证（QEMU 真启动为主，部分 VMware 实测）：

- Batocera 官方 x86_64 v29、v30、v32、v35、v38、v40、v42 `.img` 进系统；
  中文懒人包（内核 5.6.7）在 VMware 实测进系统、存档写回
  （宿主盘须挂 SATA/NVMe，不要挂 SCSI，老内核无 PVSCSI 驱动）
- OpenWrt `.img` 宿主 NTFS：2019 r1445（4.19.66）、23.05.5（5.15.167）、
  25.12.7（6.12.122）到控制台且 overlay 写回；exFAT 宿主 dm 入口与 legacy
  入口均到控制台
- ISO：Alpine 3.25.1、Debian 13.8 netinst、Rocky 9.9、Void、Manjaro XFCE 26.1
  （含 3.9GB ISO 放 NTFS 经 ventoy 启动）；OPNsense 25.7 ventoy Legacy 通
- wim / vhdx 链路通到 Windows Boot Manager（插件自备）

未验证 / 仅检测：

- Mint 22.2 / LMDE：加了检测，QEMU TCG 下卡 logo，未判通
- ESXi 8.0U3e：安装器模块能加载，TCG 下报 Unsupported CPU，非 grubfm 问题
- Alma / CentOS Stream / RHEL / Oracle：同 Rocky 家族，仅 Rocky 实测
- pfSense：以 OPNsense 代测
- 真 WinPE wim 进桌面、真 Windows vhdx、非 x86_64 真机启动、GUI 点选全流程
  （自动化验证走的是菜单脚本等价路径）

## 已知限制

- 原版线 ventoy 路径在 btrfs 宿主上 chunk 为空、不可用（Aromatic 线无此限制）
- 原版线 Batocera 大包走 dm 入口时 chunk 扫描整文件读一遍、很慢；
  Batocera 建议 Aromatic 线走 dm，或原版线用 legacy 入口
- 老内核 OpenWrt（如 4.19）官方插件无对应 dm-mod，dm 入口会干净提示并
  自动落 legacy hook 启动，不刷屏
- `.img.gz` 不支持，需先解压；Secure Boot 需关闭
- Batocera `autoresize=true` 不能把 share 扩到超过 img 文件本身大小

## 用法

从 Release 下载成品包（或自己构建），任选一种：

- 把 `grubfmx64.efi`（或对应架构）放进 ESP，用固件启动项或现有引导链加载
- 把 `grubfm_multiarch.iso` / `grubfm_pc.iso` 写 U 盘或挂虚拟机光驱启动
- 把 `boot/grubfm/` 目录拷到任意分区根目录，grubfm 启动时自动扫描使用

进文件管理器后选中镜像文件，菜单默认第一项是 ventoy 方式、第二项旧方式。

## 构建

依赖：Linux、bash、python3、cpio、xz、mtools、xorriso 等常用工具；
构建脚本会自动下载官方 Ventoy runtime（1.1.19）并嵌入 memdisk，
也会自动取官方 OpenWrt dm 插件打包。

```bash
# 原版线
cd original/grub2-filemanager && ./build.sh

# Aromatic 线
cd aromatic/aromatic-build && ./build-aromatic.sh
```

产物在各自目录下：三架构 efi、三个 iso、elf。

`tools/` 下是构建用辅助脚本（ventoy hook 补丁、插件获取）和分卷合并工具
（`合并分卷.py` 图形界面 / `合并分卷.bat`，用于合并 Release 里分卷的大 iso）。

## 归属与协议

- 基础：[a1ive/grub2-filemanager](https://github.com/a1ive/grub2-filemanager)
- Aromatic 线基础：[Aromatic05/grub](https://github.com/Aromatic05/grub)
- Ventoy 引擎与 runtime：[ventoy/Ventoy](https://github.com/ventoy/Ventoy)
  （构建时下载官方发布包，不在本仓库内分发其源码）

本仓库按上游协议以 GPLv3 发布，见 [LICENSE](LICENSE)。
