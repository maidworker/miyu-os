#include "ui.h"

#define TL_MAX 300
#define TL_W 120

static char tl[TL_MAX][TL_W];
static uint8_t tl_col[TL_MAX];
static int tl_n;
static char input[96];
static int in_len, in_pos;
static char hist[10][96];
static int hist_n, hist_i = -1;
static int term_scroll;
static int term_ready;

static int files_sel;
static int preview_idx = -1;
static Image *preview_img;
static Font *preview_font;
static int settings_scroll;

static const struct { const char *name; uint32_t color; } accents[6] = {
    {"Blue", 0xff3daee9u}, {"Teal", 0xff1abc9cu}, {"Green", 0xff27ae60u},
    {"Orange", 0xfff67400u}, {"Red", 0xffda4453u}, {"Purple", 0xff9b59b6u}
};

static void tprint(int col, const char *s) {
#ifdef FOS_FABRIC_RUNTIME
    fabric_app_terminal_print(tl, tl_col, &tl_n, &term_scroll, col, (void *)s);
#else
    while (1) {
        int n = 0;
        while (s[n] && s[n] != '\n') ++n;
        if (tl_n == TL_MAX) {
            memmove(tl[0], tl[1], (size_t)(TL_MAX - 1) * TL_W);
            memmove(tl_col, tl_col + 1, TL_MAX - 1);
            --tl_n;
        }
        int m = n < TL_W - 1 ? n : TL_W - 1;
        memcpy(tl[tl_n], s, (size_t)m);
        tl[tl_n][m] = 0;
        tl_col[tl_n++] = (uint8_t)col;
        if (!s[n]) break;
        s += n + 1;
    }
    term_scroll = 0;
#endif
}

static void term_boot(void) {
    if (term_ready) return;
    term_ready = 1;
    char line[100];
    kfmt(line, sizeof line, "FOS %s - Fabric Operating System", FOS_VERSION);
    tprint(1, line);
    tprint(2, "Type 'help' for a list of commands.");
    tprint(0, "");
}

static uint32_t term_color(int c) {
    switch (c) {
        case 1: return accent;
        case 2: return rgb(150, 158, 165);
        case 3: return rgb(237, 100, 112);
        case 4: return rgb(98, 220, 150);
        default: return T.term_fg;
    }
}

#ifndef FOS_FABRIC_RUNTIME
static int open_by_name(const char *n) {
    static const char *names[APP_COUNT] = {"terminal", "files", "monitor", "tasks", "settings", "about"};
    for (int i = 0; i < APP_COUNT; ++i) if (!strcmp(n, names[i])) { open_app(i); return 1; }
    return 0;
}

#endif

