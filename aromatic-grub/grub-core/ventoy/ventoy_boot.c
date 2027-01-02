/* One-command Ventoy boot entry point.
 *
 * Keep the legacy vt_* commands as the engine, but do not require the
 * original Ventoy grub.cfg, disk layout or interactive browser to invoke it.
 */
#include <grub/command.h>
#include <grub/device.h>
#include <grub/disk.h>
#include <grub/dl.h>
#include <grub/env.h>
#include <grub/err.h>
#include <grub/file.h>
#include <grub/fs.h>
#include <grub/mm.h>
#include <grub/misc.h>
#include <grub/partition.h>
#include <grub/types.h>
#ifdef GRUB_MACHINE_EFI
#include <grub/efi/efi.h>
#endif
#include "ventoy_def.h"

#if defined (GRUB_MACHINE_EFI) && defined (__x86_64__)
#define VTOY_BOOT_CONSUMER "ventoy_x64.efi"
#define VTOY_BOOT_FIRSTTRY "FirstTry=@EFI@BOOT@BOOTX64.EFI"
#define VTOY_BOOT_ISO_ARCH "x64"
#elif defined (GRUB_MACHINE_EFI) && defined (__aarch64__)
#define VTOY_BOOT_CONSUMER "ventoy_aa64.efi"
#define VTOY_BOOT_FIRSTTRY "FirstTry=@EFI@BOOT@BOOTAA64.EFI"
#define VTOY_BOOT_ISO_ARCH "aa64"
#elif defined (GRUB_MACHINE_EFI) && defined (__i386__)
#define VTOY_BOOT_CONSUMER "ventoy_ia32.efi"
#define VTOY_BOOT_FIRSTTRY "FirstTry=@EFI@BOOT@BOOTIA32.EFI"
#define VTOY_BOOT_ISO_ARCH "ia32"
#endif

/* Legacy BIOS (i386-pc): no EFI consumer; the official Ventoy legacy
   chain hands the vt_* chain data to ipxe.krn via linux16, and ipxe
   provides the INT13 virtual CD/disk. */
#if defined (GRUB_MACHINE_PCBIOS)
#define VTOY_BOOT_LEGACY 1
#endif

struct ventoy_boot_search
{
  char *runtime;
  int windows;
};

static int
ventoy_boot_file_exists (const char *path)
{
  grub_file_t file = grub_file_open (path, GRUB_FILE_TYPE_NO_DECOMPRESS);
  if (!file)
    {
      grub_errno = GRUB_ERR_NONE;
      return 0;
    }
  grub_file_close (file);
  grub_errno = GRUB_ERR_NONE;
  return 1;
}

static int
ventoy_boot_runtime_valid (const char *dir, int windows)
{
#ifdef VTOY_BOOT_LEGACY
  /* Legacy chain needs ipxe.krn (INT13 virtual CD) + memdisk (vhdx
     template) + the Linux hook cpio pair; Windows additionally uses
     the wimboot kernel and common BCD/bootmgr templates. */
  const char *linux_names[] = { "ipxe.krn", "memdisk",
                                VTOY_COMM_CPIO, VTOY_ARCH_CPIO };
  const char *windows_names[] = { "ipxe.krn", "memdisk",
                                  VTOY_COMM_CPIO, VTOY_ARCH_CPIO,
                                  "wimboot.x86_64.xz", "common_bcd.xz",
                                  "common_bootmgr.xz" };
  const char **names = windows ? windows_names : linux_names;
  unsigned count = windows ? sizeof (windows_names) / sizeof (windows_names[0])
                           : sizeof (linux_names) / sizeof (linux_names[0]);
  unsigned i;
  char *path;

  for (i = 0; i < count; i++)
    {
      path = grub_xasprintf ("%s/%s", dir, names[i]);
      if (!path)
        return 0;
      int found = ventoy_boot_file_exists (path);
      grub_free (path);
      if (!found)
        return 0;
    }
  return 1;
#elif defined (VTOY_BOOT_CONSUMER)
  const char *linux_names[] = { VTOY_COMM_CPIO, VTOY_ARCH_CPIO,
                                VTOY_BOOT_CONSUMER };
  const char *windows_names[] = { VTOY_BOOT_CONSUMER, "udf_x64.efi",
                                  "iso9660_x64.efi", "vtoyjump64.exe" };
  const char **names = windows ? windows_names : linux_names;
  unsigned count = windows ? sizeof (windows_names) / sizeof (windows_names[0])
                           : sizeof (linux_names) / sizeof (linux_names[0]);
  unsigned i;
  char *path;

  /* Windows WIM injection has only been validated with the x64 Consumer. */
  if (windows && grub_strcmp (VTOY_BOOT_CONSUMER, "ventoy_x64.efi") != 0)
    return 0;

  for (i = 0; i < count; i++)
    {
      path = grub_xasprintf ("%s/%s", dir, names[i]);
      if (!path)
        return 0;
      int found = ventoy_boot_file_exists (path);
      grub_free (path);
      if (!found)
        return 0;
    }
  if (!windows)
    {
      int found;
      path = grub_xasprintf ("%s/iso9660_%s.efi", dir, VTOY_BOOT_ISO_ARCH);
      if (!path)
        return 0;
      found = ventoy_boot_file_exists (path);
      grub_free (path);
      if (!found)
        return 0;
    }
  return 1;
#else
  (void) dir;
  (void) windows;
  return 0;
#endif
}

static char *
ventoy_boot_runtime_from (const char *dir, int windows)
{
  if (!dir || !*dir || !ventoy_boot_runtime_valid (dir, windows))
    return NULL;
  return grub_strdup (dir);
}

static int
ventoy_boot_find_runtime (const char *name, void *data)
{
  struct ventoy_boot_search *search = data;
  char *dir = grub_xasprintf ("(%s)/ventoy", name);
  if (!dir)
    return 1;
  search->runtime = ventoy_boot_runtime_from (dir, search->windows);
  grub_free (dir);
  return search->runtime != NULL || grub_errno == GRUB_ERR_OUT_OF_MEMORY;
}

static char *
ventoy_boot_get_runtime (const char *explicit_dir, const char *image_device,
                         int windows)
{
  struct ventoy_boot_search search = { 0 };
  search.windows = windows;
  const char *configured = explicit_dir ? explicit_dir : grub_env_get ("ventoy_runtime");
  char *path;

  if (configured)
    {
      search.runtime = ventoy_boot_runtime_from (configured, windows);
      if (!search.runtime && grub_errno == GRUB_ERR_NONE)
        grub_error (GRUB_ERR_FILE_NOT_FOUND,
                    "Ventoy runtime missing or incomplete at %s", configured);
      return search.runtime;
    }

  path = grub_xasprintf ("(%s)/ventoy", image_device);
  if (!path)
    return NULL;
  search.runtime = ventoy_boot_runtime_from (path, windows);
  grub_free (path);
  if (search.runtime)
    return search.runtime;

  /* The image and the EFI consumer need not reside on the same disk.
     For example, the original Ventoy layout uses a dedicated EFI
     partition, but a normal GRUB deployment may use any partition. */
  grub_device_iterate (ventoy_boot_find_runtime, &search);
  if (!search.runtime && grub_errno == GRUB_ERR_NONE)
    grub_error (GRUB_ERR_FILE_NOT_FOUND,
                "Ventoy runtime not found; set ventoy_runtime or use --runtime=DIR");
  return search.runtime;
}

