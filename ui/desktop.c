#include "ui.h"

Window wins[MAX_WINDOWS];
Theme T;
int theme_dark;
int theme_style;
int glass_surfaces;
uint32_t accent = 0xff3daee9u;
Font *f_ui, *f_bold, *f_mono;
int mouse_x, mouse_y;
int panel_top, panel_size = 1, clock_24h = 1, show_date = 1;
int key_ctrl, key_alt, key_shift;
uint64_t frame_ms_history[120];
int frame_ms_head;
uint64_t boot_ms;
int wall_count, wall_index;

typedef struct { int owner, id; Rect r; } Widget;
_Static_assert(sizeof(Widget) == 24, "FOS Fabric ABI requires 24-byte widget records");
typedef struct { char name[24]; int size; Image *img; } IconEntry;

static int sw, sh;
static Rect damage;
static int zorder[MAX_WINDOWS], zcount, active = -1;
static Image *wall, *cursor_img;
static int launcher_open, ctx_open, volume_open, volume_level = 65, volume_muted;
static int ctx_x, ctx_y;
static char query[48];
static int query_len, launcher_sel;
static int desktop_sel = -1;
static Widget widgets[384];
static int widget_count, cur_owner, hover_owner, hover_id, hover_dirty;
static Rect hover_rect;
static int ui_round;
static IconEntry icon_cache[256];
static int icon_count;
static const char *wall_paths[8];
static char wall_pretty[8][40];
static Image *wall_thumbs[8];
static char toast_title[48], toast_body[96];
static uint64_t toast_until;
static int drag_index = -1, drag_dx, drag_dy, drag_from_max, drag_press_x, drag_press_y;
static int resize_index = -1, resize_zone_bits, resize_ox, resize_oy, resize_ow, resize_oh, resize_mx, resize_my;
static int snap_mode;
static uint64_t last_click_ms;
static int last_click_owner, last_click_id, last_click_x, last_click_y;
#ifdef FOS_FABRIC_RUNTIME
static int old_buttons, mouse_state[4];
#else
static int old_buttons, mouse_index, mouse_packet[3];
#endif
static int e0_pending, caps_lock;
static int last_minute = -1;
static uint64_t last_rtc;
static FosTime now_time;
static uint64_t last_second_tick, last_blink;
int blink_on = 1;

void ui_damage(Rect r) {
    r = rect_intersect(r, (Rect){0, 0, sw, sh});
    if (rect_empty(r)) return;
    damage = rect_union(damage, r);
}

void ui_damage_all(void) { damage = (Rect){0, 0, sw, sh}; }

void ui_set_owner(int owner) { cur_owner = owner; }

void ui_begin(int owner) {
    cur_owner = owner;
#ifdef FOS_FABRIC_RUNTIME
    fos_ui_begin(widgets, &widget_count, owner);
#else
    int j = 0;
    for (int i = 0; i < widget_count; ++i)
        if (widgets[i].owner != owner) widgets[j++] = widgets[i];
    widget_count = j;
#endif
}

int ui_widget(int id, Rect r) {
#ifdef FOS_FABRIC_RUNTIME
    return fos_ui_widget(widgets, &widget_count, cur_owner, id, &r, hover_owner, hover_id);
#else
    if (widget_count < (int)(sizeof widgets / sizeof widgets[0])) widgets[widget_count++] = (Widget){cur_owner, id, r};
    return hover_owner == cur_owner && hover_id == id;
#endif
}

int ui_hovered(int id) {
#ifdef FOS_FABRIC_RUNTIME
    return fos_ui_hovered(cur_owner, id, hover_owner, hover_id);
#else
    return hover_owner == cur_owner && hover_id == id;
#endif
}

static int text_y(Font *f, int px, Rect r) { return r.y + (r.h - font_line(f, px)) / 2; }

static void text_center(Font *f, int px, Rect r, const char *s, uint32_t c) {
    gfx_text(f, px, r.x + (r.w - font_width(f, px, s)) / 2, text_y(f, px, r), s, c);
}

int ui_button(int id, Rect r, const char *label, int selected) {
    int hv = ui_widget(id, r);
    uint32_t bg = selected ? accent : (hv ? T.button_hover : T.button);
    uint32_t border = selected ? mix(accent, 0xff000000u, 40) : (hv ? accent : T.sep);
    gfx_round_border(r.x, r.y, r.w, r.h, 5, bg, border);
    text_center(f_ui, 13, r, label, selected ? 0xffffffffu : T.text);
    return hv;
}

void theme_apply(int dark) {
    int previous_style = theme_style;
    theme_style = dark;
    theme_dark = dark != 0;
    if (dark == 0) {
        T = (Theme){ rgb(239, 240, 241), rgb(252, 252, 252), rgb(49, 54, 59), rgb(112, 125, 138), rgb(222, 225, 228),
                     rgb(239, 240, 241), rgb(196, 201, 205), argb(238, 239, 240, 241), rgb(246, 247, 248),
                     rgb(255, 255, 255), rgb(255, 255, 255), argb(250, 247, 248, 249), rgb(27, 30, 32), rgb(222, 226, 228) };
    } else if (dark == 2) {
        if (previous_style != 2) accent = 0xff9b59b6u;
        T = (Theme){ rgb(27, 29, 38), rgb(18, 20, 28), rgb(232, 234, 242), rgb(150, 155, 174), rgb(25, 27, 36),
                     rgb(20, 22, 30), rgb(53, 56, 72), argb(238, 22, 24, 33), rgb(38, 40, 52),
                     rgb(54, 57, 72), rgb(28, 30, 40), argb(250, 31, 33, 45), rgb(15, 17, 24), rgb(222, 226, 238) };
    } else {
        T = (Theme){ rgb(49, 54, 59), rgb(35, 38, 41), rgb(239, 240, 241), rgb(161, 169, 177), rgb(35, 38, 41),
                     rgb(49, 54, 59), rgb(77, 84, 90), argb(238, 35, 38, 41), rgb(59, 64, 69),
                     rgb(72, 78, 84), rgb(27, 30, 32), argb(250, 41, 44, 48), rgb(20, 22, 24), rgb(222, 226, 228) };
    }
    icon_count = 0;
    ui_damage_all();
}

void glass_set(int enabled) {
    glass_surfaces = enabled != 0;
    ui_damage_all();
}

void accent_set(uint32_t c) {
    accent = c | 0xff000000u;
    ui_damage_all();
}

static Image *icon_base(const char *name) {
    for (int i = 0; i < icon_count; ++i)
        if (icon_cache[i].size == 0 && !strcmp(icon_cache[i].name, name)) return icon_cache[i].img;
    char path[48];
    kfmt(path, sizeof path, "icons/%s.png", name);
    const FosModule *m = fos_module_find(path);
    Image *img = m ? png_decode(m->data, m->size) : 0;
    if (icon_count < 256) {
        IconEntry *e = &icon_cache[icon_count++];
        kfmt(e->name, sizeof e->name, "%s", name);
        e->size = 0;
        e->img = img;
    }
    return img;
}

const Image *icon_get(const char *name, int size) {
    for (int i = 0; i < icon_count; ++i)
        if (icon_cache[i].size == size && !strcmp(icon_cache[i].name, name)) return icon_cache[i].img;
    Image *base = icon_base(name);
    if (!base) return 0;
    if (base->w == size) return base;
    Image *scaled = image_resize(base, size, size);
    if (scaled && icon_count < 256) {
        IconEntry *e = &icon_cache[icon_count++];
        kfmt(e->name, sizeof e->name, "%s", name);
        e->size = size;
        e->img = scaled;
    }
    return scaled;
}

void icon_draw(const char *name, int x, int y, int size, uint32_t tint) {
    const Image *img = icon_get(name, size);
    if (!img) return;
    if (tint) gfx_image_tint(img, x, y, tint);
    else if (!strncmp(name, "sym-", 4)) gfx_image_tint(img, x, y, T.text);
    else gfx_image(img, x, y);
}