#ifdef FOS_FABRIC_RUNTIME
static void term_exec(char *cmd) {
    char out[110];
    int argument_offset = (int)fabric_app_term_split(cmd);
    char *arg = cmd + argument_offset;
    int operation = (int)fabric_app_term_command(cmd);
    FosSysInfo si;
    fos_sysinfo(&si);
    if (!*cmd) return;
    switch (operation) {
        case 1:
            tprint(0, "help clear echo uname info uptime date cpu mem ls theme accent");
            tprint(0, "wallpaper open reboot poweroff panic");
            tprint(2, "theme light|dark   accent blue|teal|green|orange|red|purple");
            tprint(2, "open terminal|files|monitor|tasks|settings|about");
            break;
        case 2:
            tl_n = 0;
            break;
        case 3:
            tprint(0, arg);
            break;
        case 4:
            kfmt(out, sizeof out, "FOS %s x86_64 Fabric", FOS_VERSION);
            tprint(0, out);
            break;
        case 5: {
            kfmt(out, sizeof out, "FOS %s on %s", FOS_VERSION, si.brand[0] ? si.brand : "unknown CPU");
            tprint(1, out);
            char mem[32];
            fmt_kib(mem, sizeof mem, si.ram_kib);
            kfmt(out, sizeof out, "Memory   %s usable", mem);
            tprint(0, out);
            kfmt(out, sizeof out, "Display  %dx%d %dbpp%s", si.fb_w, si.fb_h, si.fb_bpp, si.fb_wc ? " write-combining" : "");
            tprint(0, out);
            kfmt(out, sizeof out, "Assets   %d boot modules", fos_module_count());
            tprint(0, out);
            break;
        }
        case 6: {
            uint64_t seconds = (fos_ms() - boot_ms) / 1000;
            kfmt(out, sizeof out, "up %lu min %lu s", seconds / 60, seconds % 60);
            tprint(0, out);
            break;
        }
        case 7: {
            FosTime time;
            fos_rtc(&time);
            kfmt(out, sizeof out, "%04d-%02d-%02d %02d:%02d:%02d", time.year, time.month, time.day, time.hour, time.minute, time.second);
            tprint(0, out);
            break;
        }
        case 8:
            kfmt(out, sizeof out, "%s", si.brand[0] ? si.brand : "unknown");
            tprint(0, out);
            kfmt(out, sizeof out, "vendor %s, TSC %lu MHz", si.vendor, si.tsc_khz / 1000);
            tprint(2, out);
            kfmt(out, sizeof out, "features:%s%s%s%s%s%s%s%s", (si.features & CPU_SSE2) ? " sse2" : "", (si.features & CPU_SSE41) ? " sse4.1" : "",
                 (si.features & CPU_SSE42) ? " sse4.2" : "", (si.features & CPU_AVX) ? " avx" : "", (si.features & CPU_AVX2) ? " avx2" : "",
                 (si.features & CPU_NX) ? " nx" : "", (si.features & CPU_PAT) ? " pat" : "", (si.features & CPU_1GPAGES) ? " 1gb-pages" : "");
            tprint(2, out);
            break;
        case 9: {
            char a[32], b[32], c[32];
            fmt_kib(a, sizeof a, si.ram_kib);
            fmt_kib(b, sizeof b, si.ram_above_4g_kib);
            fmt_kib(c, sizeof c, si.mapped_high_kib);
            kfmt(out, sizeof out, "usable RAM %s, above 4 GiB %s, mapped %s", a, b, c);
            tprint(0, out);
            fmt_size(a, sizeof a, heap_used());
            fmt_size(b, sizeof b, heap_size());
            kfmt(out, sizeof out, "UI heap %s of %s, %d cached glyphs", a, b, font_glyph_cache_size());
            tprint(0, out);
            break;
        }
        case 10:
            for (int i = 0; i < fos_module_count(); ++i) {
                const FosModule *module = fos_module_at(i);
                char size[24];
                fmt_size(size, sizeof size, module->size);
                kfmt(out, sizeof out, "%10s  %s", size, module->name);
                tprint(0, out);
            }
            break;
        case 11: {
            int theme = (int)fabric_app_theme_value(arg);
            if (theme >= 0) theme_apply(theme);
            else tprint(3, "usage: theme light|dark");
            break;
        }
        case 12: {
            int accent_index = (int)fabric_app_accent_index(arg);
            if (accent_index >= 0) accent_set(accents[accent_index].color);
            else tprint(3, "usage: accent blue|teal|green|orange|red|purple");
            break;
        }
        case 13:
            if (wall_count) wallpaper_set((wall_index + 1) % wall_count);
            break;
        case 14: {
            int app = (int)fabric_app_lookup(arg);
            if (app >= 0) open_app(app);
            else tprint(3, "unknown application");
            break;
        }
        case 15:
            fos_reboot();
            break;
        case 16:
            fos_poweroff();
            break;
        case 17:
            fos_crash();
            break;
        default:
            kfmt(out, sizeof out, "%s: command not found", cmd);
            tprint(3, out);
            break;
    }
}
#else
static void term_exec(char *cmd) {
    char out[110];
    char *arg = cmd;
    while (*arg && *arg != ' ') ++arg;
    if (*arg) { *arg++ = 0; while (*arg == ' ') ++arg; }
    FosSysInfo si;
    fos_sysinfo(&si);
    if (!*cmd) return;
    if (!strcmp(cmd, "help")) {
        tprint(0, "help clear echo uname info uptime date cpu mem ls theme accent");
        tprint(0, "wallpaper open reboot poweroff panic");
        tprint(2, "theme light|dark   accent blue|teal|green|orange|red|purple");
        tprint(2, "open terminal|files|monitor|tasks|settings|about");
    } else if (!strcmp(cmd, "clear")) {
        tl_n = 0;
    } else if (!strcmp(cmd, "echo")) {
        tprint(0, arg);
    } else if (!strcmp(cmd, "uname")) {
        kfmt(out, sizeof out, "FOS %s x86_64 Fabric", FOS_VERSION);
        tprint(0, out);
    } else if (!strcmp(cmd, "info")) {
        kfmt(out, sizeof out, "FOS %s on %s", FOS_VERSION, si.brand[0] ? si.brand : "unknown CPU");
        tprint(1, out);
        char mem[32];
        fmt_kib(mem, sizeof mem, si.ram_kib);
        kfmt(out, sizeof out, "Memory   %s usable", mem);
        tprint(0, out);
        kfmt(out, sizeof out, "Display  %dx%d %dbpp%s", si.fb_w, si.fb_h, si.fb_bpp, si.fb_wc ? " write-combining" : "");
        tprint(0, out);
        kfmt(out, sizeof out, "Assets   %d boot modules", fos_module_count());
        tprint(0, out);
    } else if (!strcmp(cmd, "uptime")) {
        uint64_t s = (fos_ms() - boot_ms) / 1000;
        kfmt(out, sizeof out, "up %lu min %lu s", s / 60, s % 60);
        tprint(0, out);
    } else if (!strcmp(cmd, "date")) {
        FosTime t;
        fos_rtc(&t);
        kfmt(out, sizeof out, "%04d-%02d-%02d %02d:%02d:%02d", t.year, t.month, t.day, t.hour, t.minute, t.second);
        tprint(0, out);
    } else if (!strcmp(cmd, "cpu")) {
        kfmt(out, sizeof out, "%s", si.brand[0] ? si.brand : "unknown");
        tprint(0, out);
        kfmt(out, sizeof out, "vendor %s, TSC %lu MHz", si.vendor, si.tsc_khz / 1000);
        tprint(2, out);
        kfmt(out, sizeof out, "features:%s%s%s%s%s%s%s%s", (si.features & CPU_SSE2) ? " sse2" : "", (si.features & CPU_SSE41) ? " sse4.1" : "",
             (si.features & CPU_SSE42) ? " sse4.2" : "", (si.features & CPU_AVX) ? " avx" : "", (si.features & CPU_AVX2) ? " avx2" : "",
             (si.features & CPU_NX) ? " nx" : "", (si.features & CPU_PAT) ? " pat" : "", (si.features & CPU_1GPAGES) ? " 1gb-pages" : "");
        tprint(2, out);
    } else if (!strcmp(cmd, "mem")) {
        char a[32], b[32], c[32];
        fmt_kib(a, sizeof a, si.ram_kib);
        fmt_kib(b, sizeof b, si.ram_above_4g_kib);
        fmt_kib(c, sizeof c, si.mapped_high_kib);
        kfmt(out, sizeof out, "usable RAM %s, above 4 GiB %s, mapped %s", a, b, c);
        tprint(0, out);
        fmt_size(a, sizeof a, heap_used());
        fmt_size(b, sizeof b, heap_size());
        kfmt(out, sizeof out, "UI heap %s of %s, %d cached glyphs", a, b, font_glyph_cache_size());
        tprint(0, out);
    } else if (!strcmp(cmd, "ls")) {
        for (int i = 0; i < fos_module_count(); ++i) {
            const FosModule *m = fos_module_at(i);
            char sz[24];
            fmt_size(sz, sizeof sz, m->size);
            kfmt(out, sizeof out, "%10s  %s", sz, m->name);
            tprint(0, out);
        }
    } else if (!strcmp(cmd, "theme")) {
        if (!strcmp(arg, "dark")) theme_apply(1);
        else if (!strcmp(arg, "light")) theme_apply(0);
        else tprint(3, "usage: theme light|dark");
    } else if (!strcmp(cmd, "accent")) {
        int ok = 0;
        for (int i = 0; i < 6; ++i) {
            char lower[12];
            int n = 0;
            for (; accents[i].name[n] && n < 11; ++n) lower[n] = (char)(accents[i].name[n] + 32);
            lower[n] = 0;
            if (!strcmp(arg, lower)) { accent_set(accents[i].color); ok = 1; }
        }
        if (!ok) tprint(3, "usage: accent blue|teal|green|orange|red|purple");
    } else if (!strcmp(cmd, "wallpaper")) {
        if (wall_count) wallpaper_set((wall_index + 1) % wall_count);
    } else if (!strcmp(cmd, "open")) {
        if (!open_by_name(arg)) tprint(3, "unknown application");
    } else if (!strcmp(cmd, "reboot")) {
        fos_reboot();
    } else if (!strcmp(cmd, "poweroff")) {
        fos_poweroff();
    } else if (!strcmp(cmd, "panic")) {
        fos_crash();
    } else {
        kfmt(out, sizeof out, "%s: command not found", cmd);
        tprint(3, out);
    }
}

