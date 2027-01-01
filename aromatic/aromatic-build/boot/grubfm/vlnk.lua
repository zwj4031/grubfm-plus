#!lua
-- Grub2-FileManager: parse a Ventoy vlnk link file.
-- Format (ventoy_vlnk, 512 bytes, from Ventoy's ventoy.h):
--   offset 0   ventoy_guid guid       VENTOY_GUID
--   offset 16  grub_uint32_t crc32
--   offset 20  grub_uint32_t disk_signature
--   offset 24  grub_uint64_t part_offset (bytes)
--   offset 32  char filepath[384]     path on that partition
--   offset 416 grub_uint8_t reserved[96]
-- Created by Ventoy's official VentoyVlnk.exe / VentoyVlnk.sh.
-- Exports vlnk_path (filepath, backslashes normalized to /) and
-- vlnk_part_offset for func.sh to locate the real file.

local function export (name, value)
  grub.exportenv (name, value or "")
end

export ("vlnk_path", "")
export ("vlnk_part_offset", "")

local file = grub.getenv ("grubfm_file")
if (file == nil) then
  return
end
if (string.find (file, "%.vlnk%.[^/]*$") == nil) then
  return
end

local f = grub.file_open (file)
if (f == nil) then
  return
end
local data = grub.file_read (f, 512)
grub.file_close (f)
if (data == nil or string.len (data) < 416) then
  return
end

-- VENTOY_GUID {0x77772020,0x2e77,0x6576,{6e 74 6f 79 2e 6e 65 74}}
-- stored little-endian: 20 20 77 77 77 2e 76 65 6e 74 6f 79 2e 6e 65 74
local guid = string.char (0x20, 0x20, 0x77, 0x77, 0x77, 0x2e, 0x76, 0x65,
                          0x6e, 0x74, 0x6f, 0x79, 0x2e, 0x6e, 0x65, 0x74)
if (string.sub (data, 1, 16) ~= guid) then
  return
end

-- part_offset: u64 LE at offset 24 (1-based 25)
local off = 0
for i = 8, 1, -1 do
  off = off * 256 + string.byte (data, 24 + i)
end

-- filepath: NUL-terminated at offset 32 (1-based 33), max 384
local path = string.sub (data, 33, 416)
local nul = string.find (path, "\0", 1, true)
if (nul ~= nil) then
  path = string.sub (path, 1, nul - 1)
end
path = string.gsub (path, "\\", "/")
if (string.sub (path, 1, 1) ~= "/") then
  path = "/" .. path
end

if (path ~= "/") then
  export ("vlnk_path", path)
  export ("vlnk_part_offset", tostring (off))
end