static grub_err_t
ventoy_boot_run (const char *name, int argc, char **args)
{
  grub_err_t err = grub_command_execute (name, argc, args);
  if (err && grub_errno == GRUB_ERR_NONE)
    grub_error (err, "Ventoy stage %s failed", name);
  return err;
}

static grub_err_t
ventoy_boot_ready (const char *name)
{
  if (grub_command_find (name))
    return GRUB_ERR_NONE;
  /* GRUB's user-facing "chainloader" command is supplied by chain.mod. */
  if (!grub_dl_load (grub_strcmp (name, "chainloader") == 0 ? "chain" : name))
    return grub_errno;
  if (!grub_command_find (name))
    return grub_error (GRUB_ERR_FILE_NOT_FOUND, "GRUB command %s unavailable", name);
  return GRUB_ERR_NONE;
}

/* A regular GRUB disk is not necessarily an official Ventoy disk.
   The legacy EFI consumer nevertheless needs its physical MBR/GPT fields
   to identify the *same* backing disk it will read through EFI Block I/O.
   Do not call vt_load_part_table here: that command enforces the original
   Ventoy partition layout and enters an interactive loop on failure. */
static grub_err_t
ventoy_boot_source_disk (const char *device)
{
  char *disk_name = grub_strdup (device);
  char *part;
  grub_disk_t disk = NULL;
  ventoy_gpt_info *table = NULL;
  grub_err_t err = GRUB_ERR_NONE;

  if (!disk_name)
    return grub_errno;
  part = grub_strchr (disk_name, ',');
  if (part)
    *part = 0;
  disk = grub_disk_open (disk_name);
  if (!disk)
    {
      err = grub_errno;
      goto out;
    }
  /* The legacy EFI consumer reads exactly 512 bytes at disk LBA zero.
     Do not silently accept a geometry which that consumer cannot read. */
  if (disk->partition || disk->log_sector_size != GRUB_DISK_SECTOR_BITS ||
      disk->total_sectors == GRUB_DISK_SIZE_UNKNOWN)
    {
      err = grub_error (GRUB_ERR_NOT_IMPLEMENTED_YET,
                        "Ventoy EFI consumer requires a 512-byte physical disk");
      goto out;
    }

  table = grub_zalloc (sizeof (*table));
  if (!table)
    {
      err = grub_errno;
      goto out;
    }
  err = grub_disk_read (disk, 0, 0, sizeof (*table), table);
  if (err)
    goto out;
  if (table->MBR.Byte55 != 0x55 || table->MBR.ByteAA != 0xaa)
    {
      err = grub_error (GRUB_ERR_BAD_PART_TABLE,
                        "Ventoy source disk does not have a valid MBR signature");
      goto out;
    }

  /* GRUB checked the filesystem path and partition before this point.
     This marker tells the old EFI consumer that the direct-boot path
     performed its own checks, not that this is an official Ventoy USB. */
  err = grub_env_set ("VTOY_CHKDEV_RESULT_STRING", "0");
  if (!err)
    err = grub_env_export ("VTOY_CHKDEV_RESULT_STRING");
  if (err)
    goto out;

  grub_free (g_ventoy_part_info);
  g_ventoy_part_info = table;
  table = NULL;
  grub_dprintf ("ventoyboot", "source disk %s loaded (%llu sectors)\n",
                disk_name, (unsigned long long) disk->total_sectors);

out:
  if (disk)
    grub_disk_close (disk);
  grub_free (table);
  grub_free (disk_name);
  return err;
}

static int
ventoy_boot_dir_iter (const char *name __attribute__ ((unused)),
                       const struct grub_dirhook_info *info __attribute__ ((unused)),
                       void *data __attribute__ ((unused)))
{
  return 1;
}

static int
ventoy_boot_directory_exists (const char *path)
{
  grub_device_t dev;
  grub_fs_t fs;
  int exists = 0;
  dev = grub_device_open ("loop");
  if (!dev)
    goto out;
  fs = grub_fs_probe (dev);
  if (fs && fs->fs_dir && fs->fs_dir (dev, path, ventoy_boot_dir_iter, NULL) == GRUB_ERR_NONE)
    exists = 1;
  grub_device_close (dev);
out:
  grub_errno = GRUB_ERR_NONE;
  return exists;
}

/* Classify the ISO without touching the caller's loopback devices. The
   public Ventoy command remains oblivious to its frontend (menu, CLI, etc). */
static grub_err_t
ventoy_boot_is_windows (const char *image, int *windows)
{
  static const char *const markers[] = {
    "(vtoyprobe)/EFI/MICROSOFT/BOOT/BCD",
    "(vtoyprobe)/efi/microsoft/boot/bcd",
    "(vtoyprobe)/BOOT/BCD",
    "(vtoyprobe)/boot/bcd",
    "(vtoyprobe)/SOURCES/BOOT.WIM",
    "(vtoyprobe)/sources/boot.wim",
    "(vtoyprobe)/BOOTMGR",
    "(vtoyprobe)/bootmgr"
  };
  char *mount[] = { (char *) "vtoyprobe", (char *) image };
  char *unmount[] = { (char *) "-d", (char *) "vtoyprobe" };
  grub_disk_t existing;
  grub_err_t err;
  unsigned i;

  *windows = 0;
  existing = grub_disk_open ("vtoyprobe");
  if (existing)
    {
      grub_disk_close (existing);
      return grub_error (GRUB_ERR_BAD_ARGUMENT,
                         "loopback device 'vtoyprobe' is already in use");
    }
  grub_errno = GRUB_ERR_NONE;
  err = ventoy_boot_ready ("loopback");
  if (err)
    return err;
  err = ventoy_boot_run ("loopback", 2, mount);
  if (err)
    return err;

  for (i = 0; i < sizeof (markers) / sizeof (markers[0]); i++)
    if (ventoy_boot_file_exists (markers[i]))
      {
        *windows = 1;
        break;
      }

  err = ventoy_boot_run ("loopback", 2, unmount);
  return err;
}

/* Extract enough ISO boot metadata for Linux without requiring Ventoy's
   2800-line menu script. Distro-specific overrides remain with the engine. */