#endif

static void term_draw(Window *w, Rect c) {
    (void)w;
    term_boot();
    ui_content_bg(c, T.term_bg);
    int px = 14, lh = font_line(f_mono, px) + 2, pad = 12;
    int rows = (c.h - 2 * pad) / lh;
    if (rows < 1) rows = 1;
    int total = tl_n + 1;
    int start = total - rows - term_scroll;
    if (start < 0) start = 0;
    int y = c.y + pad, i = start;
    for (; i < tl_n && y + lh <= c.y + c.h; ++i, y += lh) gfx_text(f_mono, px, c.x + pad, y, tl[i], term_color(tl_col[i]));
    if (i == tl_n && y + lh <= c.y + c.h + lh) {
        const char *prompt = "fos@fos:~$ ";
        int px0 = gfx_text(f_mono, px, c.x + pad, y, prompt, rgb(98, 220, 150));
        char pre[96];
        memcpy(pre, input, (size_t)in_pos);
        pre[in_pos] = 0;
        gfx_text(f_mono, px, px0, y, input, T.term_fg);
        int cx = px0 + font_width(f_mono, px, pre);
        if (blink_on) gfx_fill(cx, y + 1, font_width(f_mono, px, "M"), lh - 2, with_alpha(T.term_fg, 200));
        if (blink_on && in_pos < in_len) {
            char ch[2] = {input[in_pos], 0};
            gfx_text(f_mono, px, cx, y, ch, T.term_bg);
        }
    }
}