static int ends_with(const char *s, const char *suffix) {
    size_t a = strlen(s), b = strlen(suffix);
    return a >= b && !strcmp(s + a - b, suffix);
}

static void wall_scan(void) {
    wall_count = 0;
    int n = fos_module_count();
    for (int i = 0; i < n && wall_count < 8; ++i) {
        const FosModule *m = fos_module_at(i);
        if (strncmp(m->name, "wallpapers/", 11) || !ends_with(m->name, ".png") || ends_with(m->name, ".thumb.png")) continue;
        wall_paths[wall_count] = m->name;
        const char *base = m->name + 11;
        char *out = wall_pretty[wall_count];
        int j = 0, up = 1;
        for (; base[j] && base[j] != '.' && j < 38; ++j) {
            char c = base[j] == '-' ? ' ' : base[j];
            if (up && c >= 'a' && c <= 'z') c = (char)(c - 32);
            up = c == ' ';
            out[j] = c;
        }
        out[j] = 0;
        ++wall_count;
    }
}

const char *wall_name(int i) { return wall_pretty[i]; }

const Image *wall_thumb(int i) {
    if (i < 0 || i >= wall_count) return 0;
    if (!wall_thumbs[i]) {
        char path[64];
        int n = (int)strlen(wall_paths[i]) - 4;
        memcpy(path, wall_paths[i], (size_t)n);
        memcpy(path + n, ".thumb.png", 11);
        const FosModule *m = fos_module_find(path);
        if (m) wall_thumbs[i] = png_decode(m->data, m->size);
    }
    return wall_thumbs[i];
}

void wallpaper_set(int i) {
    if (i < 0 || i >= wall_count) return;
    const FosModule *m = fos_module_find(wall_paths[i]);
    if (!m) return;
    Image *src = png_decode(m->data, m->size);
    if (!src) return;
    Image *fit = image_cover(src, sw, sh);
    image_free(src);
    if (!fit) return;
    image_free(wall);
    wall = fit;
    wall_index = i;
    ui_damage_all();
}

static int panel_h(void) {
    static const int hs[3] = {38, 46, 56};
    return hs[panel_size];
}

static Rect panel_rect(void) { int h = panel_h(); return (Rect){0, panel_top ? 0 : sh - h, sw, h}; }
static Rect work_area(void) { int h = panel_h(); return (Rect){0, panel_top ? h : 0, sw, sh - h}; }
static Rect win_rect(const Window *w) { return (Rect){w->x, w->y, w->w, w->h}; }

void panel_apply(void) {
    for (int i = 0; i < MAX_WINDOWS; ++i) {
        Window *w = &wins[i];
        if (!w->open || !w->maximized) continue;
        Rect wa = work_area();
        w->x = wa.x; w->y = wa.y; w->w = wa.w; w->h = wa.h;
    }
    for (int i = 0; i < MAX_WINDOWS; ++i) {
        Window *w = &wins[i];
        if (!w->open || w->maximized) continue;
        Rect wa = work_area();
        if (w->y < wa.y) w->y = wa.y;
        if (w->y + w->h > wa.y + wa.h) w->y = wa.y + wa.h - w->h;
        if (w->y < wa.y) w->y = wa.y;
    }
    ui_damage_all();
}

int find_app(int app) {
#ifdef FOS_FABRIC_RUNTIME
    return fos_wm_find_app(wins, app);
#else
    for (int i = 0; i < MAX_WINDOWS; ++i)
        if (wins[i].open && wins[i].app == app) return i;
    return -1;
#endif
}

static void z_remove(int i) {
#ifdef FOS_FABRIC_RUNTIME
    fos_wm_z_remove(zorder, &zcount, i);
#else
    for (int j = 0; j < zcount; ++j) {
        if (zorder[j] != i) continue;
        for (int k = j; k + 1 < zcount; ++k) zorder[k] = zorder[k + 1];
        --zcount;
        break;
    }
#endif
}

static void raise_window(int i) {
    if (i < 0 || i >= MAX_WINDOWS || !wins[i].open) return;
    int was = active;
#ifdef FOS_FABRIC_RUNTIME
    fos_wm_raise(zorder, &zcount, &active, wins, i);
#else
    z_remove(i);
    zorder[zcount++] = i;
    wins[i].minimized = 0;
    active = i;
#endif
    ui_damage(rect_inflate(win_rect(&wins[i]), 40));
    if (was >= 0 && was != i) ui_damage(rect_inflate(win_rect(&wins[was]), 40));
    ui_damage(panel_rect());
    hover_dirty = 1;
}

static void deactivate_to_top(void) {
#ifdef FOS_FABRIC_RUNTIME
    fos_wm_deactivate_top(zorder, &zcount, &active, wins);
#else
    active = -1;
    for (int j = zcount - 1; j >= 0; --j) {
        int i = zorder[j];
        if (wins[i].open && !wins[i].minimized) { active = i; break; }
    }
#endif
    if (active >= 0) ui_damage(rect_inflate(win_rect(&wins[active]), 40));
    ui_damage(panel_rect());
}

void close_window(int i) {
    if (i < 0 || i >= MAX_WINDOWS || !wins[i].open) return;
    ui_damage(rect_inflate(win_rect(&wins[i]), 40));
#ifdef FOS_FABRIC_RUNTIME
    fos_wm_close(&wins[i]);
#else
    wins[i].open = 0;
#endif
    ui_begin(OWNER_WIN0 + i);
    z_remove(i);
    if (active == i) deactivate_to_top();
    ui_damage(panel_rect());
    hover_dirty = 1;
}

static void minimize_window(int i) {
    ui_damage(rect_inflate(win_rect(&wins[i]), 40));
#ifdef FOS_FABRIC_RUNTIME
    fos_wm_minimize(&wins[i]);
#else
    wins[i].minimized = 1;
#endif
    if (active == i) deactivate_to_top();
    ui_damage(panel_rect());
    hover_dirty = 1;
}

static void toggle_maximize(int i) {
    Window *w = &wins[i];
    ui_damage(rect_inflate(win_rect(w), 40));
#ifdef FOS_FABRIC_RUNTIME
    Rect wa = work_area();
    fos_wm_toggle_maximize(w, &wa);
#else
    if (!w->maximized) {
        w->rx = w->x; w->ry = w->y; w->rw = w->w; w->rh = w->h;
        Rect wa = work_area();
        w->x = wa.x; w->y = wa.y; w->w = wa.w; w->h = wa.h;
        w->maximized = 1;
    } else {
        w->x = w->rx; w->y = w->ry; w->w = w->rw; w->h = w->rh;
        w->maximized = 0;
    }
#endif
    ui_damage(rect_inflate(win_rect(w), 40));
    hover_dirty = 1;
}

void open_app(int app) {
    launcher_open = 0;
    ctx_open = 0;
    ui_damage_all();
    int old = find_app(app);
    if (old >= 0) { raise_window(old); return; }
    Rect wa = work_area();
    const AppInfo *a = &apps[app];
#ifdef FOS_FABRIC_RUNTIME
    int slot = fos_wm_create_window(wins, &wa, app, a->def_w, a->def_h, fos_ms());
#else
    int slot = -1, n = 0;
    for (int i = 0; i < MAX_WINDOWS; ++i) {
        if (!wins[i].open) { if (slot < 0) slot = i; } else ++n;
    }
    if (slot >= 0) {
        int w = a->def_w < wa.w - 40 ? a->def_w : wa.w - 40;
        int h = a->def_h < wa.h - 40 ? a->def_h : wa.h - 40;
        int x = wa.x + 90 + n * 34, y = wa.y + 40 + n * 30;
        if (x + w > wa.x + wa.w - 12) x = wa.x + 20;
        if (y + h > wa.y + wa.h - 12) y = wa.y + 12;
        wins[slot] = (Window){ app, x, y, w, h, 1, 0, 0, 0, 0, 0, 0, fos_ms() };
    }
#endif
    if (slot < 0) return;
    raise_window(slot);
}

