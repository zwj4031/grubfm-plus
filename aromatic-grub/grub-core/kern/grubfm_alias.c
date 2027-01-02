/* grubfm_alias.c - malloc/free symbols present in the stock Aromatic
 * kernel.img (aliases of grub_malloc/grub_free there). No shipped
 * module references them, but keep symbol parity with stock so a
 * rebuilt kernel is a drop-in replacement. */
#include <grub/mm.h>
#include <grub/types.h>

void *
malloc (grub_size_t size)
{
  return grub_malloc (size);
}

void
free (void *ptr)
{
  grub_free (ptr);
}