static void term_key(Window *w, int key) {
    (void)w;
#ifdef FOS_FABRIC_RUNTIME
    char command[96];
    if (key == '\n' || (key_ctrl && (key == 'c' || key == 'C'))) memcpy(command, input, sizeof command);
    int state[7] = {in_len, in_pos, hist_n, hist_i, term_scroll, key, key_ctrl};
    int action = (int)fabric_app_terminal_key(input, hist, state, &tl_n);
    in_len = state[0];
    in_pos = state[1];
    hist_n = state[2];
    hist_i = state[3];
    term_scroll = state[4];
    if (action == 2) { tl_n = 0; return; }
    if (action == 3) {
        char line[110];
        kfmt(line, sizeof line, "fos@fos:~$ %s^C", command);
        tprint(0, line);
        return;
    }
    if (action == 1) {
        char line[110];
        kfmt(line, sizeof line, "fos@fos:~$ %s", command);
        tprint(0, line);
        term_exec(command);
    }
#else
    if (key_ctrl && (key == 'l' || key == 'L')) { tl_n = 0; return; }
    if (key_ctrl && (key == 'c' || key == 'C')) {
        char line[110];
        kfmt(line, sizeof line, "fos@fos:~$ %s^C", input);
        tprint(0, line);
        in_len = in_pos = 0;
        input[0] = 0;
        return;
    }
    if (key == '\n') {
        char line[110];
        kfmt(line, sizeof line, "fos@fos:~$ %s", input);
        tprint(0, line);
        if (in_len) {
            if (hist_n < 10) hist_n++;
            for (int i = hist_n - 1; i > 0; --i) memcpy(hist[i], hist[i - 1], 96);
            memcpy(hist[0], input, 96);
        }
        char cmd[96];
        memcpy(cmd, input, 96);
        in_len = in_pos = 0;
        input[0] = 0;
        hist_i = -1;
        term_exec(cmd);
    } else if (key == '\b') {
        if (in_pos > 0) {
            memmove(input + in_pos - 1, input + in_pos, (size_t)(in_len - in_pos + 1));
            --in_pos;
            --in_len;
        }
    } else if (key == KEY_DELETE) {
        if (in_pos < in_len) {
            memmove(input + in_pos, input + in_pos + 1, (size_t)(in_len - in_pos));
            --in_len;
        }
    } else if (key == KEY_LEFT) { if (in_pos > 0) --in_pos; }
    else if (key == KEY_RIGHT) { if (in_pos < in_len) ++in_pos; }
    else if (key == KEY_HOME) in_pos = 0;
    else if (key == KEY_END) in_pos = in_len;
    else if (key == KEY_UP || key == KEY_DOWN) {
        if (key == KEY_UP && hist_i + 1 < hist_n) ++hist_i;
        else if (key == KEY_DOWN && hist_i >= 0) --hist_i;
        if (hist_i >= 0) { memcpy(input, hist[hist_i], 96); in_len = in_pos = (int)strlen(input); }
        else { input[0] = 0; in_len = in_pos = 0; }
    } else if (key == KEY_PGUP) {
        term_scroll += 5;
        if (term_scroll > tl_n) term_scroll = tl_n;
    } else if (key == KEY_PGDN) {
        term_scroll -= 5;
        if (term_scroll < 0) term_scroll = 0;
    } else if (key >= 32 && key < 127 && in_len < 90) {
        memmove(input + in_pos + 1, input + in_pos, (size_t)(in_len - in_pos + 1));
        input[in_pos++] = (char)key;
        ++in_len;
    }
    if (key != KEY_PGUP && key != KEY_PGDN) term_scroll = 0;

#endif
}

static int ends_with(const char *s, const char *suffix) {
    size_t a = strlen(s), b = strlen(suffix);
    return a >= b && !strcmp(s + a - b, suffix);
}

static const char *file_icon(const char *name) {
    if (ends_with(name, ".png")) return "image";
    if (ends_with(name, ".ttf")) return "text";
    return "binary";
}