static void focus_next(void) {
#ifdef FOS_FABRIC_RUNTIME
    int next = fos_wm_focus_next(zorder, &zcount, wins);
    if (next >= 0) raise_window(next);
#else
    if (zcount < 2) return;
    for (int j = 0; j < zcount; ++j) {
        int i = zorder[j];
        if (wins[i].open) { raise_window(i); return; }
    }
#endif
}

void toast(const char *title, const char *body) {
    kfmt(toast_title, sizeof toast_title, "%s", title);
    kfmt(toast_body, sizeof toast_body, "%s", body);
    toast_until = fos_ms() + 7000;
    ui_damage_all();
}

static Rect launcher_rect(void) {
    Rect wa = work_area();
    int h = wa.h - 16 < 580 ? wa.h - 16 : 580;
    return (Rect){8, panel_top ? wa.y + 8 : wa.y + wa.h - 8 - h, 500, h};
}

static const char *ctx_labels[] = {"Open Terminal", "Open Files", "System Settings", 0, "Next Wallpaper", "Toggle Dark Theme"};
#define CTX_ITEMS 6

static Rect ctx_rect(void) {
    int w = 230, h = 16 + 5 * 30 + 10;
    int x = ctx_x, y = ctx_y;
    if (x + w > sw - 4) x = sw - 4 - w;
    if (y + h > sh - 4) y = sh - 4 - h;
    return (Rect){x, y, w, h};
}

static Rect volume_rect(void) {
    Rect wa = work_area();
    return (Rect){sw - 266, panel_top ? wa.y + 8 : wa.y + wa.h - 8 - 100, 256, 100};
}

static Rect toast_rect(void) {
    Rect wa = work_area();
    return (Rect){sw - 364, wa.y + wa.h - 96, 348, 80};
}

static int weekday(int y, int m, int d) {
    static const int t[12] = {0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4};
    if (m < 3) --y;
    return (y + y / 4 - y / 100 + y / 400 + t[m - 1] + d) % 7;
}

static const char *month_names[12] = {"Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"};
static const char *day_names[7] = {"Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"};

static void clock_strings(char *time_s, size_t tcap, char *date_s, size_t dcap) {
    int h = now_time.hour;
    if (clock_24h) {
        kfmt(time_s, tcap, "%02d:%02d", h, now_time.minute);
    } else {
        int h12 = h % 12 ? h % 12 : 12;
        kfmt(time_s, tcap, "%d:%02d %s", h12, now_time.minute, h >= 12 ? "PM" : "AM");
    }
    int mo = now_time.month >= 1 && now_time.month <= 12 ? now_time.month : 1;
    kfmt(date_s, dcap, "%s, %s %d", day_names[weekday(now_time.year, mo, now_time.day > 0 ? now_time.day : 1)], month_names[mo - 1], now_time.day);
}

static void draw_wallpaper(void) {
    if (wall) gfx_copy_image(wall, 0, 0);
    else gfx_fill(0, 0, sw, sh, rgb(32, 80, 120));
}

static const int desk_apps[3] = {APP_TERMINAL, APP_FILES, APP_SETTINGS};

static Rect desk_icon_rect(int i) { return (Rect){16, 16 + i * 104, 92, 98}; }

static void draw_desktop_icons(void) {
    ui_begin(OWNER_DESKTOP);
    for (int i = 0; i < 3; ++i) {
        Rect r = desk_icon_rect(i);
        int hv = ui_widget(i + 1, r);
        if (desktop_sel == i) gfx_round_border(r.x, r.y, r.w, r.h, 6, with_alpha(accent, 90), with_alpha(accent, 200));
        else if (hv) gfx_round(r.x, r.y, r.w, r.h, 6, argb(40, 255, 255, 255));
        icon_draw(apps[desk_apps[i]].icon, r.x + (r.w - 48) / 2, r.y + 8, 48, 0);
        const char *label = apps[desk_apps[i]].name;
        char fitted[32];
        font_fit(f_ui, 13, label, r.w - 4, fitted, sizeof fitted);
        int tw = font_width(f_ui, 13, fitted);
        gfx_text_shadow(f_ui, 13, r.x + (r.w - tw) / 2, r.y + 64, fitted, 0xffffffffu, argb(150, 0, 0, 0));
    }
}

static void draw_glyph_buttons(Window *w, int act) {
    for (int k = 0; k < 3; ++k) {
        int id = WID_MIN + k;
        Rect b = {w->x + w->w - 100 + k * 32, w->y + 5, 28, 24};
        int hv = ui_widget(id, b);
        if (hv) gfx_round(b.x, b.y, b.w, b.h, 5, id == WID_CLOSE ? rgb(218, 68, 83) : T.button_hover);
        uint32_t c = (hv && id == WID_CLOSE) ? 0xffffffffu : (act ? T.text : T.dim);
        float cx = (float)b.x + 14.0f, cy = (float)b.y + 12.0f;
        if (id == WID_MIN) {
            gfx_line(cx - 5, cy + 1.5f, cx + 5, cy + 1.5f, c);
            gfx_line(cx - 5, cy + 2.0f, cx + 5, cy + 2.0f, c);
        } else if (id == WID_MAX) {
            if (w->maximized) {
                gfx_round_border((int)cx - 3, (int)cy - 5, 8, 8, 1, 0, c);
                gfx_round_border((int)cx - 5, (int)cy - 3, 8, 8, 1, 0, c);
            } else {
                gfx_round_border((int)cx - 5, (int)cy - 5, 10, 10, 1, 0, c);
            }
        } else {
            gfx_line(cx - 4.5f, cy - 4.5f, cx + 4.5f, cy + 4.5f, c);
            gfx_line(cx + 4.5f, cy - 4.5f, cx - 4.5f, cy + 4.5f, c);
        }
    }
}

void ui_content_bg(Rect c, uint32_t color) {
    int r = ui_round ? 7 : 0;
    gfx_shape(c.x, c.y, c.w, c.h, 0, 0, r, r, color, 0, 0);
}

static void draw_window(int i) {
    Window *w = &wins[i];
    if (!w->open || w->minimized) return;
    const AppInfo *a = &apps[w->app];
    int act = i == active;
    int r = w->maximized ? 0 : 8;
    ui_round = r != 0;
    ui_begin(OWNER_WIN0 + i);
    if (!w->maximized) gfx_shadow(w->x, w->y, w->w, w->h, 8, act ? 30 : 20, act ? 10 : 5, act ? 105 : 60);
    gfx_shape(w->x, w->y, w->w, w->h, r, r, r, r, T.window, 0, 0);
    gfx_shape(w->x, w->y, w->w, TITLE_H, r, r, 0, 0, act ? T.title : T.title_off, 0, 0);
    gfx_fill(w->x, w->y + TITLE_H - 1, w->w, 1, T.sep);
    icon_draw(a->icon, w->x + 11, w->y + 8, 18, 0);
    char title[64];
    font_fit(f_bold, 14, a->name, w->w - 170, title, sizeof title);
    gfx_text(f_bold, 14, w->x + 36, w->y + (TITLE_H - font_line(f_bold, 14)) / 2, title, act ? T.text : T.dim);
    draw_glyph_buttons(w, act);
    Rect content = {w->x + 1, w->y + TITLE_H, w->w - 2, w->h - TITLE_H - 1};
    Rect saved = gfx_get_clip();
    gfx_set_clip(rect_intersect(saved, content));
    a->draw(w, content);
    gfx_set_clip(saved);
    gfx_shape(w->x, w->y, w->w, w->h, r, r, r, r, 0, 1, T.sep);
}

static void draw_floating_surface(Rect r, int radius) {
    if (!glass_surfaces) {
        gfx_round_border(r.x, r.y, r.w, r.h, radius, T.popup, T.sep);
        return;
    }
    gfx_round_border(r.x, r.y, r.w, r.h, radius, with_alpha(T.popup, 208),
                     argb(theme_dark ? 112 : 150, 255, 255, 255));
    if (r.w > 2 && r.h > 2) {
        gfx_shape(r.x + 1, r.y + 1, r.w - 2, 12, radius - 1, radius - 1, 0, 0,
                  argb(theme_dark ? 22 : 32, 255, 255, 255), 0, 0);
    }
}

