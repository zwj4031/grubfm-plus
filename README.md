# grubfm-plus

倒。。先说结论：这是 grub2-filemanager 增强版。Batocera 懒人包 `.img`、
OpenWrt `.img` 扔 NTFS / exFAT 分区上直接启动，iso/wim/img/vhd/vhdx 走
Ventoy 引擎，不用 Ventoy 专用分区布局，也不用把镜像写进 U 盘分区表，哈哈~~

起因很简单：江南一根葱有个 Batocera 懒人包，问能不能像 Ventoy 一样
放分区上直接启。能。然后就一发不可收拾：OpenWrt 也要、wim 也要、
OPNsense 也要、exFAT 也要……三天连环追问，硬是把 grubfm 逼成了现在这样。

## 代码源自哪里，谁改的

代码不是凭空变的，源头写清楚：

- **GRUB 本体**源自 [Aromatic05/grub](https://github.com/Aromatic05/grub)
  （集成 Ventoy 的 GRUB fork），ventoy.mod 是我们拿它的 ventoy 源码
  重编的（修了普通盘上 geom_ventoy 拒认的毛病，OPNsense 就靠这个通）
- **grubfm 脚本树**（`grubfm/` 目录：boot 脚本、arch 清单、语言包、
  grub-mkimage、cdboot.img）源自 [a1ive/grub2-filemanager](https://github.com/a1ive/grub2-filemanager)，
  是我们改过的版本，自带在本仓库，clone 下来直接编，不依赖别的仓库
- **Ventoy runtime 与 cpio hook** 源自官方 [ventoy/Ventoy](https://github.com/ventoy/Ventoy)，
  构建时下载官方发布包嵌入 memdisk，hook 打了补丁让它认普通盘
- 协议跟上游走，GPLv3，见 [LICENSE](LICENSE)

谁负责修改？当然是 Muse 和江南一根葱一寸不烂之舌的合作，哈哈~~

- **江南一根葱**负责一寸不烂之舌：提需求、真机实测、截图抓 bug、连环追问。
  「ventoy 命令只支持 ISO？vtoy 不是也支持 wim img 么」「现在 iso 巨大，
  有没有打包不该打包的东西？」「openwrt 我是放在 exfat 了」——
  每句都是一个新版本。QEMU 测得再欢，他 VMware 一截图，全是实锤。
- **Muse**（AI）负责写代码、挨骂、改 bug。仿真通过不算通过，
  限制类结论说过头就撤回重测，交付不全套就补全套。
  本仓库的每一行修改，基本都是被那张嘴逼出来的，倒。。

本仓库只维护 Aromatic 这一条线，当前版 v9。原版线（a1ive 基础 +
自编 ventoy.mod）独立成另一个仓库 grubfm-original，两边不混着维护，
倒。。一个仓库一个版本，清净。

## 功能

- **Batocera `.img`（懒人包）直接启动**：自动识别 boot/share 分区，hook 注入后
  loop 挂载，存档写回 img 内的 share 分区；宿主分区支持 NTFS/exFAT/FAT32
  （静态 ntfs-3g / exfat-fuse 兜底）。官方 x86_64 v29–v42 多个版本实测进系统。
- **OpenWrt `.img` 直接启动**：宿主 NTFS/exFAT/FAT32 均可。hook 按 img 自带
  内核模块精确匹配加载（老版本如 2019 r1445、23.05.5、25.12.7 均实测），
  配置/overlay 写回 img。注意：不要在这种启动方式下跑 sysupgrade。
- **Ventoy 引擎启动**：菜单默认 grubfm 原生方式、ventoy 方式靠后，runtime 内嵌 memdisk，Release 另带真实 **ventoy.zip**：
  解压到镜像所在分区根目录（得到 `/ventoy/ventoy.cpio` 等），引导项优先用真实分区 runtime，memdisk 仅兜底。
  - `.iso`：官方 Ventoy 流程
  - `.wim`：官方 wimboot 流程（bootmgr/BCD 插件需自备放镜像所在分区 `/ventoy/`，
    与官方 Ventoy 一致，不打包微软文件）
  - `.img/.vhd/.vdi/.vtoy`：raw 虚拟盘；Linux img（OpenWrt/Batocera）走官方
    cpio + device-mapper hook 真启动（已修复官方 hook 只认 Ventoy 专用盘布局、
    普通盘认不出宿主盘的问题）
  - `.vhdx`：vhdboot 模板流程（插件自备，同 wim）
  - **VentoyVlnk 假体兼容**：官方格式的 `.vtoy` 假文件可指向其他盘上的真镜像
  - **Legacy BIOS 也能走 Ventoy**：BIOS（i386-pc）下选 Boot via Ventoy 不再提示
    needs EFI、也不再绕回原生方式，而是走官方 Ventoy 传统模式链：
    vt_* chain 数据填好后 `linux16 ipxe.krn mem:addr:size`，由 ipxe.krn 的
    INT13 虚拟光驱接管 ISO/img/wim 启动；runtime 仍是真实分区 `/ventoy`
    优先、内嵌 memdisk 兜底，失败自动落 grubfm 原生方式。
  - BIOS 加载报错已修：pc/iso/multiarch 三个 ISO 在 SeaBIOS 下曾刷
    `gcry_keccak.mod not found`（moddep 链 mpi→gcry_keccak→gcry_hwfeatures，
    拷贝清单漏了后两者和 pubkey），三处拷贝清单补齐后 VGA 轮询 error=0。
- **主流 ISO 检测**：Alpine、Debian、Rocky、Manjaro、Void 等检测启动；
  OPNsense 经 ventoy **Legacy** 方式进到 FreeBSD 配置导入界面
  （其 ISO 无 EFI 启动文件，UEFI 下走 legacy 菜单，不要指望 UEFI ventoy）。
- 全架构成品：x64 / ia32 / aarch64 efi + 三个 iso（multiarch / pc / grubfm）
  + elf，UEFI 与传统 Legacy/BIOS 均保留。

## 相比原版 grubfm 增加了啥

原版 grubfm 本来就强，文件管理、各种镜像检测都是现成的。我们加的是这些：

- **Batocera `.img` 懒人包启动**：原版没这检测。自动找 boot/share 分区，
  hook 注入 loop 挂载，存档写回 img，宿主 NTFS/exFAT 都行。
  懒人包作者把系统塞进一个 img，我们就把 img 当硬盘启，倒。。
- **OpenWrt `.img` 从 NTFS/exFAT 宿主启动**：原版内核没 NTFS/exFAT 驱动，
  hook 按 img 自带模块精确匹配注入，老版本也照顾到了。
  软路由镜像扔移动硬盘上直接启，不用写盘，哈哈~~
- **Ventoy 引擎集成**：iso/wim/img/vhd/vhdx/vlnk 全套菜单入口，
  runtime 直接嵌入 memdisk，Release 另带真实 ventoy.zip 解到镜像分区根目录优先使用，
  也不用 Ventoy 那套专用分区布局。Linux img 走官方 cpio+dm hook 真启动，
  官方 hook 只认自家盘布局的毛病也给它治了。
- **主流 ISO 检测补齐**：对照 Ventoy 支持清单补的，Alpine/Debian/Rocky/
  Manjaro/Void 实测过，OPNsense ventoy Legacy 通到配置导入界面。
- **菜单默认 grubfm 原生方式第一项、ventoy 方式靠后**：ventoy 失败自动落旧方式，不挂机。
- **瘦身**：iso 里重复打包的 memdisk、明文 runtime 双份、64MB 死尺寸
  efi.img 全砍了，成品包从 230MB 瘦到 132MB。
  「有没有打包不该打包的东西？」——有，我的锅，砍了。
- **error 噪音清理**：启动刷 `prefix isn't set`、`msdos no signature`
  那种，看着像坏了其实没坏的，全压干净了。
- **GitHub Action 自动编译发布**：push 到 main 就自动构建、
  打包全套、发 Release。一修改就自动发布，懒人福音。

## 已实测能启动的镜像

吹牛不上税，实测才算数。下面这些真启过（QEMU 为主，标注 VMware 的是真机环境）：

- Batocera 官方 x86_64 v29、v30、v32、v35、v38、v40、v42 `.img` 进系统
- Batocera PLUS 中文懒人包（内核 5.6.7）VMware 进系统、存档写回
- OpenWrt `.img`：2019 r1445、23.05.5、25.12.7，NTFS 宿主到控制台、
  overlay 写回；exFAT 宿主 dm 入口与 legacy 入口均到控制台
- ISO：Alpine 3.25.1、Debian 13.8 netinst、Rocky 9.9、Manjaro XFCE 26.1
  （3.9GB 放 NTFS 经 ventoy 启动）、Void 20250202
- OPNsense 25.7：ventoy Legacy 进 FreeBSD 配置导入，无 mountroot error 19

检测加了但没判全的，如实标注，不冒充：

- Mint 22.2 / LMDE：QEMU TCG 下卡 logo，判不了
- ESXi 8.0U3e：模块能加载，TCG 报 Unsupported CPU，非 grubfm 的锅
- Alma / CentOS Stream / RHEL / Oracle：同 Rocky 家族，仅 Rocky 实测
- pfSense：拿 OPNsense 代测的
- wim / vhdx：链路通到 Windows Boot Manager，真 WinPE 进桌面未验

## 比 Ventoy 不足的地方

丑话说前头，倒。。这玩意不是来取代 Ventoy 的：

- **兼容面不如官方 Ventoy 全**。人家支持几百个系统逐个适配，
  我们是 grubfm 检测 + ventoy 引擎拼的，没测过的系统就是没测过，
  部分只有理论支持，启不来别骂，提 issue 附截图。
- **wim/vhdx 插件需自备**：bootmgr/BCD 是微软文件，不打包，
  跟官方 Ventoy 一样自己放镜像所在分区 `/ventoy/`。
- **大包 dm 入口**：Batocera 大懒人包走 dm 入口 chunk 扫描要读文件，
  慢是慢点，能启。嫌慢用 legacy 入口。
- **Secure Boot**：原 Aromatic 核心检测到 SB 开启就进 lockdown，
  ntfs 等驱动跳过注册、NTFS 分区直接看不见。已修：源码去掉
  `grub_lockdown()` 调用（shim 验签保留），ntfs/affs/bfs/cbfs/hfs/jfs/
  minix/nilfs2/reiserfs/romfs/sfs/udf/ufs 模块重编为无条件注册，
  SB 开着也能看见 NTFS 分区。但 grubfm 的 efi 本身没签名，固件 SB
  仍会拦未签名 efi，要么关 SB，要么走 shim/MOK 给它签名。老内核
  OpenWrt dm 不可用时落 legacy（能启，就是慢点）。
- **GUI 点选未自动化全验**：自动化走的是菜单脚本等价路径，
  真机点选靠江南一根葱截图抓 bug，这流程已经抓出好几处了，哈哈~~

## 鸣谢

- **a1ive**：grub2-filemanager 原作者。没有原版，哪有 plus，倒。。
- **Aromatic05**：Ventoy 集成 GRUB fork，ventoy 引擎的源头活水。
- **Ventoy 官方 / longpanda**：runtime 与 cpio hook，dm 启动 Linux img 的正路。
- **Batocera 与 OpenWrt 项目**：镜像和内核模块都指着人家，懒人包也是站在巨人肩膀上。
- **无忧启动论坛**（bbs.wuyou.net）：江南一根葱混了上千帖的地方，
  这文风就是在那练的，哈哈~~
- **grub4dos / chenall**：内置 `grub.exe`（xz 压缩存放）已升级到官方最新 Legacy 版 **0.4.6a 2026-05-28**（commit cd65de1，源自 grub4dos.chenall.net / github.com/chenall/grub4dos），旧版 0.4.6a 2020-02-29 退役，倒。。
- **网维群群友**：深夜围观催更，顺带提供蓝屏样本和笑料。催更有效，继续催。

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
- Legacy BIOS Boot via Ventoy（SeaBIOS）：Alpine ISO 两线均到达 ISOLINUX
  `boot:`、内核进 64 位 idle（寄存器实查）；Batocera img 经 ventoy hook
  跑起（`Run /vtoy/vtoy as init`）不回归；PE ISO 两线均进 ipxe.krn 加载
  （黑屏静止，直盘光盘 WePE 同样黑屏，TCG INT13 慢）

未验证 / 仅检测：

- Mint 22.2 / LMDE：加了检测，QEMU TCG 下卡 logo，未判通
- ESXi 8.0U3e：安装器模块能加载，TCG 下报 Unsupported CPU，非 grubfm 问题
- Alma / CentOS Stream / RHEL / Oracle：同 Rocky 家族，仅 Rocky 实测
- pfSense：以 OPNsense 代测
- 真 WinPE wim 进桌面、真 Windows vhdx、非 x86_64 真机启动、GUI 点选全流程
- Legacy BIOS 下 PE 进桌面（QEMU 未验到桌面）、Alpine login 直接显示、
  raw/vhd/vhdx/独立 wim 的 legacy 实启、真机 BIOS 实测
  （自动化验证走的是菜单脚本等价路径）

## 已知限制

- Batocera 大包走 dm 入口时 chunk 扫描较慢，嫌慢用 legacy 入口
- 老内核 OpenWrt（如 4.19）官方插件无对应 dm-mod，dm 入口会干净提示并
  自动落 legacy hook 启动，不刷屏
- 文件列表里 `(cd)` 显示 iso9660 163.84P 容量异常（两线共有），未修，不影响启动
- `.img.gz` 不支持，需先解压；Secure Boot 下 NTFS 可见（lockdown 已修），但未签名 efi 仍需关 SB 或 shim/MOK 签名才能被固件加载
- Batocera `autoresize=true` 不能把 share 扩到超过 img 文件本身大小

## 用法

从 Release 下载成品包（或自己构建），任选一种：

- 把 `grubfmx64.efi`（或对应架构）放进 ESP，用固件启动项或现有引导链加载
- 把 `grubfm_multiarch.iso` / `grubfm_pc.iso` 写 U 盘或挂虚拟机光驱启动
- 把 `boot/grubfm/` 目录拷到任意分区根目录，grubfm 启动时自动扫描使用

进文件管理器后选中镜像文件，菜单默认第一项是 grubfm 原生方式，ventoy 方式排在后面。

## 构建

依赖：Linux、bash、python3、cpio、xz、mtools、xorriso 等常用工具；
构建脚本会自动下载官方 Ventoy runtime（1.1.19）并嵌入 memdisk，
也会自动取官方 OpenWrt dm 插件打包。

```bash
cd aromatic-build && ./build-aromatic.sh
```

产物在 `aromatic-build/out/`：三架构 efi、三个 iso、elf。
仓库布局：`aromatic-build/` 构建脚本与预编译模块，`aromatic-grub/`
ventoy 源码，`grubfm/` 自带的 grubfm 脚本树（源自 a1ive），`tools/` 辅助脚本。

`tools/` 下是构建用辅助脚本（ventoy hook 补丁、插件获取）和分卷合并工具
（`合并分卷.py` 图形界面 / `合并分卷.bat`，用于合并 Release 里分卷的大 iso）。

## 归属与协议

- GRUB 基础：[Aromatic05/grub](https://github.com/Aromatic05/grub)
- grubfm 脚本树：[a1ive/grub2-filemanager](https://github.com/a1ive/grub2-filemanager)
- Ventoy 引擎与 runtime：[ventoy/Ventoy](https://github.com/ventoy/Ventoy)
  （构建时下载官方发布包，不在本仓库内分发其源码）

本仓库按上游协议以 GPLv3 发布，见 [LICENSE](LICENSE)。


## Ventoy 插件（官方）

Action 构建时自动拉取并校验哈希、打进 Release 的 `ventoy.zip`（`/ventoy/` 目录）：
- `ventoy_openwrt.xz`（官方 OpenWrtPlugin v1.4，OpenWrt 内核 dm/dax 模块包，可分发）
- `ventoy_openwrt_squashfs.sh`（官方 squashfs 镜像预处理脚本）

不打包的：`ventoy_wimboot.img` / `ventoy_vhdboot.img` 内含从 Windows ISO 提取的微软
bootmgr/BCD/boot.sdi 等非开源文件，官方 Ventoy 本身也不集成、单独提供下载，我们同样
不分发。需要 WIM/VHDX 启动的自己去官方下载放镜像所在分区 `/ventoy/`：
https://www.ventoy.net/en/plugin_wimboot.html 、https://www.ventoy.net/en/plugin_vhdboot.html