static grub_err_t
ventoy_boot_prepare_linux (const char *image, const char *device,
                           const char *relative, const char *runtime)
{
  char *sector_args[] = { (char *) image };
  char *cpio_args[] = { (char *) runtime, (char *) relative,
                        (char *) device,
#ifdef VTOY_BOOT_LEGACY
                        /* Official legacy flow uses the 32-bit hook
                           busybox on i386-pc (ventoy_iso_busybox_ver). */
                        (char *) "busybox=32" };
#else
                        (char *) "busybox=64" };
#endif
  char *loop_args[] = { (char *) "loop", (char *) image };
  char *parse_args[] = { (char *) "dir", NULL };
  char *index_args[] = { (char *) "vtoy_boot_initrd_index" };
  char *replace_args[] = { NULL, NULL };
  const char *index;
  grub_err_t err;
  int mounted = 0;

  err = ventoy_boot_run ("vt_img_sector", 1, sector_args);
  if (err)
    return err;
  err = ventoy_boot_run ("vt_load_cpio", 4, cpio_args);
  if (err)
    return err;

  /* ventoy_linux.c currently uses the historical "(loop)" device name.
     Do not steal an already-mounted user's loopback device. */
  {
    grub_disk_t existing = grub_disk_open ("loop");
    if (existing)
      {
        grub_disk_close (existing);
        return grub_error (GRUB_ERR_BAD_ARGUMENT,
                           "loopback device 'loop' is already in use");
      }
    grub_errno = GRUB_ERR_NONE;
  }
  if ((err = ventoy_boot_ready ("loopback")) != GRUB_ERR_NONE)
    return err;
  err = ventoy_boot_run ("loopback", 2, loop_args);
  if (err)
    return err;
  mounted = 1;

  err = ventoy_boot_run ("vt_linux_clear_initrd", 0, NULL);
  if (err)
    goto out;

  if (ventoy_boot_file_exists ("(loop)/sources/boot.wim")
      || ventoy_boot_file_exists ("(loop)/bootmgr")
      || ventoy_boot_file_exists ("(loop)/efi/microsoft/boot/bcd"))
    {
      err = grub_error (GRUB_ERR_NOT_IMPLEMENTED_YET,
                        "Windows ISO requires a separate, validated boot path");
      goto out;
    }

#ifdef VTOY_BOOT_LEGACY
  /* Official legacy_linux_menu_func parses isolinux/syslinux configs
     for initrd locations (Alpine etc. have no grub.cfg initrd entry
     usable from BIOS); EFI keeps the grub/loader parsing below. */
  {
    static const char *const isolinux_dirs[] = {
      "/isolinux", "/boot/isolinux", "/boot/x86_64/loader",
      "/syslinux", "/boot/syslinux"
    };
    unsigned di;
    for (di = 0; di < sizeof (isolinux_dirs) / sizeof (isolinux_dirs[0]); di++)
      if (ventoy_boot_directory_exists (isolinux_dirs[di]))
        {
          char *iso_dir = grub_xasprintf ("(loop)%s/", isolinux_dirs[di]);
          if (!iso_dir)
            {
              err = grub_errno;
              goto out;
            }
          err = ventoy_boot_run ("vt_linux_parse_initrd_isolinux", 1,
                                 &iso_dir);
          grub_free (iso_dir);
          if (err)
            goto out;
        }
  }
#endif
  if (ventoy_boot_directory_exists ("/loader/entries"))
    parse_args[1] = (char *) "(loop)/loader/entries/";
  else if (ventoy_boot_directory_exists ("/boot/grub"))
    parse_args[1] = (char *) "(loop)/boot/grub/";
  if (parse_args[1])
    {
      err = ventoy_boot_run ("vt_linux_parse_initrd_grub", 2, parse_args);
      if (err)
        goto out;
    }

  err = ventoy_boot_run ("vt_linux_locate_initrd", 0, NULL);
  if (err)
    goto out;

  if (parse_args[1] &&
      grub_strcmp (parse_args[1], "(loop)/loader/entries/") == 0)
    {
      err = ventoy_boot_run ("vt_linux_get_main_initrd_index", 1, index_args);
      if (err)
        goto out;
      index = grub_env_get ("vtoy_boot_initrd_index");
      if (index && ventoy_boot_directory_exists ("/arch"))
        {
          const char *replacement = NULL;
          if (ventoy_boot_file_exists ("(loop)/arch/boot/x86_64/archiso.img"))
            replacement = "EFI\\archiso\\archiso.img";
          else if (ventoy_boot_file_exists ("(loop)/arch/boot/x86_64/initramfs-linux.img"))
            replacement = "arch\\boot\\x86_64\\initramfs-linux.img";
          if (replacement)
            {
              replace_args[0] = (char *) index;
              replace_args[1] = (char *) replacement;
              err = ventoy_boot_run ("vt_add_replace_file", 2, replace_args);
              if (err)
                goto out;
            }
        }
    }
out:
  if (mounted)
    {
      char *close_args[] = { (char *) "-d", (char *) "loop" };
      grub_err_t close_err = ventoy_boot_run ("loopback", 2, close_args);
      if (!err)
        err = close_err;
    }
  if (err)
    ventoy_boot_run ("vt_linux_clear_initrd", 0, NULL);
  return err;
}

/* Build the Windows/WIM chain through the historical Ventoy engine.
   The EFI consumer and all caller-facing GRUB APIs remain unchanged. */
