#define _GNU_SOURCE
#include "fos.h"
#include <dirent.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>

#define MAXMOD 128
static FosModule mods[MAXMOD];
static int mod_count;
static int W = 1280, H = 720;
static uint32_t *screen;
static uint64_t fake_ms = 1000, fake_ticks;
static uint8_t kq[4096], mq[65536];
static int kh, kt, mh, mt;
static int px, py;
static int script_pos;
static const char *outdir = "/tmp/shots";

void payload_entry(const FosApi *api);

static void load_dir(const char *root, const char *rel) {
    char path[512];
    snprintf(path, sizeof path, "%s/%s", root, rel);
    DIR *d = opendir(path);
    if (!d) return;
    struct dirent *e;
    char *names[256];
    int n = 0;
    while ((e = readdir(d)) && n < 256) if (e->d_name[0] != '.') names[n++] = strdup(e->d_name);
    closedir(d);
    for (int a = 0; a < n; ++a)
        for (int b = a + 1; b < n; ++b)
            if (strcmp(names[a], names[b]) > 0) { char *t = names[a]; names[a] = names[b]; names[b] = t; }
    for (int i = 0; i < n; ++i) {
        char sub[512], full[1024];
        snprintf(sub, sizeof sub, "%s%s%s", rel, *rel ? "/" : "", names[i]);
        snprintf(full, sizeof full, "%s/%s", root, sub);
        struct stat st;
        stat(full, &st);
        if (S_ISDIR(st.st_mode)) { load_dir(root, sub); continue; }
        FILE *f = fopen(full, "rb");
        uint8_t *buf = malloc((size_t)st.st_size);
        fread(buf, 1, (size_t)st.st_size, f);
        fclose(f);
        mods[mod_count++] = (FosModule){strdup(sub), buf, (size_t)st.st_size};
    }
}

uint64_t fos_ms(void) { return fake_ms; }
uint64_t fos_timer_ticks(void) { return fake_ticks; }
int fos_keyboard_read(void) { return kh == kt ? -1 : kq[kt++ & 4095]; }
int fos_mouse_read(void) { return mh == mt ? -1 : mq[mt++ & 65535]; }
void fos_rtc(FosTime *t) { *t = (FosTime){14, 7, 33, 20, 12, 2026}; }
void fos_reboot(void) { printf("reboot requested\n"); exit(0); }
void fos_poweroff(void) { printf("poweroff requested\n"); exit(0); }
void fos_crash(void) { printf("crash requested\n"); }
int fos_module_count(void) { return mod_count; }
const FosModule *fos_module_at(int i) { return &mods[i]; }
const FosModule *fos_module_find(const char *name) {
    for (int i = 0; i < mod_count; ++i) if (!strcmp(mods[i].name, name)) return &mods[i];
    return 0;
}
void fos_sysinfo(FosSysInfo *s) {
    memset(s, 0, sizeof *s);
    strcpy(s->vendor, "GenuineIntel");
    strcpy(s->brand, "QEMU Virtual CPU version 2.5+");
    s->features = CPU_SSE2 | CPU_SSE41 | CPU_NX | CPU_PAT;
    s->ram_kib = 524288 + 4194304;
    s->ram_above_4g_kib = 4194304;
    s->mapped_high_kib = 4194304;
    s->fb_w = W; s->fb_h = H; s->fb_pitch = W * 4; s->fb_bpp = 32; s->fb_wc = 1;
    s->tsc_khz = 2400000;
}
void fos_display_size(int *w, int *h) { *w = W; *h = H; }
void fos_display_blit(const uint32_t *src, int stride, int x, int y, int w, int h) {
    for (int j = 0; j < h; ++j) memcpy(screen + (size_t)(y + j) * W + x, src + (size_t)j * stride, (size_t)w * 4);
}

void fos_network_status(FosNetInfo *status) {
    if (!status) return;
    *status = (FosNetInfo){0};
    status->ready = 1;
    status->nic_count = 0;
    strcpy(status->model, "loopback");
}

static void shot(const char *name) {
    char path[256];
    snprintf(path, sizeof path, "%s/%s.ppm", outdir, name);
    FILE *f = fopen(path, "wb");
    fprintf(f, "P6\n%d %d\n255\n", W, H);
    for (int i = 0; i < W * H; ++i) {
        uint32_t p = screen[i];
        fputc((p >> 16) & 255, f); fputc((p >> 8) & 255, f); fputc(p & 255, f);
    }
    fclose(f);
}