static void files_draw(Window *w, Rect c) {
    (void)w;
    ui_content_bg(c, T.view);
    int n = fos_module_count();
    int list_w = c.w * 11 / 20;
    if (list_w < 240) list_w = c.w < 520 ? c.w : 240;
    gfx_fill(c.x, c.y, list_w, 30, T.window);
    gfx_fill(c.x, c.y + 29, list_w, 1, T.sep);
    gfx_text(f_bold, 12, c.x + 44, c.y + 7, "Name", T.dim);
    gfx_text(f_bold, 12, c.x + list_w - 80, c.y + 7, "Size", T.dim);
    gfx_fill(c.x + list_w, c.y, 1, c.h, T.sep);
    int row_h = 30, y = c.y + 30;
    Rect saved = gfx_get_clip();
    gfx_set_clip(rect_intersect(saved, (Rect){c.x, c.y + 30, list_w, c.h - 30}));
    for (int i = 0; i < n; ++i, y += row_h) {
        const FosModule *m = fos_module_at(i);
        Rect r = {c.x + 4, y, list_w - 8, row_h - 2};
        int hv = ui_widget(200 + i, r);
        if (i == files_sel) gfx_round(r.x, r.y, r.w, r.h, 5, with_alpha(accent, 70));
        else if (hv) gfx_round(r.x, r.y, r.w, r.h, 5, T.button_hover);
        icon_draw(file_icon(m->name), r.x + 8, r.y + 3, 22, 0);
        char label[64], sz[24];
        font_fit(f_ui, 13, m->name, list_w - 150, label, sizeof label);
        gfx_text(f_ui, 13, r.x + 38, r.y + 5, label, T.text);
        fmt_size(sz, sizeof sz, m->size);
        gfx_text(f_ui, 12, r.x + r.w - 6 - font_width(f_ui, 12, sz), r.y + 6, sz, T.dim);
    }
    gfx_set_clip(saved);
    Rect pv = {c.x + list_w + 1, c.y, c.w - list_w - 1, c.h};
    if (n == 0) { gfx_text(f_ui, 14, pv.x + 20, pv.y + 20, "No boot modules were loaded.", T.dim); return; }
    if (files_sel >= n) files_sel = n - 1;
    const FosModule *m = fos_module_at(files_sel);
    if (preview_idx != files_sel) {
        image_free(preview_img);
        preview_img = 0;
        preview_font = 0;
        preview_idx = files_sel;
        if (ends_with(m->name, ".png")) preview_img = png_decode(m->data, m->size);
        else if (ends_with(m->name, ".ttf")) preview_font = font_load(m->data, m->size);
    }
    char title[64], info[96], sz[24];
    font_fit(f_bold, 15, m->name, pv.w - 32, title, sizeof title);
    gfx_text(f_bold, 15, pv.x + 16, pv.y + 14, title, T.text);
    fmt_size(sz, sizeof sz, m->size);
    if (preview_img) kfmt(info, sizeof info, "PNG image, %d x %d, %s", preview_img->w, preview_img->h, sz);
    else if (preview_font) kfmt(info, sizeof info, "TrueType font, %s", sz);
    else kfmt(info, sizeof info, "Binary module, %s", sz);
    gfx_text(f_ui, 12, pv.x + 16, pv.y + 38, info, T.dim);
    Rect box = {pv.x + 16, pv.y + 66, pv.w - 32, pv.h - 82};
    if (box.w < 20 || box.h < 20) return;
    gfx_round_border(box.x, box.y, box.w, box.h, 6, T.window, T.sep);
    saved = gfx_get_clip();
    gfx_set_clip(rect_intersect(saved, box));
    if (preview_img) {
        int iw = preview_img->w, ih = preview_img->h;
        int sw_ = box.w - 16, sh_ = box.h - 16;
        int dw = iw, dh = ih;
        if (dw > sw_) { dh = dh * sw_ / dw; dw = sw_; }
        if (dh > sh_) { dw = dw * sh_ / dh; dh = sh_; }
        if (dw >= iw) gfx_image(preview_img, box.x + (box.w - iw) / 2, box.y + (box.h - ih) / 2);
        else {
            static Image *scaled;
            static const Image *scaled_for;
            static int scaled_w;
            if (scaled_for != preview_img || scaled_w != dw) {
                image_free(scaled);
                scaled = image_resize(preview_img, dw, dh);
                scaled_for = preview_img;
                scaled_w = dw;
            }
            if (scaled) gfx_image(scaled, box.x + (box.w - dw) / 2, box.y + (box.h - dh) / 2);
        }
    } else if (preview_font) {
        int yy = box.y + 14;
        gfx_text(preview_font, 14, box.x + 14, yy, "The quick brown fox jumps over the lazy dog", T.text);
        yy += 28;
        gfx_text(preview_font, 22, box.x + 14, yy, "Sphinx of black quartz, judge my vow", T.text);
        yy += 40;
        gfx_text(preview_font, 32, box.x + 14, yy, "ABCDEFG abcdefg", T.text);
        yy += 48;
        gfx_text(preview_font, 20, box.x + 14, yy, "0123456789 !?&@#%()[]{}", T.dim);
    } else {
        gfx_text(f_ui, 13, box.x + 14, box.y + 14, "No preview available for this module.", T.dim);
    }
    gfx_set_clip(saved);
}

static void files_widget(Window *w, int id) {
    (void)w;
#ifdef FOS_FABRIC_RUNTIME
    fabric_app_files_widget(&files_sel, id);
#else
    if (id >= 200) files_sel = id - 200;
#endif
}

static void files_key(Window *w, int key) {
    (void)w;
#ifdef FOS_FABRIC_RUNTIME
    fabric_app_files_key(&files_sel, key, fos_module_count());
#else
    int n = fos_module_count();
    if (key == KEY_UP && files_sel > 0) --files_sel;
    if (key == KEY_DOWN && files_sel + 1 < n) ++files_sel;
#endif
}

static void card(Rect r, const char *title) {
    gfx_round_border(r.x, r.y, r.w, r.h, 8, T.window, T.sep);
    gfx_text(f_bold, 13, r.x + 14, r.y + 10, title, T.dim);
}

static void chip(int *x, int y, const char *label, int on) {
    int w = font_width(f_ui, 11, label) + 16;
    gfx_round(*x, y, w, 20, 10, on ? with_alpha(accent, 60) : T.button_hover);
    gfx_text(f_ui, 11, *x + 8, y + 2, label, on ? T.text : T.dim);
    *x += w + 6;
}

static void bar(Rect r, int pct) {
    gfx_round(r.x, r.y, r.w, r.h, r.h / 2, T.sep);
    int w = r.w * pct / 100;
    if (w < r.h && pct > 0) w = r.h;
    if (w > r.w) w = r.w;
    if (pct > 0) gfx_round(r.x, r.y, w, r.h, r.h / 2, accent);
}