static grub_err_t
ventoy_boot_prepare_windows (const char *image, const char *relative,
                             const char *runtime, int *udf)
{
  static const char *const bcd_paths[] = {
    "(loop)/EFI/MICROSOFT/BOOT/BCD",
    "(loop)/efi/microsoft/boot/bcd",
    "(loop)/BOOT/BCD",
    "(loop)/boot/bcd"
  };
  static const char *const fallback_wims[] = {
    "/BOOT/BOOT.WIM", "/SOURCES/BOOT.WIM",
    "/boot/boot.wim", "/sources/boot.wim"
  };
  char *image_args[] = { (char *) image };
  char *mount[] = { (char *) "loop", (char *) image };
  char *unmount[] = { (char *) "-d", (char *) "loop" };
  char *count_args[] = { (char *) "vtoy_direct_wim_count" };
  char *locate_args[] = { (char *) "(loop)", (char *) relative };
  grub_disk_t existing;
  grub_err_t err;
  const char *count;
  unsigned i;
  int mounted = 0;
  int found = 0;

  err = ventoy_boot_run ("vt_windows_reset", 0, NULL);
  if (err)
    return err;
  err = grub_env_set ("vtoy_path", runtime);
  if (err)
    return err;
  err = ventoy_boot_run ("vt_img_sector", 1, image_args);
  if (err)
    return err;

  existing = grub_disk_open ("loop");
  if (existing)
    {
      grub_disk_close (existing);
      return grub_error (GRUB_ERR_BAD_ARGUMENT,
                         "loopback device 'loop' is already in use");
    }
  grub_errno = GRUB_ERR_NONE;
  err = ventoy_boot_ready ("loopback");
  if (err)
    return err;
  err = ventoy_boot_run ("loopback", 2, mount);
  if (err)
    return err;
  mounted = 1;

  /* vt_is_udf deliberately returns 1 for an ordinary ISO9660 image.
     Its result is a predicate, not a fatal GRUB command failure. */
  err = grub_command_execute ("vt_is_udf", 1, image_args);
  if (err != GRUB_ERR_NONE && err != 1)
    goto out;
  *udf = (err == GRUB_ERR_NONE);
  grub_errno = GRUB_ERR_NONE;
  err = grub_env_set ("ventoy_fs_probe", *udf ? "udf" : "iso9660");
  if (err)
    goto out;

  for (i = 0; i < sizeof (bcd_paths) / sizeof (bcd_paths[0]); i++)
    if (ventoy_boot_file_exists (bcd_paths[i]))
      {
        char *args[] = { (char *) "bcd", (char *) bcd_paths[i] };
        err = ventoy_boot_run ("vt_windows_collect_wim_patch", 2, args);
        if (err)
          goto out;
        break;
      }

  err = ventoy_boot_run ("vt_windows_count_wim_patch", 1, count_args);
  if (err)
    goto out;
  count = grub_env_get ("vtoy_direct_wim_count");

  /* The original Windows menu falls back to boot.wim if an existing BCD
     does not enumerate a patchable WinPE image. */
  if (!count || grub_strtoul (count, NULL, 10) == 0)
    for (i = 0; i < sizeof (fallback_wims) / sizeof (fallback_wims[0]); i++)
      {
        char *path = grub_xasprintf ("(loop)%s", fallback_wims[i]);
        if (!path)
          {
            err = grub_errno;
            goto out;
          }
        if (ventoy_boot_file_exists (path))
          {
            char *args[] = { (char *) "wim", (char *) fallback_wims[i] };
            err = ventoy_boot_run ("vt_windows_collect_wim_patch", 2, args);
            found = 1;
          }
        grub_free (path);
        if (err || found)
          break;
      }
  if (err)
    goto out;

  if (found)
    {
      err = ventoy_boot_run ("vt_windows_count_wim_patch", 1, count_args);
      if (err)
        goto out;
      count = grub_env_get ("vtoy_direct_wim_count");
    }
  grub_dprintf ("ventoyboot", "Windows image fs=%s WIM candidates=%s\n",
                *udf ? "udf" : "iso9660", count ? count : "0");

  if (count && grub_strtoul (count, NULL, 10) != 0)
    err = ventoy_boot_run ("vt_windows_locate_wim_patch", 2, locate_args);
out:
  if (mounted)
    {
      grub_err_t close_err = ventoy_boot_run ("loopback", 2, unmount);
      if (!err)
        err = close_err;
    }
  return err;
}

/* Both OS paths publish the original Ventoy chain through the same EFI
   consumer. Only the chain producer and consumer arguments differ. */
#ifdef VTOY_BOOT_CONSUMER
/* The newer EFI consumer accepts its ISO filesystem driver from runtime
   memory. Reuse vt_load_file_to_mem so Runtime need not be on the ISO disk
   or on a filesystem readable by firmware. */
static grub_err_t
ventoy_boot_prepare_isoefi_driver (const char *runtime, int udf)
{
  char *path = grub_xasprintf ("%s/%s_%s.efi", runtime,
                              udf ? "udf" : "iso9660", VTOY_BOOT_ISO_ARCH);
  char *args[] = { (char *) "nodecompress", path,
                   (char *) "vtoy_isoefi_mem" };
  grub_err_t err;

  if (!path)
    return grub_errno;
  err = ventoy_boot_run ("vt_load_file_to_mem", 3, args);
  grub_free (path);
  if (err)
    return err;
  if (!grub_env_get ("vtoy_isoefi_mem_addr") ||
      !grub_env_get ("vtoy_isoefi_mem_size"))
    return grub_error (GRUB_ERR_BAD_ARGUMENT, "Ventoy ISO EFI driver missing");
  err = grub_env_export ("vtoy_isoefi_mem_addr");
  if (!err)
    err = grub_env_export ("vtoy_isoefi_mem_size");
  return err;
}

static void
ventoy_boot_release_isoefi_driver (void)
{
  const char *address = grub_env_get ("vtoy_isoefi_mem_addr");
  const char *size = grub_env_get ("vtoy_isoefi_mem_size");

  if (address && size)
    {
      grub_efi_physical_address_t buffer = grub_strtoull (address, NULL, 16);
      grub_efi_uintn_t pages =
        GRUB_EFI_BYTES_TO_PAGES (grub_strtoull (size, NULL, 10));
      if (buffer && pages)
        grub_efi_free_pages (buffer, pages);
    }
  grub_env_unset ("vtoy_isoefi_mem_addr");
  grub_env_unset ("vtoy_isoefi_mem_size");
}
#endif

static grub_err_t __attribute__ ((unused))
ventoy_boot_launch_efi (const char *runtime, int windows, int udf)
{
#ifdef VTOY_BOOT_CONSUMER
  char *acpi_args[] = { NULL, (char *) "2048" };
  char *args[6] = { NULL };
  char *memory_arg = NULL;
  char *isoefi_arg = NULL;
  const char *address = grub_env_get ("vtoy_chain_mem_addr");
  const char *size = grub_env_get ("vtoy_chain_mem_size");
  const char *param = grub_env_get ("env_param");
  const char *mode = grub_env_get ("LoadIsoEfiDriver");
  int needs_isoefi = !windows || (mode && grub_strcmp (mode, "on") == 0);
  grub_err_t err;

  /* A previous invocation must never leak its EFI driver pointer here. */
  grub_env_unset ("vtoy_isoefi_mem_addr");
  grub_env_unset ("vtoy_isoefi_mem_size");
  if (!address || !*address || !size || !*size || !param || !*param)
    return grub_error (GRUB_ERR_BAD_ARGUMENT, "Ventoy chain data missing");

  args[0] = grub_xasprintf ("%s/%s", runtime, VTOY_BOOT_CONSUMER);
  args[1] = grub_xasprintf ("env_param=%s", param);
  memory_arg = grub_xasprintf ("mem:%s:size:%s", address, size);
  if (windows)
    isoefi_arg = grub_xasprintf ("isoefi=%s", mode ? mode : "");
  if (!args[0] || !args[1] || !memory_arg || (windows && !isoefi_arg))
    {
      err = grub_errno;
      goto out;
    }
  args[2] = windows ? isoefi_arg : (char *) "isoefi=on";
  args[3] = windows ? (char *) (udf ? "iso_udf" : "iso_fat")
                    : (char *) VTOY_BOOT_FIRSTTRY;
  args[4] = windows ? memory_arg : (char *) "iso_fat";
  args[5] = windows ? NULL : memory_arg;

  acpi_args[0] = (char *) address;
  err = ventoy_boot_ready ("acpi");
  if (err)
    goto out;
  err = ventoy_boot_run ("vt_acpi_param", 2, acpi_args);
  if (err)
    goto out;
  if (needs_isoefi)
    {
      err = ventoy_boot_prepare_isoefi_driver (runtime, windows && udf);
      if (err)
        goto out;
    }
  /* Re-assert right before chainloading the consumer: it checks
     VTOY_CHKDEV_RESULT_STRING == "0" via the env_param callback. */
  grub_env_set ("VTOY_CHKDEV_RESULT_STRING", "0");
  grub_env_export ("VTOY_CHKDEV_RESULT_STRING");
  err = ventoy_boot_ready ("chainloader");
  if (err)
    goto out;
  grub_dprintf ("ventoyboot", "EFI %s consumer %s\n",
                windows ? "Windows" : "Linux", args[0]);
  err = ventoy_boot_run ("chainloader", windows ? 5 : 6, args);
  if (err)
    goto out;
  err = ventoy_boot_run ("boot", 0, NULL);
  if (!err)
    err = grub_error (GRUB_ERR_BAD_OS,
                      "Ventoy EFI consumer returned to GRUB");
out:
  ventoy_boot_release_isoefi_driver ();
  grub_free (args[0]);
  grub_free (args[1]);
  grub_free (isoefi_arg);
  grub_free (memory_arg);
  return err;
#else
  (void) runtime;
  (void) windows;
  (void) udf;
  return grub_error (GRUB_ERR_NOT_IMPLEMENTED_YET,
                     "one-command Ventoy boot is not supported on this architecture");
#endif
}