static void draw_panel(void) {
    Rect p = panel_rect();
    ui_begin(OWNER_PANEL);
    gfx_fill(p.x, p.y, p.w, p.h, glass_surfaces ? with_alpha(T.panel, 216) : T.panel);
    gfx_fill(p.x, panel_top ? p.y + p.h - 1 : p.y, p.w, 1,
             glass_surfaces ? argb(145, 255, 255, 255) : T.sep);
    int pad = (p.h - 30) / 2;
    Rect lb = {6, p.y + pad - 1, p.h - 4, p.h - 2 * pad + 2};
    int hv = ui_widget(1, lb);
    gfx_round(lb.x, lb.y, lb.w, lb.h, 7, launcher_open || hv ? mix(accent, 0xffffffffu, 30) : accent);
    text_center(f_bold, 18, lb, "F", 0xffffffffu);
    int tx = lb.x + lb.w + 10;
    for (int i = 0; i < MAX_WINDOWS; ++i) {
        Window *w = &wins[i];
        if (!w->open) continue;
        Rect b = {tx, p.y + 4, 168, p.h - 8};
        int thv = ui_widget(100 + i, b);
        int act = i == active && !w->minimized;
        if (act) gfx_round(b.x, b.y, b.w, b.h, 6, theme_dark ? argb(255, 70, 76, 82) : argb(255, 215, 219, 223));
        else if (thv) gfx_round(b.x, b.y, b.w, b.h, 6, theme_dark ? argb(255, 58, 63, 68) : argb(255, 228, 231, 234));
        icon_draw(apps[w->app].icon, b.x + 10, b.y + (b.h - 22) / 2, 22, 0);
        char label[40];
        font_fit(f_ui, 13, apps[w->app].name, b.w - 48, label, sizeof label);
        gfx_text(f_ui, 13, b.x + 38, text_y(f_ui, 13, b), label, w->minimized ? T.dim : T.text);
        if (act) gfx_round(b.x + 14, b.y + b.h - 4, b.w - 28, 3, 1, accent);
        else if (!w->minimized) gfx_round(b.x + 40, b.y + b.h - 3, b.w - 80, 2, 1, with_alpha(accent, 140));
        tx += b.w + 4;
    }
    Rect sd = {p.w - 10, p.y, 10, p.h};
    int shv = ui_widget(2, sd);
    gfx_fill(sd.x, sd.y + 4, 1, sd.h - 8, T.sep);
    if (shv) gfx_fill(sd.x, sd.y, sd.w, sd.h, with_alpha(accent, 70));
    char ts[16], ds[24];
    clock_strings(ts, sizeof ts, ds, sizeof ds);
    int dw = font_width(f_ui, 12, ds), tw = font_width(f_bold, 14, ts);
    int cw = (show_date ? (dw > tw ? dw : tw) : tw) + 20;
    Rect cr = {sd.x - cw - 4, p.y + 3, cw, p.h - 6};
    int chv = ui_widget(3, cr);
    if (chv) gfx_round(cr.x, cr.y, cr.w, cr.h, 6, T.button_hover);
    if (show_date) {
        gfx_text(f_bold, 14, cr.x + (cr.w - tw) / 2, cr.y + (cr.h - 34) / 2, ts, T.text);
        gfx_text(f_ui, 12, cr.x + (cr.w - dw) / 2, cr.y + (cr.h - 34) / 2 + 18, ds, T.dim);
    } else {
        text_center(f_bold, 14, cr, ts, T.text);
    }
    Rect vr = {cr.x - 34, p.y + (p.h - 30) / 2, 30, 30};
    int vhv = ui_widget(4, vr);
    if (vhv || volume_open) gfx_round(vr.x, vr.y, vr.w, vr.h, 6, T.button_hover);
    icon_draw(volume_muted ? "sym-muted" : "sym-volume", vr.x + 5, vr.y + 5, 20, 0);
    Rect nr = {vr.x - 34, vr.y, 30, 30};
    int nhv = ui_widget(5, nr);
    if (nhv) gfx_round(nr.x, nr.y, nr.w, nr.h, 6, T.button_hover);
    icon_draw("sym-network", nr.x + 5, nr.y + 5, 20, 0);
}

static int contains_ci(const char *hay, const char *needle) {
    if (!*needle) return 1;
    for (; *hay; ++hay) {
        const char *h = hay, *n = needle;
        while (*h && *n) {
            char a = *h, b = *n;
            if (a >= 'A' && a <= 'Z') a = (char)(a + 32);
            if (b >= 'A' && b <= 'Z') b = (char)(b + 32);
            if (a != b) break;
            ++h;
            ++n;
        }
        if (!*n) return 1;
    }
    return 0;
}

static int launcher_filter(int *out) {
    int n = 0;
    for (int i = 0; i < APP_COUNT; ++i)
        if (contains_ci(apps[i].name, query)) out[n++] = i;
    return n;
}

static void draw_launcher(void) {
    Rect r = launcher_rect();
    ui_begin(OWNER_LAUNCHER);
    gfx_shadow(r.x, r.y, r.w, r.h, 10, 26, 8, 110);
    draw_floating_surface(r, 10);
    gfx_circle(r.x + 40, r.y + 38, 20, accent);
    text_center(f_bold, 20, (Rect){r.x + 20, r.y + 18, 40, 40}, "F", 0xffffffffu);
    gfx_text(f_bold, 18, r.x + 72, r.y + 20, "FOS Desktop", T.text);
    char ver[48];
    kfmt(ver, sizeof ver, "Fabric Operating System %s", FOS_VERSION);
    gfx_text(f_ui, 12, r.x + 72, r.y + 44, ver, T.dim);
    Rect sb = {r.x + 16, r.y + 72, r.w - 32, 36};
    gfx_round_border(sb.x, sb.y, sb.w, sb.h, 7, T.field, T.sep);
    icon_draw("sym-search", sb.x + 10, sb.y + 9, 18, 0);
    if (query_len) {
        int ex = gfx_text(f_ui, 14, sb.x + 38, text_y(f_ui, 14, sb), query, T.text);
        if (blink_on) gfx_fill(ex + 1, sb.y + 8, 1, sb.h - 16, T.text);
    } else {
        gfx_text(f_ui, 14, sb.x + 38, text_y(f_ui, 14, sb), "Search applications...", T.dim);
        if (blink_on) gfx_fill(sb.x + 37, sb.y + 8, 1, sb.h - 16, T.text);
    }
    int list[APP_COUNT];
    int n = launcher_filter(list);
    if (launcher_sel >= n) launcher_sel = n ? n - 1 : 0;
    gfx_text(f_bold, 12, r.x + 20, r.y + 122, n ? "APPLICATIONS" : "NO MATCHING APPLICATIONS", T.dim);
    int y = r.y + 144;
    for (int k = 0; k < n && y + 56 <= r.y + r.h - 62; ++k, y += 58) {
        const AppInfo *a = &apps[list[k]];
        Rect it = {r.x + 10, y, r.w - 20, 54};
        int hv = ui_widget(10 + list[k], it);
        if (k == launcher_sel || hv) {
            gfx_round(it.x, it.y, it.w, it.h, 7, k == launcher_sel ? with_alpha(accent, 60) : T.button_hover);
            if (k == launcher_sel) gfx_round(it.x, it.y + 10, 3, it.h - 20, 1, accent);
        }
        icon_draw(a->icon, it.x + 12, it.y + 9, 36, 0);
        gfx_text(f_ui, 15, it.x + 62, it.y + 8, a->name, T.text);
        gfx_text(f_ui, 12, it.x + 62, it.y + 29, a->desc, T.dim);
    }
    int fy = r.y + r.h - 56;
    gfx_fill(r.x + 1, fy, r.w - 2, 1, T.sep);
    Rect b1 = {r.x + 16, fy + 11, 128, 34}, b2 = {r.x + 152, fy + 11, 112, 34};
    int h1 = ui_widget(50, b1), h2 = ui_widget(51, b2);
    if (h1) gfx_round(b1.x, b1.y, b1.w, b1.h, 6, T.button_hover);
    if (h2) gfx_round(b2.x, b2.y, b2.w, b2.h, 6, T.button_hover);
    icon_draw("sym-shutdown", b1.x + 8, b1.y + 8, 18, 0);
    gfx_text(f_ui, 14, b1.x + 34, text_y(f_ui, 14, b1), "Shut Down", T.text);
    icon_draw("sym-reboot", b2.x + 8, b2.y + 8, 18, 0);
    gfx_text(f_ui, 14, b2.x + 34, text_y(f_ui, 14, b2), "Restart", T.text);
}