static void monitor_draw(Window *w, Rect c) {
    (void)w;
    ui_content_bg(c, T.view);
    FosSysInfo si;
    fos_sysinfo(&si);
    int gap = 14, cw = (c.w - 3 * gap) / 2;
    if (cw < 200) cw = c.w - 2 * gap;
    int x1 = c.x + gap, x2 = c.x + 2 * gap + cw;
    int two = c.w - 3 * gap >= 400;
    Rect cpu = {x1, c.y + gap, two ? cw : c.w - 2 * gap, 112};
    card(cpu, "PROCESSOR");
    char line[96];
    font_fit(f_bold, 15, si.brand[0] ? si.brand : "Unknown CPU", cpu.w - 28, line, sizeof line);
    gfx_text(f_bold, 15, cpu.x + 14, cpu.y + 32, line, T.text);
    kfmt(line, sizeof line, "%s  -  TSC %lu MHz", si.vendor, si.tsc_khz / 1000);
    gfx_text(f_ui, 12, cpu.x + 14, cpu.y + 56, line, T.dim);
    int cx = cpu.x + 14, cy = cpu.y + 80;
    chip(&cx, cy, "SSE2", si.features & CPU_SSE2);
    chip(&cx, cy, "SSE4.1", si.features & CPU_SSE41);
    chip(&cx, cy, "AVX", si.features & CPU_AVX);
    chip(&cx, cy, "NX", si.features & CPU_NX);
    chip(&cx, cy, "PAT", si.features & CPU_PAT);
    Rect mem = two ? (Rect){x2, c.y + gap, cw, 112} : (Rect){x1, cpu.y + cpu.h + gap, c.w - 2 * gap, 112};
    card(mem, "MEMORY");
    char a[32], b[32];
    fmt_kib(a, sizeof a, si.ram_kib);
    kfmt(line, sizeof line, "%s usable", a);
    gfx_text(f_bold, 15, mem.x + 14, mem.y + 32, line, T.text);
    fmt_kib(a, sizeof a, si.ram_above_4g_kib);
    fmt_kib(b, sizeof b, si.mapped_high_kib);
    kfmt(line, sizeof line, "Above 4 GiB: %s  -  mapped: %s", a, b);
    gfx_text(f_ui, 12, mem.x + 14, mem.y + 56, line, T.dim);
    int pct = heap_size() ? (int)(heap_used() * 100 / heap_size()) : 0;
    bar((Rect){mem.x + 14, mem.y + 82, mem.w - 28, 8}, pct);
    fmt_size(a, sizeof a, heap_used());
    fmt_size(b, sizeof b, heap_size());
    kfmt(line, sizeof line, "UI heap %s / %s", a, b);
    gfx_text(f_ui, 11, mem.x + 14, mem.y + 94, line, T.dim);
    int row2 = c.y + gap + 112 + gap;
    if (!two) row2 = mem.y + mem.h + gap;
    Rect disp = {x1, row2, two ? cw : c.w - 2 * gap, 92};
    card(disp, "DISPLAY");
    kfmt(line, sizeof line, "%d x %d, %d bpp", si.fb_w, si.fb_h, si.fb_bpp);
    gfx_text(f_bold, 15, disp.x + 14, disp.y + 32, line, T.text);
    kfmt(line, sizeof line, "Pitch %d bytes  -  framebuffer %s", si.fb_pitch, si.fb_wc ? "write-combining" : "uncached default");
    gfx_text(f_ui, 12, disp.x + 14, disp.y + 58, line, T.dim);
    Rect up = two ? (Rect){x2, row2, cw, 92} : (Rect){x1, disp.y + disp.h + gap, c.w - 2 * gap, 92};
    card(up, "SESSION");
    uint64_t s = (fos_ms() - boot_ms) / 1000;
    kfmt(line, sizeof line, "Up %lu:%02lu:%02lu", s / 3600, (s / 60) % 60, s % 60);
    gfx_text(f_bold, 15, up.x + 14, up.y + 32, line, T.text);
    kfmt(line, sizeof line, "%lu PIT ticks  -  %d glyphs cached", fos_timer_ticks(), font_glyph_cache_size());
    gfx_text(f_ui, 12, up.x + 14, up.y + 58, line, T.dim);
    int gy = (two ? row2 + 92 : up.y + up.h) + gap;
    Rect gr = {x1, gy, c.w - 2 * gap, c.y + c.h - gy - gap};
    if (gr.h < 70) return;
    card(gr, "FRAME COST (ms per redraw)");
    uint64_t peak = 4, last = frame_ms_history[(frame_ms_head + 119) % 120], sum = 0;
    for (int i = 0; i < 120; ++i) { if (frame_ms_history[i] > peak) peak = frame_ms_history[i]; sum += frame_ms_history[i]; }
    kfmt(line, sizeof line, "last %lu  avg %lu  peak %lu", last, sum / 120, peak);
    gfx_text(f_ui, 12, gr.x + gr.w - 14 - font_width(f_ui, 12, line), gr.y + 10, line, T.dim);
    Rect plot = {gr.x + 14, gr.y + 36, gr.w - 28, gr.h - 50};
    gfx_fill(plot.x, plot.y + plot.h, plot.w, 1, T.sep);
    int bw = plot.w / 120 > 0 ? plot.w / 120 : 1;
    for (int i = 0; i < 120; ++i) {
        uint64_t v = frame_ms_history[(frame_ms_head + i) % 120];
        int bh = (int)(v * (uint64_t)plot.h / peak);
        if (v && bh < 2) bh = 2;
        gfx_fill(plot.x + i * bw, plot.y + plot.h - bh, bw > 1 ? bw - 1 : 1, bh, with_alpha(accent, 200));
    }
}