/* Legacy BIOS finish: official Ventoy legacy chain. The vt_* engine has
   already built the chain data in memory (vtoy_chain_mem_addr/size);
   linux16 loads ipxe.krn, which installs the INT13 virtual CD/disk
   and boots the image's El Torito / MBR boot code. ventoy_compatible
   is NO here, so no "ibft" argument (official cfg only adds ibft for
   compatible mode). acpi_size: "2048" ISO, "512" raw disk, NULL wim
   (official wim_common_menuentry skips vt_acpi_param). */
static grub_err_t __attribute__ ((unused))
ventoy_boot_launch_legacy (const char *runtime, const char *acpi_size,
                           int raw_disk)
{
#ifdef VTOY_BOOT_LEGACY
  const char *address = grub_env_get ("vtoy_chain_mem_addr");
  const char *size = grub_env_get ("vtoy_chain_mem_size");
  const char *no_acpi = grub_env_get ("VTOY_PARAM_NO_ACPI");
  char *kernel = NULL, *mem_arg = NULL;
  char *args[5] = { NULL };
  int nargs = 0;
  grub_err_t err;

  if (!address || !*address || !size || !*size)
    return grub_error (GRUB_ERR_BAD_ARGUMENT, "Ventoy chain data missing");

  if (acpi_size && !(no_acpi && grub_strcmp (no_acpi, "1") == 0))
    {
      char *acpi_args[] = { (char *) address, (char *) acpi_size };
      err = ventoy_boot_ready ("acpi");
      if (err)
        return err;
      err = ventoy_boot_run ("vt_acpi_param", 2, acpi_args);
      if (err)
        return err;
    }

  kernel = grub_xasprintf ("%s/ipxe.krn", runtime);
  mem_arg = grub_xasprintf ("mem:%s:size:%s", address, size);
  if (!kernel || !mem_arg)
    {
      err = grub_errno;
      goto out;
    }
  args[nargs++] = kernel;
  if (raw_disk)
    {
      /* Official vtoyboot_common_func legacy raw-disk arguments. */
      args[nargs++] = (char *) "bios80";
      args[nargs++] = (char *) "sector512";
    }
  args[nargs++] = mem_arg;

  grub_env_set ("VTOY_CHKDEV_RESULT_STRING", "0");
  grub_env_export ("VTOY_CHKDEV_RESULT_STRING");
  err = ventoy_boot_ready ("linux16");
  if (err)
    goto out;
  grub_dprintf ("ventoyboot", "Legacy ipxe.krn %s\n", mem_arg);
  grub_printf ("Booting via Ventoy Legacy (ipxe.krn) ...\n");
  err = ventoy_boot_run ("linux16", nargs, args);
  if (err)
    goto out;
  err = ventoy_boot_run ("boot", 0, NULL);
  if (!err)
    err = grub_error (GRUB_ERR_BAD_OS, "Ventoy Legacy ipxe.krn returned to GRUB");
out:
  grub_free (kernel);
  grub_free (mem_arg);
  return err;
#else
  (void) runtime;
  (void) acpi_size;
  (void) raw_disk;
  return grub_error (GRUB_ERR_NOT_IMPLEMENTED_YET,
                     "Ventoy Legacy boot requires i386-pc (Legacy BIOS)");
#endif
}

static grub_err_t
ventoy_boot_consume_linux (const char *image, const char *runtime)
{
  char *args[] = { (char *) image };
  grub_err_t err = ventoy_boot_run ("vt_linux_chain_data", 1, args);
  if (err)
    return err;
#ifdef VTOY_BOOT_LEGACY
  return ventoy_boot_launch_legacy (runtime, "2048", 0);
#else
  return ventoy_boot_launch_efi (runtime, 0, 0);
#endif
}

static grub_err_t
ventoy_boot_consume_windows (const char *image, const char *runtime, int udf)
{
  char *args[] = { (char *) image };
  const char *address;
  const char *size;
  ventoy_chain_head *chain;
  grub_err_t err = ventoy_boot_run ("vt_windows_chain_data", 1, args);

  if (err)
    return err;
  address = grub_env_get ("vtoy_chain_mem_addr");
  size = grub_env_get ("vtoy_chain_mem_size");
  if (address && size)
    {
      chain = (ventoy_chain_head *) (grub_addr_t) grub_strtoul (address, NULL, 16);
      if (chain)
        {
          grub_dprintf ("ventoyboot", "Windows chain bytes=%s\n", size);
          grub_dprintf ("ventoyboot", "Windows chain override=%u\n",
                        chain->override_chunk_num);
          grub_dprintf ("ventoyboot", "Windows chain virt=%llu udf=%u\n",
                        (unsigned long long) chain->virt_img_size_in_bytes,
                        chain->os_param.vtoy_reserved[3]);
        }
    }
#ifdef VTOY_BOOT_LEGACY
  (void) udf;
  return ventoy_boot_launch_legacy (runtime, "2048", 0);
#else
  return ventoy_boot_launch_efi (runtime, 1, udf);
#endif
}


