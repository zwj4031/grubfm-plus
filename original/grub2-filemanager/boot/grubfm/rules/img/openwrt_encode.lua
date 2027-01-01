#!lua
-- Grub2-FileManager
-- Percent-encode '%' and ' ' in openwrt_img / openwrt_host_label
-- so they survive the Linux kernel command line.  The initramfs
-- hook (openwrt-init.sh) decodes them again.

local function encode (name)
  local value = grub.getenv (name)
  if (value == nil) then
    value = ""
  end
  value = string.gsub (value, "%%", "%%25")
  value = string.gsub (value, " ", "%%20")
  grub.exportenv (name, value)
end

encode ("openwrt_img")
encode ("openwrt_host_label")