static void tasks_draw(Window *w, Rect c) {
    (void)w;
    ui_content_bg(c, T.view);
    int n = 0;
    for (int i = 0; i < MAX_WINDOWS; ++i) if (wins[i].open) ++n;
    char line[96], a[24];
    fmt_size(a, sizeof a, heap_used());
    kfmt(line, sizeof line, "%d applications running  -  UI heap in use: %s", n, a);
    gfx_text(f_ui, 13, c.x + 18, c.y + 14, line, T.dim);
    gfx_fill(c.x + 12, c.y + 42, c.w - 24, 1, T.sep);
    int y = c.y + 50;
    for (int i = 0; i < MAX_WINDOWS; ++i) {
        if (!wins[i].open) continue;
        Rect r = {c.x + 12, y, c.w - 24, 46};
        int hv = ui_widget(300 + 100 + i, r);
        if (hv) gfx_round(r.x, r.y, r.w, r.h, 6, T.button_hover);
        icon_draw(apps[wins[i].app].icon, r.x + 10, r.y + 7, 32, 0);
        gfx_text(f_ui, 14, r.x + 54, r.y + 6, apps[wins[i].app].name, T.text);
        uint64_t secs = (fos_ms() - wins[i].opened) / 1000;
        kfmt(line, sizeof line, "%s  -  running %lu s", wins[i].minimized ? "Minimized" : "Running", secs);
        gfx_text(f_ui, 12, r.x + 54, r.y + 26, line, T.dim);
        ui_button(300 + i, (Rect){r.x + r.w - 104, r.y + 8, 96, 30}, "End Task", 0);
        y += 50;
    }
    if (!n) gfx_text(f_ui, 14, c.x + 18, c.y + 60, "No applications are running.", T.dim);
}

static void tasks_widget(Window *w, int id) {
    (void)w;
    if (id >= 300 && id < 300 + MAX_WINDOWS) close_window(id - 300);
    else if (id >= 400 && id < 400 + MAX_WINDOWS) {
        wins[id - 400].minimized = 0;
        ui_damage_all();
    }
}

static void label(Rect c, int y, const char *s) { gfx_text(f_ui, 14, c.x + 24, y + 6, s, T.text); }

static void settings_draw(Window *w, Rect c) {
    (void)w;
    ui_content_bg(c, T.view);
    int y = c.y + 14 - settings_scroll, cx = c.x + 190;
    gfx_text(f_bold, 16, c.x + 24, y, "Appearance", T.text);
    gfx_fill(c.x + 24, y + 26, c.w - 48, 1, T.sep);
    y += 38;
    label(c, y, "Color scheme");
    ui_button(100, (Rect){cx, y, 126, 32}, "Breeze Light", theme_style == 0);
    ui_button(101, (Rect){cx + 132, y, 126, 32}, "Breeze Dark", theme_style == 1);
    ui_button(102, (Rect){cx + 264, y, 126, 32}, "Hyprland", theme_style == 2);
    y += 48;
    label(c, y, "Surface material");
    ui_button(104, (Rect){cx, y, 120, 32}, "Classic", !glass_surfaces);
    ui_button(103, (Rect){cx + 128, y, 150, 32}, "Liquid Glass", glass_surfaces);
    y += 48;
    label(c, y, "Accent color");
    for (int i = 0; i < 6; ++i) {
        Rect r = {cx + i * 42, y, 32, 32};
        int hv = ui_widget(110 + i, r);
        gfx_circle(r.x + 16, r.y + 16, hv ? 16 : 14, accents[i].color);
        if ((accents[i].color | 0xff000000u) == accent) {
            gfx_circle(r.x + 16, r.y + 16, 5, 0xffffffffu);
        }
    }
    y += 48;
    label(c, y + 22, "Wallpaper");
    for (int i = 0; i < wall_count && i < 4; ++i) {
        Rect r = {cx + i * 120, y, 108, 62};
        int hv = ui_widget(120 + i, r);
        const Image *t = wall_thumb(i);
        gfx_round_border(r.x - 3, r.y - 3, r.w + 6, r.h + 6, 6, i == wall_index ? accent : (hv ? T.sep : 0), 0);
        if (t) {
            Image *thumb = 0;
            static Image *cache[8];
            if (!cache[i]) cache[i] = image_resize(t, 108, 62);
            thumb = cache[i];
            if (thumb) gfx_image(thumb, r.x, r.y);
        }
        gfx_text(f_ui, 11, r.x, r.y + 66, wall_name(i), i == wall_index ? T.text : T.dim);
    }
    y += 100;
    gfx_text(f_bold, 16, c.x + 24, y, "Panel", T.text);
    gfx_fill(c.x + 24, y + 26, c.w - 48, 1, T.sep);
    y += 38;
    label(c, y, "Position");
    ui_button(130, (Rect){cx, y, 90, 32}, "Top", panel_top);
    ui_button(131, (Rect){cx + 98, y, 90, 32}, "Bottom", !panel_top);
    y += 48;
    label(c, y, "Size");
    ui_button(140, (Rect){cx, y, 90, 32}, "Small", panel_size == 0);
    ui_button(141, (Rect){cx + 98, y, 90, 32}, "Medium", panel_size == 1);
    ui_button(142, (Rect){cx + 196, y, 90, 32}, "Large", panel_size == 2);
    y += 56;
    gfx_text(f_bold, 16, c.x + 24, y, "Clock", T.text);
    gfx_fill(c.x + 24, y + 26, c.w - 48, 1, T.sep);
    y += 38;
    label(c, y, "Time format");
    ui_button(150, (Rect){cx, y, 110, 32}, "24-hour", clock_24h);
    ui_button(151, (Rect){cx + 118, y, 110, 32}, "12-hour", !clock_24h);
    y += 48;
    label(c, y, "Show date");
    ui_button(160, (Rect){cx, y, 90, 32}, "Shown", show_date);
    ui_button(161, (Rect){cx + 98, y, 90, 32}, "Hidden", !show_date);
}