/* ---- WIM / raw-disk / VHDX support (official Ventoy flows) ----
 * The one-command entry originally accepted ISO only. Official Ventoy
 * boots the other types through different vt_* engine sequences (see
 * ventoy grub.cfg wim_common_menuentry / vtoyboot_common_func /
 * vhdboot_common_func); replicate those here:
 *   .wim          vt_load_wimboot(plugin) + vt_wim_check_bootable +
 *                 vt_wim_chain_data, chainload consumer with mem: chain.
 *                 Needs the official ventoy_wimboot.img plugin (contains
 *                 Microsoft bootmgr/BCD/boot.sdi, not bundled by Ventoy
 *                 either) in /ventoy on a real partition.
 *   .img/.vhd/    vt_get_vtoy_type + vt_img_sector + vt_raw_chain_data,
 *   .vdi/.vtoy    chainload consumer sector512 with mem: chain; the
 *                 consumer presents the file as a virtual disk.
 *   .vhdx         vt_load_vhdboot(plugin) + vt_patch_vhdboot, chainload
 *                 consumer memdisk with the patched template. Needs the
 *                 official ventoy_vhdboot.img plugin in /ventoy.
 * Plugins must live on a real partition: vt_load_wimboot dereferences
 * file->device->disk->partition, so a memdisk copy would crash. */

enum ventoy_boot_type
{
  VTOY_BOOT_ISO,
  VTOY_BOOT_WIM,
  VTOY_BOOT_RAW,
  VTOY_BOOT_VHDX
};

struct ventoy_boot_plugin_search
{
  const char *name;
  char *path;
};

static int
ventoy_boot_find_plugin_cb (const char *name, void *data)
{
  struct ventoy_boot_plugin_search *search = data;
  char *path = grub_xasprintf ("(%s)/ventoy/%s", name, search->name);
  if (!path)
    return 1;
  if (ventoy_boot_file_exists (path))
    {
      search->path = path;
      return 1;
    }
  grub_free (path);
  return 0;
}

static char *
ventoy_boot_find_plugin (const char *name, const char *device,
                         const char *runtime)
{
  struct ventoy_boot_plugin_search search = { name, NULL };
  char *path;

  path = grub_xasprintf ("(%s)/ventoy/%s", device, name);
  if (path && ventoy_boot_file_exists (path))
    return path;
  grub_free (path);

  /* Runtime dir counts only when it is on a real partition. */
  if (runtime && grub_strncmp (runtime, "(memdisk)", 9) != 0)
    {
      path = grub_xasprintf ("%s/%s", runtime, name);
      if (path && ventoy_boot_file_exists (path))
        return path;
      grub_free (path);
    }

  grub_device_iterate (ventoy_boot_find_plugin_cb, &search);
  grub_errno = GRUB_ERR_NONE;
  return search.path;
}

/* Chainload the EFI consumer with an already-built chain in memory.
 * mode: 0 = wim, 1 = raw sector512, 2 = vhdx memdisk template. */
static grub_err_t
ventoy_boot_launch_chain (const char *runtime, const char *device,
                          int mode)
{
#ifdef VTOY_BOOT_LEGACY
  (void) device;
  if (mode == 0)
    /* Standalone WIM: official wim_common_menuentry legacy path
       (vt_load_wimboot plugin already filled the wimiso chunk). */
    return ventoy_boot_launch_legacy (runtime, NULL, 0);
  if (mode == 1)
    /* Raw img/vhd/vdi: bios80 sector512 virtual disk. */
    return ventoy_boot_launch_legacy (runtime, "512", 1);
  /* VHDX: official vhdboot_common_func legacy path boots the patched
     template through memdisk as an ISO. */
  {
    const char *address = grub_env_get ("vtoy_vhd_buf_addr");
    const char *size = grub_env_get ("vtoy_vhd_buf_size");
    char *kernel = NULL, *mem_arg = NULL;
    grub_err_t err;
    if (!address || !*address || !size || !*size)
      return grub_error (GRUB_ERR_BAD_ARGUMENT, "Ventoy chain data missing");
    kernel = grub_xasprintf ("%s/memdisk", runtime);
    mem_arg = grub_xasprintf ("mem:%s:size:%s", address, size);
    if (!kernel || !mem_arg)
      {
        err = grub_errno;
        goto vhdx_out;
      }
    err = ventoy_boot_ready ("linux16");
    if (!err)
      {
        char *kargs[] = { kernel, (char *) "iso", (char *) "raw" };
        char *iargs[] = { mem_arg };
        err = ventoy_boot_run ("linux16", 3, kargs);
        if (!err)
          err = ventoy_boot_run ("initrd16", 1, iargs);
        if (!err)
          err = ventoy_boot_run ("boot", 0, NULL);
        if (!err)
          err = grub_error (GRUB_ERR_BAD_OS,
                            "Ventoy Legacy memdisk returned to GRUB");
      }
  vhdx_out:
    grub_free (kernel);
    grub_free (mem_arg);
    return err;
  }
#elif defined (VTOY_BOOT_CONSUMER)
  const char *addr_name = (mode == 2) ? "vtoy_vhd_buf_addr"
                                      : "vtoy_chain_mem_addr";
  const char *size_name = (mode == 2) ? "vtoy_vhd_buf_size"
                                      : "vtoy_chain_mem_size";
  const char *address = grub_env_get (addr_name);
  const char *size = grub_env_get (size_name);
  const char *param = grub_env_get ("env_param");
  const char *isoefi = grub_env_get ("LoadIsoEfiDriver");
  char *consumer = NULL, *env_arg = NULL, *mem_arg = NULL, *isoefi_arg = NULL;
  char *args[6] = { NULL };
  grub_err_t err;

  if (!address || !*address || !size || !*size || !param || !*param)
    return grub_error (GRUB_ERR_BAD_ARGUMENT, "Ventoy chain data missing");

  consumer = grub_xasprintf ("%s/%s", runtime, VTOY_BOOT_CONSUMER);
  env_arg = grub_xasprintf ("env_param=%s", param);
  if (mode == 2)
    {
      /* a1ive GRUB chainloader aborts "unaligned pointer" on the
         vhdboot template buffer; hand it a page-aligned copy. */
      grub_uint64_t addr = grub_strtoull (address, NULL, 0);
      grub_uint64_t sz = grub_strtoull (size, NULL, 0);
      char *raw = grub_malloc ((grub_size_t) sz + 4096);
      if (!raw)
        return grub_errno;
      char *aligned = (char *) (((grub_addr_t) raw + 4095) & ~4095);
      grub_memcpy (aligned, (void *) (grub_addr_t) addr, (grub_size_t) sz);
      mem_arg = grub_xasprintf ("mem:0x%lx:size:%s",
                                (unsigned long) (grub_addr_t) aligned, size);
    }
  else
    mem_arg = grub_xasprintf ("mem:%s:size:%s", address, size);
  isoefi_arg = grub_xasprintf ("isoefi=%s", isoefi ? isoefi : "");
  if (!consumer || !env_arg || !mem_arg || !isoefi_arg)
    {
      err = grub_errno;
      goto out;
    }

  if (mode == 1)
    {
      char *acpi_args[] = { (char *) address, (char *) "512" };
      err = ventoy_boot_ready ("acpi");
      if (err)
        goto out;
      err = ventoy_boot_run ("vt_acpi_param", 2, acpi_args);
      if (err)
        goto out;
      args[0] = consumer;
      args[1] = (char *) "sector512";
      args[2] = env_arg;
      args[3] = mem_arg;
    }
  else if (mode == 2)
    {
      args[0] = consumer;
      args[1] = (char *) "memdisk";
      args[2] = env_arg;
      args[3] = isoefi_arg;
      args[4] = mem_arg;
    }
  else
    {
      args[0] = consumer;
      args[1] = env_arg;
      args[2] = isoefi_arg;
      args[3] = mem_arg;
    }

  /* Official menuentries set root to the image partition before
     chainloading the consumer. */
  if (device && *device)
    grub_env_set ("root", device);
  grub_env_set ("VTOY_CHKDEV_RESULT_STRING", "0");
  grub_env_export ("VTOY_CHKDEV_RESULT_STRING");
  err = ventoy_boot_ready ("chainloader");
  if (err)
    goto out;
  err = ventoy_boot_run ("chainloader", mode == 2 ? 5 : 4, args);
  if (err)
    goto out;
  err = ventoy_boot_run ("boot", 0, NULL);
  if (!err)
    err = grub_error (GRUB_ERR_BAD_OS, "Ventoy EFI consumer returned to GRUB");
out:
  grub_free (consumer);
  grub_free (env_arg);
  grub_free (mem_arg);
  grub_free (isoefi_arg);
  return err;
#else
  (void) runtime;
  (void) device;
  (void) mode;
  return grub_error (GRUB_ERR_NOT_IMPLEMENTED_YET,
                     "one-command Ventoy boot is not supported on this architecture");
#endif
}

