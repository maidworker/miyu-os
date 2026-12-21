#pragma once
#include "fos.h"
#include <stdarg.h>

#define MAX_WINDOWS 12
#define TITLE_H 34
#define CURSOR_HOT 4

enum {
    OWNER_NONE = 0, OWNER_PANEL, OWNER_LAUNCHER, OWNER_CTX, OWNER_VOLUME, OWNER_DESKTOP, OWNER_TOAST, OWNER_WIN0 = 16
};

enum {
    WID_MIN = 1, WID_MAX, WID_CLOSE
};

enum {
    KEY_UP = 0x100, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_HOME, KEY_END, KEY_DELETE, KEY_PGUP, KEY_PGDN
};

enum { APP_TERMINAL, APP_FILES, APP_MONITOR, APP_TASKS, APP_SETTINGS, APP_ABOUT, APP_COUNT };

typedef struct {
    uint32_t window, view, text, dim, title, title_off, sep, panel, button, button_hover, field, popup, term_bg, term_fg;
} Theme;

typedef struct {
    int app, x, y, w, h;
    int open, minimized, maximized;
    int rx, ry, rw, rh;
    uint64_t opened;
} Window;

typedef struct {
    const char *name, *icon, *desc;
    int min_w, min_h, def_w, def_h;
    void (*draw)(Window *w, Rect content);
    void (*widget)(Window *w, int id);
    void (*key)(Window *w, int key);
} AppInfo;

extern const AppInfo apps[APP_COUNT];
extern Window wins[MAX_WINDOWS];
extern Theme T;
extern int theme_dark;
extern uint32_t accent;
extern Font *f_ui, *f_bold, *f_mono;
extern int mouse_x, mouse_y;
extern int panel_top, panel_size, clock_24h, show_date;
extern int wall_count, wall_index;
extern int key_ctrl, key_alt, key_shift;
extern uint64_t frame_ms_history[120];
extern int frame_ms_head;
extern uint64_t boot_ms;
extern int blink_on;

void ui_damage(Rect r);
void ui_damage_all(void);
void ui_begin(int owner);
void ui_content_bg(Rect c, uint32_t color);
int ui_widget(int id, Rect r);
int ui_hovered(int id);
int ui_button(int id, Rect r, const char *label, int selected);
void ui_set_owner(int owner);
void theme_apply(int dark);
void open_app(int app);
void close_window(int i);
int find_app(int app);
void toast(const char *title, const char *body);
void icon_draw(const char *name, int x, int y, int size, uint32_t tint);
const Image *icon_get(const char *name, int size);
const char *wall_name(int i);
const Image *wall_thumb(int i);
void wallpaper_set(int i);
void accent_set(uint32_t c);
void panel_apply(void);
void ui_fatal(const char *msg);
void fmt_size(char *buf, size_t cap, uint64_t bytes);
void fmt_kib(char *buf, size_t cap, uint64_t kib);