static void draw_ctx(void) {
    Rect r = ctx_rect();
    ui_begin(OWNER_CTX);
    gfx_shadow(r.x, r.y, r.w, r.h, 8, 20, 6, 100);
    draw_floating_surface(r, 8);
    int y = r.y + 8;
    for (int i = 0; i < CTX_ITEMS; ++i) {
        if (!ctx_labels[i]) {
            gfx_fill(r.x + 10, y + 4, r.w - 20, 1, T.sep);
            y += 10;
            continue;
        }
        Rect it = {r.x + 6, y, r.w - 12, 30};
        int hv = ui_widget(i + 1, it);
        if (hv) gfx_round(it.x, it.y, it.w, it.h, 5, with_alpha(accent, 70));
        const char *label = ctx_labels[i];
        char tmp[40];
        if (i == 5) { kfmt(tmp, sizeof tmp, "%s", theme_dark ? "Switch to Light Theme" : "Switch to Dark Theme"); label = tmp; }
        gfx_text(f_ui, 14, it.x + 14, text_y(f_ui, 14, it), label, T.text);
        y += 30;
    }
}

static void draw_volume(void) {
    Rect r = volume_rect();
    ui_begin(OWNER_VOLUME);
    gfx_shadow(r.x, r.y, r.w, r.h, 10, 22, 6, 100);
    draw_floating_surface(r, 10);
    gfx_text(f_bold, 14, r.x + 16, r.y + 12, "Volume", T.text);
    char pct[8];
    kfmt(pct, sizeof pct, "%d%%", volume_muted ? 0 : volume_level);
    gfx_text(f_ui, 13, r.x + r.w - 16 - font_width(f_ui, 13, pct), r.y + 13, pct, T.dim);
    Rect track = {r.x + 16, r.y + 46, r.w - 32, 6};
    ui_widget(1, (Rect){track.x - 4, track.y - 10, track.w + 8, 26});
    gfx_round(track.x, track.y, track.w, track.h, 3, T.sep);
    int fill = (volume_muted ? 0 : volume_level) * track.w / 100;
    if (fill > 0) gfx_round(track.x, track.y, fill, track.h, 3, accent);
    gfx_circle(track.x + fill, track.y + 3, 8, accent);
    gfx_circle(track.x + fill, track.y + 3, 5, T.popup);
    Rect mb = {r.x + 16, r.y + 66, 100, 26};
    ui_button(2, mb, volume_muted ? "Unmute" : "Mute", 0);
    gfx_text(f_ui, 11, r.x + 124, r.y + 71, "No audio device", T.dim);
}

static void draw_toast(void) {
    if (!toast_until) return;
    Rect r = toast_rect();
    ui_begin(OWNER_TOAST);
    ui_widget(1, r);
    gfx_shadow(r.x, r.y, r.w, r.h, 10, 22, 6, 110);
    draw_floating_surface(r, 10);
    gfx_round(r.x + 1, r.y + 16, 3, r.h - 32, 1, accent);
    const Image *info = icon_get("sym-info", 32);
    if (info) gfx_image(info, r.x + 16, r.y + (r.h - 32) / 2);
    char body[96];
    font_fit(f_ui, 13, toast_body, r.w - 80, body, sizeof body);
    int title_line = font_line(f_bold, 14), body_line = font_line(f_ui, 13);
    int gap = 4, text_height = title_line + gap + body_line;
    int text_y = r.y + (r.h - text_height) / 2;
    gfx_text(f_bold, 14, r.x + 62, text_y, toast_title, T.text);
    gfx_text(f_ui, 13, r.x + 62, text_y + title_line + gap, body, T.dim);
}

static Rect snap_rect(void) {
    Rect wa = work_area();
    if (snap_mode == 1) return (Rect){wa.x + 6, wa.y + 6, wa.w - 12, wa.h - 12};
    if (snap_mode == 2) return (Rect){wa.x + 6, wa.y + 6, wa.w / 2 - 9, wa.h - 12};
    if (snap_mode == 3) return (Rect){wa.x + wa.w / 2 + 3, wa.y + 6, wa.w / 2 - 9, wa.h - 12};
    return (Rect){0, 0, 0, 0};
}

static void compose(Rect dmg) {
    gfx_set_clip(dmg);
    draw_wallpaper();
    draw_desktop_icons();
    for (int j = 0; j < zcount; ++j) {
        int i = zorder[j];
        if (!wins[i].open || wins[i].minimized) continue;
        Rect extent = rect_inflate(win_rect(&wins[i]), 44);
        if (rect_empty(rect_intersect(extent, dmg))) continue;
        draw_window(i);
    }
    gfx_set_clip(dmg);
    if (snap_mode) {
        Rect s = snap_rect();
        gfx_round_border(s.x, s.y, s.w, s.h, 10, with_alpha(accent, 70), with_alpha(accent, 220));
    }
    draw_panel();
    if (launcher_open) draw_launcher();
    if (volume_open) draw_volume();
    if (toast_until) draw_toast();
    if (ctx_open) draw_ctx();
}

static int win_at(int x, int y) {
#ifdef FOS_FABRIC_RUNTIME
    return fos_wm_window_at(zorder, &zcount, wins, x, y);
#else
    for (int j = zcount - 1; j >= 0; --j) {
        int i = zorder[j];
        Window *w = &wins[i];
        if (!w->open || w->minimized) continue;
        Rect r = win_rect(w);
        if (!w->maximized) r = rect_inflate(r, 4);
        if (rect_hit(r, x, y)) return i;
    }
    return -1;
#endif
}

static int container_at(int x, int y) {
    if (ctx_open && rect_hit(ctx_rect(), x, y)) return OWNER_CTX;
    if (launcher_open && rect_hit(launcher_rect(), x, y)) return OWNER_LAUNCHER;
    if (volume_open && rect_hit(volume_rect(), x, y)) return OWNER_VOLUME;
    if (toast_until && rect_hit(toast_rect(), x, y)) return OWNER_TOAST;
    if (rect_hit(panel_rect(), x, y)) return OWNER_PANEL;
    int i = win_at(x, y);
    if (i >= 0) return OWNER_WIN0 + i;
    return OWNER_DESKTOP;
}

static int find_widget(int x, int y, Widget *out) {
    int owner = container_at(x, y);
#ifdef FOS_FABRIC_RUNTIME
    return fos_ui_find_widget(widgets, &widget_count, owner, x, y, out);
#else
    for (int i = widget_count - 1; i >= 0; --i) {
        if (widgets[i].owner == owner && rect_hit(widgets[i].r, x, y)) { *out = widgets[i]; return 1; }
    }
    return 0;
#endif
}

static void update_hover(void) {
    hover_dirty = 0;
    Widget w;
    int found = find_widget(mouse_x, mouse_y, &w);
    int owner = found ? w.owner : OWNER_NONE, id = found ? w.id : 0;
    if (owner == hover_owner && id == hover_id) return;
    ui_damage(rect_inflate(hover_rect, 2));
    hover_owner = owner;
    hover_id = id;
    hover_rect = found ? w.r : (Rect){0, 0, 0, 0};
    ui_damage(rect_inflate(hover_rect, 2));
}