static grub_err_t
ventoy_boot_wim (const char *image, const char *device, const char *runtime)
{
  char *plugin = ventoy_boot_find_plugin ("ventoy_wimboot.img", device,
                                          runtime);
  char *load_args[] = { plugin };
  char *image_args[] = { (char *) image };
  grub_err_t err;

  if (!plugin)
    return grub_error (GRUB_ERR_FILE_NOT_FOUND,
                       "ventoy_wimboot.img plugin not found; put the "
                       "official wimboot plugin in /ventoy on a partition");
  grub_printf ("Ventoy wimboot plugin: %s\n", plugin);
  err = ventoy_boot_run ("vt_load_wimboot", 1, load_args);
  grub_free (plugin);
  if (err)
    return err;
  if (!g_wimboot_enable)
    return grub_error (GRUB_ERR_BAD_FILE_TYPE,
                       "ventoy_wimboot.img plugin failed to load");
  if (grub_command_execute ("vt_wim_check_bootable", 1, image_args) != 0)
    {
      grub_errno = GRUB_ERR_NONE;
      return grub_error (GRUB_ERR_BAD_FILE_TYPE,
                         "not a bootable WIM file (no boot index)");
    }
  err = ventoy_boot_run ("vt_wim_chain_data", 1, image_args);
  if (err)
    return err;
  return ventoy_boot_launch_chain (runtime, device, 0);
}

static grub_err_t
ventoy_boot_raw (const char *image, const char *device,
                 const char *runtime)
{
  char *type_args[] = { (char *) image, (char *) "vtoy_boot_type",
                        (char *) "vtoy_boot_part", (char *) "vtoy_boot_alt" };
  char *image_args[] = { (char *) image };
  const char *type;
  grub_err_t err;

  err = ventoy_boot_run ("vt_get_vtoy_type", 4, type_args);
  if (err)
    return err;
  type = grub_env_get ("vtoy_boot_type");
  if (!type || grub_strcmp (type, "unknown") == 0)
    return grub_error (GRUB_ERR_BAD_FILE_TYPE,
                       "not a raw/VHD/VDI disk image (no MBR signature)");
  grub_printf ("Ventoy raw disk type: %s\n", type);
  err = ventoy_boot_run ("vt_img_sector", 1, image_args);
  if (err)
    return err;
  err = ventoy_boot_run ("vt_raw_chain_data", 1, image_args);
  if (err)
    return err;
  return ventoy_boot_launch_chain (runtime, device, 1);
}

static grub_err_t
ventoy_boot_vhdx (const char *image, const char *device, const char *runtime)
{
  char *plugin = ventoy_boot_find_plugin ("ventoy_vhdboot.img", device,
                                          runtime);
  char *load_args[] = { plugin };
  char *patch_args[] = { (char *) image };
  grub_err_t err;

  if (!plugin)
    return grub_error (GRUB_ERR_FILE_NOT_FOUND,
                       "ventoy_vhdboot.img plugin not found; put the "
                       "official vhdboot plugin in /ventoy on a partition");
  grub_printf ("Ventoy vhdboot plugin: %s\n", plugin);
  err = ventoy_boot_run ("vt_load_vhdboot", 1, load_args);
  grub_free (plugin);
  if (err)
    return err;
  if (!g_vhdboot_enable)
    return grub_error (GRUB_ERR_BAD_FILE_TYPE,
                       "ventoy_vhdboot.img plugin failed to load");
  err = ventoy_boot_run ("vt_patch_vhdboot", 1, patch_args);
  if (err)
    return err;
  if (!grub_env_get ("vtoy_vhd_buf_addr"))
    return grub_error (GRUB_ERR_BAD_FILE_TYPE,
                       "vt_patch_vhdboot produced no template (bad VHDX?)");
  return ventoy_boot_launch_chain (runtime, device, 2);
}

