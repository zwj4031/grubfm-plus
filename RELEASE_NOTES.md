# grubfm-plus 首个公开 Release（原版 v19 / Aromatic v9）

grub2-filemanager 增强版：Batocera / OpenWrt `.img` 放 NTFS/exFAT 分区直接启动，
Ventoy 引擎启动 iso/wim/img/vhd/vhdx（runtime 内嵌，不需要 Ventoy 专用分区布局），
主流 ISO 检测，OPNsense ventoy Legacy 通。功能与验证矩阵见 README。

本版修复（相对上一版）：

- 启动 `prefix isn't set` / `msdos no signature` error 噪音清零
- exFAT 宿主上 ventoy chunk 生成失败（`Unsupported chunk list`）
- 官方 OpenWrt dm 插件打包进 runtime，不再需要用户自备
- Aromatic 线 legacy hook 与原版漂移导致老 OpenWrt img 在 exFAT 宿主刷 F2FS

## 资产清单

每套成品包内含全套：`grubfmx64.efi`、`grubfmia32.efi`、`grubfmaa64.efi`、
`grubfm.elf`、`grubfm.iso`、`grubfm_pc.iso`、`grubfm_multiarch.iso`、
README、`SHA256SUMS.txt`、`ventoy/README.txt`（wim/vhdx 插件放置说明）。
源码包为对应线完整源码 + 构建脚本。

| 资产 | 大小 (B) | SHA256 |
|---|---:|---|
| grub2-filemanager-batocera-build-v19.zip | 110,658,637 | `89c4f25154b68c76a98149afc7e877bfb84b795eb4b3b7dd316d746e1ca6a336` |
| grub2-filemanager-batocera-src-v19.zip | 52,815,447 | `e37ebd8e2c91b22fa66a5e94e6cc14f162a8c774b6b16b984f07b9fdf8786f09` |
| grubfm-aromatic-build-v9.zip | 139,313,850 | `e5401531a851f6089684bfd662c01b51d7bfe45119014c3f213e395553027710` |
| grubfm-aromatic-src-v9.zip | 51,110,907 | `03c4139cc829ddb841a3d89b3b74d019dd7b6cba1a7cc9a42c1319ff4c7bd9ad` |

选哪条线：功能基本一致。Batocera 大包建议 Aromatic 线（dm 入口快）；
原版线 btrfs 宿主 ventoy 路径不可用。老内核 OpenWrt dm 不可用时自动落
legacy 启动。

已知限制与未验证项见 README「已知限制 / 已验证 / 未验证」。