static void mpush(int b, int dx, int dy) {
    uint8_t b0 = (uint8_t)(8 | b | (dx < 0 ? 0x10 : 0) | (-dy < 0 ? 0x20 : 0));
    mq[mh++ & 65535] = b0;
    mq[mh++ & 65535] = (uint8_t)(int8_t)dx;
    mq[mh++ & 65535] = (uint8_t)(int8_t)(-dy);
}
static int buttons;
static void move_to(int x, int y) {
    int guard = 0;
    while ((px != x || py != y) && guard++ < 200) {
        int dx = x - px, dy = y - py;
        if (dx > 100) dx = 100;
        if (dx < -100) dx = -100;
        if (dy > 100) dy = 100;
        if (dy < -100) dy = -100;
        mpush(buttons, dx, dy);
        px += dx; py += dy;
    }
}
static void click(int b) { mpush(b, 0, 0); buttons = b; mpush(0, 0, 0); buttons = 0; }
static void down(int b) { buttons = b; mpush(b, 0, 0); }
static void up(void) { buttons = 0; mpush(0, 0, 0); }

static const char *norm = "\0\0331234567890-=\b\tqwertyuiop[]\n\0asdfghjkl;'`\0\\zxcvbnm,./\0*\0 ";
static const char *shft = "\0\033!@#$%^&*()_+\b\tQWERTYUIOP{}\n\0ASDFGHJKL:\"~\0|ZXCVBNM<>?\0*\0 ";
static void kpush(int v) { kq[kh++ & 4095] = (uint8_t)v; }
static void type(const char *s) {
    for (; *s; ++s) {
        for (int c = 1; c < 58; ++c) {
            if (norm[c] == *s && *s) { kpush(c); kpush(c | 0x80); break; }
            if (shft[c] == *s && *s) { kpush(0x2a); kpush(c); kpush(c | 0x80); kpush(0xaa); break; }
        }
    }
}
static void ext_key(int code) { kpush(0xe0); kpush(code); kpush(0xe0); kpush(code | 0x80); }

typedef struct { const char *op; int a, b; const char *s; } Step;
#include "script.inc"

void fos_idle(void) {
    fake_ms += 16;
    fake_ticks += 2;
    if (script_pos >= (int)(sizeof script / sizeof script[0])) { printf("script done\n"); exit(0); }
    Step *s = &script[script_pos++];
    if (!strcmp(s->op, "move")) move_to(s->a, s->b);
    else if (!strcmp(s->op, "click")) click(s->a);
    else if (!strcmp(s->op, "down")) down(s->a);
    else if (!strcmp(s->op, "up")) up();
    else if (!strcmp(s->op, "type")) type(s->s);
    else if (!strcmp(s->op, "ext")) ext_key(s->a);
    else if (!strcmp(s->op, "key")) { kpush(s->a); kpush(s->a | 0x80); }
    else if (!strcmp(s->op, "raw")) kpush(s->a);
    else if (!strcmp(s->op, "shot")) shot(s->s);
    else if (!strcmp(s->op, "wait")) fake_ms += (uint64_t)s->a;
}

int main(int argc, char **argv) {
    const char *root = argc > 1 ? argv[1] : "assets/runtime";
    if (argc > 2) outdir = argv[2];
    if (argc > 4) { W = atoi(argv[3]); H = atoi(argv[4]); }
    mkdir(outdir, 0755);
    load_dir(root, "");
    size_t heap_bytes = 96u << 20;
    screen = calloc((size_t)W * H, 4);
    px = W / 2; py = H / 2;
    printf("modules: %d\n", mod_count);
    static FosApi api = {
        FOS_API_VERSION, fos_ms, fos_timer_ticks, fos_keyboard_read, fos_mouse_read, fos_idle, fos_rtc,
        fos_reboot, fos_poweroff, fos_crash, fos_module_count, fos_module_at, fos_module_find, fos_sysinfo,
        fos_display_size, fos_display_blit, 0, 0, fos_network_status
    };
    api.heap_base = malloc(heap_bytes);
    api.heap_size = heap_bytes;
    payload_entry(&api);
    return 0;
}