static void close_popups(void) {
    if (launcher_open) { launcher_open = 0; ui_damage(rect_inflate(launcher_rect(), 4)); }
    if (volume_open) { volume_open = 0; ui_damage(rect_inflate(volume_rect(), 4)); }
    if (ctx_open) { ctx_open = 0; ui_damage(rect_inflate(ctx_rect(), 4)); }
    hover_dirty = 1;
}

static void launcher_toggle(void) {
    if (launcher_open) { close_popups(); return; }
    close_popups();
    launcher_open = 1;
    query[0] = 0;
    query_len = 0;
    launcher_sel = 0;
    ui_damage(rect_inflate(launcher_rect(), 4));
    hover_dirty = 1;
}

static void launcher_launch(int k) {
    int list[APP_COUNT];
    int n = launcher_filter(list);
    if (k < 0 || k >= n) return;
    int app = list[k];
    close_popups();
    open_app(app);
}

static void set_volume_from_mouse(void) {
    Rect r = volume_rect();
    int v = (mouse_x - (r.x + 16)) * 100 / (r.w - 32);
    volume_level = v < 0 ? 0 : (v > 100 ? 100 : v);
    volume_muted = 0;
    ui_damage(rect_inflate(r, 2));
    ui_damage(panel_rect());
}

static void next_wallpaper(void) {
    if (wall_count) wallpaper_set((wall_index + 1) % wall_count);
}

static void owner_click(int owner, int id, int x, int y, int dbl) {
    (void)x; (void)y;
    if (owner == OWNER_PANEL) {
        if (id == 1) { launcher_toggle(); return; }
        if (id == 2) {
            int any_visible = 0;
            for (int i = 0; i < MAX_WINDOWS; ++i) if (wins[i].open && !wins[i].minimized) any_visible = 1;
            for (int i = 0; i < MAX_WINDOWS; ++i) {
                if (!wins[i].open) continue;
                if (any_visible) { wins[i].minimized = 1; } else { wins[i].minimized = 0; }
            }
            if (any_visible) { active = -1; } else deactivate_to_top();
            ui_damage_all();
            return;
        }
        if (id == 3) { open_app(APP_SETTINGS); return; }
        if (id == 4) {
            close_popups();
            volume_open = 1;
            ui_damage(rect_inflate(volume_rect(), 4));
            hover_dirty = 1;
            return;
        }
        if (id == 5) { toast("Network", "No network adapter driver is available yet."); return; }
        if (id >= 100 && id < 100 + MAX_WINDOWS) {
            int i = id - 100;
            if (i == active && !wins[i].minimized) minimize_window(i);
            else raise_window(i);
        }
    } else if (owner == OWNER_LAUNCHER) {
        if (id >= 10 && id < 10 + APP_COUNT) {
            int list[APP_COUNT];
            int n = launcher_filter(list);
            for (int k = 0; k < n; ++k) if (list[k] == id - 10) { launcher_launch(k); return; }
        } else if (id == 50) {
            fos_poweroff();
        } else if (id == 51) {
            fos_reboot();
        }
    } else if (owner == OWNER_CTX) {
        int item = id - 1;
        close_popups();
        if (item == 0) open_app(APP_TERMINAL);
        else if (item == 1) open_app(APP_FILES);
        else if (item == 2) open_app(APP_SETTINGS);
        else if (item == 4) next_wallpaper();
        else if (item == 5) theme_apply(!theme_dark);
    } else if (owner == OWNER_VOLUME) {
        if (id == 1) set_volume_from_mouse();
        else if (id == 2) { volume_muted = !volume_muted; ui_damage(rect_inflate(volume_rect(), 2)); ui_damage(panel_rect()); }
    } else if (owner == OWNER_TOAST) {
        toast_until = 0;
        ui_damage(rect_inflate(toast_rect(), 24));
    } else if (owner == OWNER_DESKTOP) {
        int i = id - 1;
        if (desktop_sel != i) { desktop_sel = i; ui_damage(desk_icon_rect(0)); ui_damage(desk_icon_rect(1)); ui_damage(desk_icon_rect(2)); }
        if (dbl) open_app(desk_apps[i]);
    } else if (owner >= OWNER_WIN0) {
        int i = owner - OWNER_WIN0;
        if (id == WID_MIN) minimize_window(i);
        else if (id == WID_MAX) toggle_maximize(i);
        else if (id == WID_CLOSE) close_window(i);
        else if (apps[wins[i].app].widget) {
            apps[wins[i].app].widget(&wins[i], id);
            ui_damage(win_rect(&wins[i]));
        }
    }
}

static int resize_zone(const Window *w, int x, int y) {
#ifdef FOS_FABRIC_RUNTIME
    return fos_wm_resize_zone(w, x, y);
#else
    if (w->maximized) return 0;
    int z = 0;
    if (x < w->x + 6) z |= 1;
    if (x >= w->x + w->w - 6) z |= 2;
    if (y < w->y + 6) z |= 4;
    if (y >= w->y + w->h - 6) z |= 8;
    return z;
#endif
}

static void mouse_press(int x, int y) {
    uint64_t now = fos_ms();
    int owner = container_at(x, y);
    Widget wd;
    int found = find_widget(x, y, &wd);
    if (ctx_open && owner != OWNER_CTX) { close_popups(); return; }
    if (launcher_open && owner != OWNER_LAUNCHER) {
        int on_button = owner == OWNER_PANEL && found && wd.id == 1;
        close_popups();
        if (on_button) return;
    }
    if (volume_open && owner != OWNER_VOLUME) {
        int on_button = owner == OWNER_PANEL && found && wd.id == 4;
        close_popups();
        if (on_button) return;
    }
    int dbl = found && now - last_click_ms < 450 && wd.owner == last_click_owner && wd.id == last_click_id &&
              (x - last_click_x) * (x - last_click_x) + (y - last_click_y) * (y - last_click_y) < 64;
    if (owner >= OWNER_WIN0) {
        int i = owner - OWNER_WIN0;
        raise_window(i);
        Window *w = &wins[i];
        if (found && wd.owner == owner) {
            owner_click(owner, wd.id, x, y, 0);
        } else {
            int z = resize_zone(w, x, y);
            int in_title = y >= w->y && y < w->y + TITLE_H && x >= w->x && x < w->x + w->w;
            if (z) {
                resize_index = i;
                resize_zone_bits = z;
                resize_ox = w->x; resize_oy = w->y; resize_ow = w->w; resize_oh = w->h;
                resize_mx = x; resize_my = y;
            } else if (in_title) {
                if (now - last_click_ms < 450 && last_click_owner == owner && last_click_id == -1) {
                    toggle_maximize(i);
                    last_click_ms = 0;
                    return;
                }
                drag_index = i;
                drag_dx = x - w->x;
                drag_dy = y - w->y;
                drag_from_max = w->maximized;
                drag_press_x = x;
                drag_press_y = y;
                last_click_owner = owner;
                last_click_id = -1;
                last_click_ms = now;
                return;
            }
        }
    } else if (found) {
        owner_click(owner, wd.id, x, y, dbl);
    } else if (owner == OWNER_DESKTOP) {
        if (desktop_sel >= 0) { desktop_sel = -1; ui_damage(desk_icon_rect(0)); ui_damage(desk_icon_rect(1)); ui_damage(desk_icon_rect(2)); }
        int was = active;
        active = -1;
        if (was >= 0) ui_damage(rect_inflate(win_rect(&wins[was]), 40));
        ui_damage(panel_rect());
    }
    last_click_ms = now;
    last_click_owner = found ? wd.owner : owner;
    last_click_id = found ? wd.id : 0;
    last_click_x = x;
    last_click_y = y;
    hover_dirty = 1;
}

