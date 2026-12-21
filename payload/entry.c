#include "fos.h"

static const FosApi *api;

uint64_t fos_ms(void) { return api->ms(); }
uint64_t fos_timer_ticks(void) { return api->timer_ticks(); }
int fos_keyboard_read(void) { return api->keyboard_read(); }
int fos_mouse_read(void) { return api->mouse_read(); }
void fos_idle(void) { api->idle(); }
void fos_rtc(FosTime *t) { api->rtc(t); }
void fos_reboot(void) { api->reboot(); }
void fos_poweroff(void) { api->poweroff(); }
void fos_crash(void) { api->crash(); }
int fos_module_count(void) { return api->module_count(); }
const FosModule *fos_module_at(int i) { return api->module_at(i); }
const FosModule *fos_module_find(const char *name) { return api->module_find(name); }
void fos_sysinfo(FosSysInfo *s) { api->sysinfo(s); }
void fos_display_size(int *w, int *h) { api->display_size(w, h); }
void fos_display_blit(const uint32_t *src, int stride, int x, int y, int w, int h) { api->display_blit(src, stride, x, y, w, h); }

void payload_entry(const FosApi *a) {
    api = a;
    if (a->version != FOS_API_VERSION) return;
    heap_init(a->heap_base, (size_t)a->heap_size);
    desktop_main();
}