static void settings_widget(Window *w, int id) {
    (void)w;
    if (id == 102) { theme_apply(2); return; }
    if (id == 103) { glass_set(1); return; }
    if (id == 104) { glass_set(0); return; }
#ifdef FOS_FABRIC_RUNTIME
    int action = (int)fabric_app_settings_action(&panel_top, &panel_size, &clock_24h, &show_date, id);
    if (action == 1) theme_apply(0);
    else if (action == 2) theme_apply(1);
    else if (action >= 100 && action < 106) accent_set(accents[action - 100].color);
    else if (action >= 200 && action < 204) wallpaper_set(action - 200);
    else if (action == 3) panel_apply();
    else if (action == 4) ui_damage_all();
#else
    if (id == 100) theme_apply(0);
    else if (id == 101) theme_apply(1);
    else if (id >= 110 && id < 116) accent_set(accents[id - 110].color);
    else if (id >= 120 && id < 124) wallpaper_set(id - 120);
    else if (id == 130 || id == 131) { panel_top = id == 130; panel_apply(); }
    else if (id >= 140 && id <= 142) { panel_size = id - 140; panel_apply(); }
    else if (id == 150 || id == 151) { clock_24h = id == 150; ui_damage_all(); }
    else if (id == 160 || id == 161) { show_date = id == 160; ui_damage_all(); }
#endif
}

static void settings_key(Window *w, int key) {
    (void)w;
#ifdef FOS_FABRIC_RUNTIME
    fabric_app_settings_key(&settings_scroll, key);
#else
    if (key == KEY_DOWN || key == KEY_PGDN) settings_scroll += 40;
    if (key == KEY_UP || key == KEY_PGUP) settings_scroll -= 40;
    if (settings_scroll < 0) settings_scroll = 0;
    if (settings_scroll > 260) settings_scroll = 260;
#endif
}

static void about_draw(Window *w, Rect c) {
    (void)w;
    ui_content_bg(c, T.view);
    int cx = c.x + c.w / 2;
    icon_draw("computer", cx - 40, c.y + 22, 80, 0);
    const char *title = "FOS";
    gfx_text(f_bold, 26, cx - font_width(f_bold, 26, title) / 2, c.y + 112, title, T.text);
    char line[96];
    kfmt(line, sizeof line, "Fabric Operating System %s", FOS_VERSION);
    gfx_text(f_ui, 14, cx - font_width(f_ui, 14, line) / 2, c.y + 148, line, T.dim);
    FosSysInfo si;
    fos_sysinfo(&si);
    Rect box = {c.x + 24, c.y + 186, c.w - 48, 150};
    gfx_round_border(box.x, box.y, box.w, box.h, 8, T.window, T.sep);
    char mem[32];
    fmt_kib(mem, sizeof mem, si.ram_kib);
    const char *keys[5] = {"Kernel", "Processor", "Memory", "Graphics", "Assets"};
    char vals[5][96];
    kfmt(vals[0], 96, "FOS %s (x86-64, Multiboot via GRUB)", FOS_VERSION);
    font_fit(f_ui, 13, si.brand[0] ? si.brand : "unknown", box.w - 140, vals[1], 96);
    kfmt(vals[2], 96, "%s usable", mem);
    kfmt(vals[3], 96, "%d x %d, %d bpp framebuffer", si.fb_w, si.fb_h, si.fb_bpp);
    kfmt(vals[4], 96, "%d GRUB boot modules", fos_module_count());
    for (int i = 0; i < 5; ++i) {
        gfx_text(f_ui, 13, box.x + 18, box.y + 14 + i * 26, keys[i], T.dim);
        gfx_text(f_ui, 13, box.x + 120, box.y + 14 + i * 26, vals[i], T.text);
    }
    const char *credit1 = "Typeface: Noto Sans (SIL Open Font License 1.1)";
    const char *credit2 = "Icons and pointer: KDE Breeze (LGPL)";
    gfx_text(f_ui, 12, cx - font_width(f_ui, 12, credit1) / 2, box.y + box.h + 18, credit1, T.dim);
    gfx_text(f_ui, 12, cx - font_width(f_ui, 12, credit2) / 2, box.y + box.h + 38, credit2, T.dim);
}

const AppInfo apps[APP_COUNT] = {
    {"Terminal", "terminal", "Command line for FOS", 380, 220, 680, 420, term_draw, 0, term_key},
    {"Files", "files", "Browse loaded boot assets", 460, 280, 720, 460, files_draw, files_widget, files_key},
    {"System Monitor", "monitor", "CPU, memory and display status", 420, 360, 640, 520, monitor_draw, 0, 0},
    {"Task Manager", "monitor", "Manage running applications", 380, 240, 520, 380, tasks_draw, tasks_widget, 0},
    {"System Settings", "settings", "Theme, wallpaper, panel and clock", 520, 300, 640, 540, settings_draw, settings_widget, settings_key},
    {"About FOS", "about", "Version and system information", 440, 440, 480, 500, about_draw, 0, 0}
};
