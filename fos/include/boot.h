#pragma once
#include "fos.h"

typedef struct { uint64_t base, length; uint32_t type; } FosRegion;
typedef struct { uint64_t addr; uint32_t pitch, width, height, bpp; int rshift, gshift, bshift, valid; } FosFb;

int fos_boot_ready(void);
int fos_region_count(void);
const FosRegion *fos_region(int i);
const FosFb *fos_fb(void);
void *fos_stack_top(void);
void *fos_heap_base(void);
uint64_t fos_heap_bytes(void);
void (*fos_payload_entry(void))(const FosApi *);
double fos_boot_init(double info);
uint64_t fos_ram_kib(void);
uint64_t fos_ram_above_4g_kib(void);

void fos_cpu_init(void);
void fos_cpu_info(FosSysInfo *s);
void fos_tsc_calibrate(void);
void fos_platform_init(void);
void fos_map_high_memory(void);
void fos_fb_enable_wc(void);
int fos_display_init(uint64_t addr, uint64_t pitch, uint64_t width, uint64_t height, uint64_t bpp);
extern uint64_t fos_mapped_high_kib;
extern int fos_fb_wc;

double fos_vmm_init(void);
int fos_vmm_map_large(uint64_t va, uint64_t pa, uint64_t flags);

void fos_panic(uint64_t vector, uint64_t *frame);
void fos_run_on_stack(void (*fn)(void), void *top);
