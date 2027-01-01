/* Shim for Aromatic-fork symbols missing in a1ive GRUB (2.11系).
   Chunk getters use generic blocklist read-hook probe
   (ventoy_compat_get_file_chunk). Hook registrars are no-op:
   a1ive fshelp/hashsum/linux modules have no hook consumers,
   so casefold/hashsum-result/linux-args observers simply never fire. */
#include <grub/types.h>
#include <grub/file.h>
#include <grub/disk.h>
#include <grub/disk_blockmap.h>
#include <grub/fshelp.h>
#include <grub/hashsum.h>
#include <grub/linux.h>
#include <grub/ventoy_data.h>
#include "ventoy_compat.h"

int grub_fat_get_file_chunk(grub_uint64_t part_start, grub_file_t file,
                            grub_disk_blockmap *map)
{ return ventoy_compat_get_file_chunk(part_start, file,
                                      (ventoy_img_chunk_list *) map); }
int grub_ext_get_file_chunk(grub_uint64_t part_start, grub_file_t file,
                            grub_disk_blockmap *map)
{ return ventoy_compat_get_file_chunk(part_start, file,
                                      (ventoy_img_chunk_list *) map); }
int grub_btrfs_get_file_chunk(grub_uint64_t part_start, grub_file_t file,
                              grub_disk_blockmap *map)
{ return ventoy_compat_get_file_chunk(part_start, file,
                                      (ventoy_img_chunk_list *) map); }

void grub_disk_blockmap_probe_hook(grub_disk_addr_t sector, unsigned offset,
                                   unsigned length, void *data)
{ (void) sector; (void) offset; (void) length; (void) data; }

void grub_fshelp_register_casefold_hook(grub_fshelp_casefold_hook_t hook)
{ (void) hook; }
void grub_fshelp_unregister_casefold_hook(grub_fshelp_casefold_hook_t hook)
{ (void) hook; }
void grub_hashsum_register_result_hook(grub_hashsum_result_hook_t hook)
{ (void) hook; }
void grub_hashsum_unregister_result_hook(grub_hashsum_result_hook_t hook)
{ (void) hook; }
void grub_linux_register_args_hook(grub_linux_args_hook_t hook,
                                   grub_linux_args_free_hook_t release)
{ (void) hook; (void) release; }
void grub_linux_unregister_args_hook(grub_linux_args_hook_t hook)
{ (void) hook; }

/* UDF offset getters (Aromatic udf.c); returning 0 disables the
   Windows-UDF patch offset path, other paths unaffected. */
grub_uint64_t grub_udf_get_file_offset(grub_file_t file)
{ (void) file; return 0; }
grub_uint64_t grub_udf_get_last_pd_size_offset(void)
{ return 0; }
grub_uint64_t grub_udf_get_last_file_attr_offset(grub_file_t file,
                                                 grub_uint32_t *startBlock,
                                                 grub_uint64_t *fe_entry_size_offset)
{ (void) file; if (startBlock) *startBlock = 0;
  if (fe_entry_size_offset) *fe_entry_size_offset = 0; return 0; }

#ifdef VENTOY_ORIG_STUB_VIDEO
/* i386-multiboot original tree ships no font/video modules. */
#include <grub/video.h>
#include <grub/font.h>
#include <grub/err.h>
grub_video_adapter_t grub_video_adapter_list;
grub_err_t grub_video_get_info(struct grub_video_mode_info *mode_info)
{ (void) mode_info; return GRUB_ERR_UNKNOWN_DEVICE; }
grub_video_driver_id_t grub_video_get_driver_id(void)
{ return GRUB_VIDEO_DRIVER_NONE; }
grub_font_t grub_font_load(const char *filename)
{ (void) filename; return 0; }
#endif