static void mouse_context(int x, int y) {
    int owner = container_at(x, y);
    close_popups();
    if (owner != OWNER_DESKTOP) return;
    ctx_open = 1;
    ctx_x = x;
    ctx_y = y;
    ui_damage(rect_inflate(ctx_rect(), 4));
    hover_dirty = 1;
}

static void apply_snap(int i) {
    Window *w = &wins[i];
    Rect wa = work_area();
    Rect s = snap_mode == 1 ? wa : (snap_mode == 2 ? (Rect){wa.x, wa.y, wa.w / 2, wa.h} : (Rect){wa.x + wa.w / 2, wa.y, wa.w - wa.w / 2, wa.h});
    ui_damage(rect_inflate(win_rect(w), 40));
    if (snap_mode == 1) {
        if (!w->maximized) toggle_maximize(i);
    } else {
        if (!w->maximized) { w->rx = w->x; w->ry = w->y; w->rw = w->w; w->rh = w->h; }
        w->maximized = 0;
        w->x = s.x; w->y = s.y; w->w = s.w; w->h = s.h;
    }
    ui_damage(rect_inflate(win_rect(w), 40));
}

static void mouse_motion(int buttons) {
    if (drag_index >= 0 && (buttons & 1)) {
        Window *w = &wins[drag_index];
        Rect old = rect_inflate(win_rect(w), 40);
        if (drag_from_max) {
            int dx = mouse_x - drag_press_x, dy = mouse_y - drag_press_y;
            if (dx * dx + dy * dy < 25) return;
            int ratio = (drag_press_x - w->x) * 1000 / (w->w ? w->w : 1);
            w->w = w->rw; w->h = w->rh;
            w->x = mouse_x - w->w * ratio / 1000;
            w->y = mouse_y - 16;
            w->maximized = 0;
            drag_dx = mouse_x - w->x;
            drag_dy = mouse_y - w->y;
            drag_from_max = 0;
        } else {
#ifdef FOS_FABRIC_RUNTIME
            Rect wa = work_area();
            fos_wm_drag(w, mouse_x, mouse_y, drag_dx, drag_dy, wa.y, wa.h);
#else
            Rect wa = work_area();
            w->x = mouse_x - drag_dx;
            w->y = mouse_y - drag_dy;
            if (w->y < wa.y) w->y = wa.y;
            if (w->y > wa.y + wa.h - TITLE_H) w->y = wa.y + wa.h - TITLE_H;
#endif
        }
        int prev = snap_mode;
        snap_mode = mouse_y <= 1 ? 1 : (mouse_x <= 1 ? 2 : (mouse_x >= sw - 2 ? 3 : 0));
        if (snap_mode != prev) { ui_damage_all(); }
        ui_damage(old);
        ui_damage(rect_inflate(win_rect(w), 40));
    } else if (resize_index >= 0 && (buttons & 1)) {
        Window *w = &wins[resize_index];
        const AppInfo *a = &apps[w->app];
        ui_damage(rect_inflate(win_rect(w), 40));
        int dx = mouse_x - resize_mx, dy = mouse_y - resize_my;
#ifdef FOS_FABRIC_RUNTIME
        fos_wm_resize(w, resize_ox, resize_oy, resize_ow, resize_oh, dx, dy, resize_zone_bits, a->min_w, a->min_h);
#else
        int nx = resize_ox, ny = resize_oy, nw = resize_ow, nh = resize_oh;
        if (resize_zone_bits & 1) { nw = resize_ow - dx; if (nw < a->min_w) nw = a->min_w; nx = resize_ox + resize_ow - nw; }
        if (resize_zone_bits & 2) { nw = resize_ow + dx; if (nw < a->min_w) nw = a->min_w; }
        if (resize_zone_bits & 4) { nh = resize_oh - dy; if (nh < a->min_h) nh = a->min_h; ny = resize_oy + resize_oh - nh; }
        if (resize_zone_bits & 8) { nh = resize_oh + dy; if (nh < a->min_h) nh = a->min_h; }
        w->x = nx; w->y = ny; w->w = nw; w->h = nh;
#endif
        ui_damage(rect_inflate(win_rect(w), 40));
    } else if (launcher_open == 0 && volume_open && (buttons & 1)) {
        Widget wd;
        if (find_widget(mouse_x, mouse_y, &wd) && wd.owner == OWNER_VOLUME && wd.id == 1) set_volume_from_mouse();
    }
}

static void mouse_event(int x, int y, int buttons) {
    int ox = mouse_x, oy = mouse_y;
    mouse_x = x < 0 ? 0 : (x >= sw ? sw - 1 : x);
    mouse_y = y < 0 ? 0 : (y >= sh ? sh - 1 : y);
    int pressed = buttons & ~old_buttons, released = old_buttons & ~buttons;
    if (pressed & 2) mouse_context(mouse_x, mouse_y);
    if (pressed & 1) mouse_press(mouse_x, mouse_y);
    if (ox != mouse_x || oy != mouse_y) {
        mouse_motion(buttons);
        if (drag_index < 0 && resize_index < 0) hover_dirty = 1;
    }
    if (released & 1) {
        if (drag_index >= 0 && snap_mode) {
            apply_snap(drag_index);
            snap_mode = 0;
            ui_damage_all();
        }
        drag_index = -1;
        resize_index = -1;
        snap_mode = 0;
        hover_dirty = 1;
    }
    old_buttons = buttons;
}

static void poll_mouse(void) {
#ifdef FOS_FABRIC_RUNTIME
    int value, dx, dy, buttons;
    while ((value = fos_mouse_read()) >= 0) {
        if (fos_mouse_packet_step(mouse_state, (uint8_t)value, &dx, &dy, &buttons))
            mouse_event(mouse_x + dx, mouse_y + dy, buttons);
    }
#else
    int value;
    while ((value = fos_mouse_read()) >= 0) {
        uint8_t v = (uint8_t)value;
        if (mouse_index == 0) {
            if (!(v & 8u)) continue;
            mouse_packet[0] = v;
            mouse_index = 1;
        } else if (mouse_index == 1) {
            mouse_packet[1] = (int8_t)v;
            mouse_index = 2;
        } else {
            mouse_packet[2] = (int8_t)v;
            mouse_index = 0;
            if (mouse_packet[0] & 0xc0) continue;
            mouse_event(mouse_x + mouse_packet[1], mouse_y - mouse_packet[2], mouse_packet[0] & 7);
        }
    }
#endif
}

#ifndef FOS_FABRIC_RUNTIME
static int scancode_to_key(uint8_t c) {
    static const char normal[58] = {0,27,'1','2','3','4','5','6','7','8','9','0','-','=','\b','\t','q','w','e','r','t','y','u','i','o','p','[',']','\n',0,'a','s','d','f','g','h','j','k','l',';','\'','`',0,'\\','z','x','c','v','b','n','m',',','.','/',0,'*',0,' '};
    static const char shifted[58] = {0,27,'!','@','#','$','%','^','&','*','(',')','_','+','\b','\t','Q','W','E','R','T','Y','U','I','O','P','{','}','\n',0,'A','S','D','F','G','H','J','K','L',':','"','~',0,'|','Z','X','C','V','B','N','M','<','>','?',0,'*',0,' '};
    if (c >= 58) return 0;
    int ch = key_shift ? shifted[c] : normal[c];
    if (caps_lock && ch >= 'a' && ch <= 'z') ch -= 32;
    else if (caps_lock && key_shift && ch >= 'A' && ch <= 'Z') ch += 32;
    return ch;
}
#endif

static void launcher_key(int key) {
    int list[APP_COUNT];
    int n = launcher_filter(list);
    if (key == 27) { close_popups(); return; }
    if (key == KEY_UP) { if (launcher_sel > 0) --launcher_sel; }
    else if (key == KEY_DOWN) { if (launcher_sel + 1 < n) ++launcher_sel; }
    else if (key == '\n') { launcher_launch(launcher_sel); return; }
    else if (key == '\b') { if (query_len) query[--query_len] = 0; launcher_sel = 0; }
    else if (key >= 32 && key < 127 && query_len < 40) { query[query_len++] = (char)key; query[query_len] = 0; launcher_sel = 0; }
    ui_damage(rect_inflate(launcher_rect(), 2));
}

