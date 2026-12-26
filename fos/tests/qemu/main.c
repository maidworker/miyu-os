#include "boot.h"

double fos_desktop_run(double, double, double, double, double);

void test_main(uint64_t info) {
    fos_boot_init((double)info);
    fos_vmm_init();
    uint64_t addr = (uint64_t)*(volatile uint32_t *)(uintptr_t)(info + 88);
    uint64_t pitch = *(volatile uint32_t *)(uintptr_t)(info + 96);
    uint64_t w = *(volatile uint32_t *)(uintptr_t)(info + 100);
    uint64_t h = *(volatile uint32_t *)(uintptr_t)(info + 104);
    uint64_t bpp = *(volatile uint8_t *)(uintptr_t)(info + 108);
    fos_desktop_run((double)addr, (double)pitch, (double)w, (double)h, (double)bpp);
}
