#!lua
-- Find host-fs kernel modules inside the image's own rootfs
-- (/lib/modules/<kver>/*.ko) so the hook can load modules that
-- match the image kernel exactly, whatever OpenWrt version it is.
-- Exports openwrt_selfmod_<name> = full GRUB path, or "".
local rootpart = grub.getenv ("openwrt_rootpart")
local wanted = { "nls_utf8", "nls_cp437", "nls_iso8859-1", "fat",
                 "msdos", "vfat", "exfat", "fuse", "ntfs3" }
for _, name in ipairs (wanted) do
  grub.exportenv ("openwrt_selfmod_" .. name, "")
end
if (rootpart == nil or rootpart == "") then return end
local base = "(loop," .. rootpart .. ")/lib/modules/"
local function enum_ver (name)
  for _, mod in ipairs (wanted) do
    local p = base .. name .. "/" .. mod .. ".ko"
    if (grub.file_exist (p)) then
      grub.exportenv ("openwrt_selfmod_" .. mod, p)
      grub.script ("mkinitrd -a md_initrd \"" .. p ..
                   "\" modules/self-" .. mod .. ".ko")
    end
  end
end
grub.enum_file (enum_ver, base)