static void handle_key(int key, int code) {
    int special = code == 0x5b || code == 0x5c || (key_alt && (code == 0x0f || code == 0x3e)) || (key_ctrl && key_alt && code == 0x14);
    if (!key && !special) return;
    if (code == 0x5b || code == 0x5c) { launcher_toggle(); return; }
    if (key_alt && code == 0x0f) { focus_next(); return; }
    if (key_alt && code == 0x3e) { if (active >= 0) close_window(active); return; }
    if (key_ctrl && key_alt && code == 0x14) { open_app(APP_TERMINAL); return; }
    if (launcher_open) { launcher_key(key); return; }
    if (key == 27) { close_popups(); return; }
    if (active >= 0 && apps[wins[active].app].key) {
        apps[wins[active].app].key(&wins[active], key);
        ui_damage(win_rect(&wins[active]));
    }
}

static void poll_keyboard(void) {
    int value;
    while ((value = fos_keyboard_read()) >= 0) {
        uint8_t c = (uint8_t)value;
        if (c == 0xe0) { e0_pending = 1; continue; }
        int ext = e0_pending;
        e0_pending = 0;
        int release = c & 0x80;
        uint8_t code = c & 0x7f;
        if (code == 0x2a || code == 0x36) { key_shift = !release; continue; }
        if (code == 0x1d) { key_ctrl = !release; continue; }
        if (code == 0x38) { key_alt = !release; continue; }
        if (release) continue;
        if (code == 0x3a && !ext) { caps_lock = !caps_lock; continue; }
        int key = 0;
        if (ext) {
            switch (code) {
                case 0x48: key = KEY_UP; break;
                case 0x50: key = KEY_DOWN; break;
                case 0x4b: key = KEY_LEFT; break;
                case 0x4d: key = KEY_RIGHT; break;
                case 0x47: key = KEY_HOME; break;
                case 0x4f: key = KEY_END; break;
                case 0x53: key = KEY_DELETE; break;
                case 0x49: key = KEY_PGUP; break;
                case 0x51: key = KEY_PGDN; break;
                case 0x35: key = '/'; break;
                case 0x1c: key = '\n'; break;
                default: break;
            }
        } else {
#ifdef FOS_FABRIC_RUNTIME
            key = fos_scancode_to_key(code, key_shift, caps_lock);
#else
            key = scancode_to_key(code);
#endif
        }
        handle_key(key, ext ? code : (code == 0x5b ? 0 : code));
    }
}

void ui_fatal(const char *msg) {
    if (!gfx_px) {
        fos_display_size(&sw, &sh);
        gfx_init(sw, sh);
    }
    for (int i = 0; i < gfx_w * gfx_h; ++i) gfx_px[i] = 0xff1b1e20u;
    gfx_fallback_text(gfx_px, gfx_w, 24, 24, "FOS DESKTOP CANNOT START", 0xffda4453u);
    int y = 64;
    char line[100];
    const char *p = msg;
    while (*p && y + 16 < gfx_h) {
        int n = 0;
        while (p[n] && p[n] != '\n' && n < 96) ++n;
        memcpy(line, p, (size_t)n);
        line[n] = 0;
        gfx_fallback_text(gfx_px, gfx_w, 24, y, line, 0xffeff0f1u);
        y += 20;
        p += n;
        if (*p == '\n') ++p;
    }
    gfx_present((Rect){0, 0, gfx_w, gfx_h}, 0, 0, 0);
    for (;;) fos_idle();
}

static Font *load_font(const char *name) {
    const FosModule *m = fos_module_find(name);
    return m ? font_load(m->data, m->size) : 0;
}

static void timers(uint64_t now) {
    if (now - last_rtc >= 500 || !last_rtc) {
        last_rtc = now ? now : 1;
        fos_rtc(&now_time);
    }
    if (now_time.minute != last_minute) {
        last_minute = now_time.minute;
        ui_damage(panel_rect());
    }
    if (toast_until && now > toast_until) {
        toast_until = 0;
        ui_damage(rect_inflate(toast_rect(), 24));
    }
    if (now - last_blink >= 500) {
        last_blink = now;
        blink_on = !blink_on;
        if (launcher_open) ui_damage(rect_inflate(launcher_rect(), 2));
        int t = find_app(APP_TERMINAL);
        if (t >= 0 && t == active && !wins[t].minimized) ui_damage(win_rect(&wins[t]));
    }
    if (now - last_second_tick >= 1000) {
        last_second_tick = now;
        int m = find_app(APP_MONITOR);
        if (m >= 0 && !wins[m].minimized) ui_damage(win_rect(&wins[m]));
    }
}

void desktop_main(void) {
    boot_ms = fos_ms();
    fos_display_size(&sw, &sh);
    gfx_init(sw, sh);
    if (!gfx_px) for (;;) fos_idle();
    f_ui = load_font("fonts/NotoSans-Regular.ttf");
    f_bold = load_font("fonts/NotoSans-Bold.ttf");
    f_mono = load_font("fonts/NotoSansMono-Regular.ttf");
    if (!f_ui || !f_bold || !f_mono) {
        ui_fatal("Required fonts were not loaded from the boot modules.\n\nExpected GRUB modules named:\n  fonts/NotoSans-Regular.ttf\n  fonts/NotoSans-Bold.ttf\n  fonts/NotoSansMono-Regular.ttf\n\nRebuild the ISO with run.sh or run.ps1 so grub.cfg lists build/iso/boot/assets.");
    }
    theme_apply(0);
    const FosModule *cm = fos_module_find("cursors/left_ptr.png");
    cursor_img = cm ? png_decode(cm->data, cm->size) : 0;
    wall_scan();
    int def = 0;
    for (int i = 0; i < wall_count; ++i) if (!strcmp(wall_pretty[i], "Fabric Blue")) def = i;
    wallpaper_set(def);
    mouse_x = sw / 2;
    mouse_y = sh / 2;
    open_app(APP_TERMINAL);
    open_app(APP_MONITOR);
    raise_window(find_app(APP_TERMINAL));
    char body[96];
    kfmt(body, sizeof body, "%d assets loaded. Press Super or click F to open the launcher.", fos_module_count());
    toast("Welcome to FOS", body);
    ui_damage_all();
    int shown_cx = mouse_x - CURSOR_HOT, shown_cy = mouse_y - CURSOR_HOT;
    for (;;) {
        uint64_t now = fos_ms();
        poll_keyboard();
        poll_mouse();
        timers(now);
        if (hover_dirty) update_hover();
        int cx = mouse_x - CURSOR_HOT, cy = mouse_y - CURSOR_HOT;
        if (!rect_empty(damage)) {
            Rect d = damage;
            damage = (Rect){0, 0, 0, 0};
            uint64_t t0 = fos_ms();
            compose(d);
            gfx_set_clip((Rect){0, 0, sw, sh});
            gfx_present(d, cursor_img, cx, cy);
            if (cursor_img && (cx != shown_cx || cy != shown_cy)) {
                gfx_present((Rect){shown_cx, shown_cy, cursor_img->w, cursor_img->h}, cursor_img, cx, cy);
                gfx_cursor_overlay((Rect){cx, cy, cursor_img->w, cursor_img->h}, cursor_img, cx, cy);
            }
            frame_ms_history[frame_ms_head] = fos_ms() - t0;
            frame_ms_head = (frame_ms_head + 1) % 120;
        } else if (cursor_img && (cx != shown_cx || cy != shown_cy)) {
            gfx_present((Rect){shown_cx, shown_cy, cursor_img->w, cursor_img->h}, cursor_img, cx, cy);
            gfx_cursor_overlay((Rect){cx, cy, cursor_img->w, cursor_img->h}, cursor_img, cx, cy);
        }
        shown_cx = cx;
        shown_cy = cy;
        fos_idle();
    }
}