grub_err_t
ventoy_boot_command (grub_command_t cmd __attribute__ ((unused)),
                     int argc, char **argv)
{
  const char *runtime_arg = NULL;
  const char *image = NULL;
  char *device = NULL, *relative = NULL, *runtime = NULL;
  grub_file_t file = NULL;
  grub_err_t err = GRUB_ERR_NONE;
  const char *ext;
  unsigned i;
  int check_only = 0;
  int windows = 0;
  enum ventoy_boot_type type = VTOY_BOOT_ISO;
  int udf = 0;

  for (i = 0; i < (unsigned) argc; i++)
    {
      if (grub_strcmp (argv[i], "--check") == 0)
        check_only = 1;
      else if (grub_strncmp (argv[i], "--runtime=", 10) == 0)
        runtime_arg = argv[i] + 10;
      else if (!image && argv[i][0] != '-')
        image = argv[i];
      else
        return grub_error (GRUB_ERR_BAD_ARGUMENT,
                           "usage: ventoy [--check] [--runtime=DIR] (device)/image.{iso,wim,img,vhd,vhdx}");
    }
  if (!image || image[0] != '(' || !grub_strchr (image, ')'))
    return grub_error (GRUB_ERR_BAD_ARGUMENT,
                       "ventoy requires an explicit (device)/image path");
  ext = grub_strrchr (image, '.');
  if (!ext)
    return grub_error (GRUB_ERR_BAD_FILE_TYPE,
                       "ventoy: image has no extension");
  if (grub_strcasecmp (ext, ".iso") == 0)
    type = VTOY_BOOT_ISO;
  else if (grub_strcasecmp (ext, ".wim") == 0)
    type = VTOY_BOOT_WIM;
  else if (grub_strcasecmp (ext, ".vhdx") == 0)
    type = VTOY_BOOT_VHDX;
  else if (grub_strcasecmp (ext, ".img") == 0
           || grub_strcasecmp (ext, ".vhd") == 0
           || grub_strcasecmp (ext, ".vdi") == 0
           || grub_strcasecmp (ext, ".vtoy") == 0)
    type = VTOY_BOOT_RAW;
  else
    return grub_error (GRUB_ERR_NOT_IMPLEMENTED_YET,
                       "ventoy supports iso/wim/img/vhd/vhdx/vdi/vtoy images");

  device = grub_file_get_device_name (image);
  relative = grub_strchr (image, ')');
  if (!device || !*device || !relative || relative[1] != '/')
    {
      err = grub_error (GRUB_ERR_BAD_ARGUMENT, "invalid GRUB image path");
      goto out;
    }
  relative = grub_strdup (relative + 1);
  if (!relative)
    {
      err = grub_errno;
      goto out;
    }

#if !defined (VTOY_BOOT_CONSUMER) && !defined (VTOY_BOOT_LEGACY)
  err = grub_error (GRUB_ERR_NOT_IMPLEMENTED_YET,
                    "one-command Ventoy requires EFI x86/ARM or Legacy BIOS (i386-pc)");
  goto out;
#endif

  file = grub_file_open (image, GRUB_FILE_TYPE_NO_DECOMPRESS);
  if (!file)
    {
      err = grub_errno;
      goto out;
    }
  if (!file->device || !file->device->disk ||
      !file->device->disk->partition || !file->fs ||
      file->size < (type == VTOY_BOOT_ISO ? 0x9000 : 512))
    {
      err = grub_error (GRUB_ERR_BAD_ARGUMENT,
                        "Ventoy requires a physical filesystem file on a partition");
      goto out;
    }
  /* Don't misidentify arbitrary files with an .iso suffix. */
  if (type == VTOY_BOOT_ISO)
  {
    char sig[5];
    grub_file_seek (file, 0x8001);
    if (grub_file_read (file, sig, sizeof (sig)) != sizeof (sig) ||
        grub_memcmp (sig, "CD001", sizeof (sig)) != 0)
      {
        err = grub_error (GRUB_ERR_BAD_FILE_TYPE, "invalid ISO9660 image");
        goto out;
      }
  }

#ifdef VTOY_BOOT_LEGACY
  /* Pure-UEFI ISO without an El Torito boot catalog cannot boot via
     the ipxe.krn INT13 virtual CD; fail cleanly here so the caller
     (ventoy.sh) falls back to native boot instead of a dead screen.
     Boot record volume descriptor is sector 17, system id at +7. */
  if (type == VTOY_BOOT_ISO)
    {
      char bootid[23];
      grub_file_seek (file, 17 * 2048 + 7);
      if (grub_file_read (file, bootid, sizeof (bootid)) != sizeof (bootid) ||
          grub_memcmp (bootid, "EL TORITO SPECIFICATION",
                       sizeof (bootid)) != 0)
        {
          err = grub_error (GRUB_ERR_BAD_FILE_TYPE,
                            "ISO has no El Torito boot catalog; "
                            "Ventoy Legacy cannot boot it (UEFI-only ISO?)");
          goto out;
        }
    }
#endif

  grub_file_close (file);
  file = NULL;

  if (type == VTOY_BOOT_ISO)
    {
      err = ventoy_boot_is_windows (image, &windows);
      if (err)
        goto out;
    }
  else if (type == VTOY_BOOT_WIM || type == VTOY_BOOT_VHDX)
    windows = 1;
#if (!defined (GRUB_MACHINE_EFI) || !defined (__x86_64__)) \
    && !defined (VTOY_BOOT_LEGACY)
  if (windows)
    {
      err = grub_error (GRUB_ERR_NOT_IMPLEMENTED_YET,
                        "Windows direct boot requires x86_64 EFI or Legacy BIOS");
      goto out;
    }
#endif

  runtime = ventoy_boot_get_runtime (runtime_arg, device, windows);
  if (!runtime)
    {
      err = grub_errno;
      goto out;
    }
  if (check_only)
    {
      char *extent_args[] = { (char *) image };
      err = ventoy_boot_source_disk (device);
      if (!err && type != VTOY_BOOT_WIM)
        err = ventoy_boot_run ("vt_img_sector", 1, extent_args);
      if (!err && type == VTOY_BOOT_WIM
          && grub_command_execute ("vt_wim_check_bootable", 1,
                                   extent_args) != 0)
        {
          grub_errno = GRUB_ERR_NONE;
          err = grub_error (GRUB_ERR_BAD_FILE_TYPE,
                            "not a bootable WIM file (no boot index)");
        }
      if (!err)
        grub_printf ("Ventoy: %s image readable; extents valid; runtime %s\n",
                     type == VTOY_BOOT_ISO ? (windows ? "Windows ISO"
                                                      : "Linux ISO")
                     : type == VTOY_BOOT_WIM ? "WIM"
                     : type == VTOY_BOOT_VHDX ? "VHDX" : "raw disk",
                     runtime);
      goto out;
    }

  err = ventoy_boot_source_disk (device);
  if (err)
    goto out;

  err = grub_env_set ("ventoy_compatible", "NO");
  if (err)
    goto out;
  if (type == VTOY_BOOT_WIM)
    err = ventoy_boot_wim (image, device, runtime);
  else if (type == VTOY_BOOT_RAW)
    err = ventoy_boot_raw (image, device, runtime);
  else if (type == VTOY_BOOT_VHDX)
    err = ventoy_boot_vhdx (image, device, runtime);
  else if (windows)
    {
      grub_env_unset ("LoadIsoEfiDriver");
      err = ventoy_boot_prepare_windows (image, relative, runtime, &udf);
      if (!err)
        err = ventoy_boot_consume_windows (image, runtime, udf);
    }
  else
    {
      err = grub_env_set ("LoadIsoEfiDriver", "on");
      if (!err)
        err = ventoy_boot_prepare_linux (image, device, relative, runtime);
      if (!err)
        err = ventoy_boot_consume_linux (image, runtime);
    }
out:
  if (file)
    grub_file_close (file);
  grub_free (device);
  grub_free (relative);
  grub_free (runtime);
  return err;
}
