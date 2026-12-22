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

_Static_assert(sizeof(Rect) == 16, "FOS Fabric ABI requires 16-byte Rect records");
_Static_assert(sizeof(Window) == 56, "FOS Fabric ABI requires 56-byte Window records");
_Static_assert(offsetof(Window, opened) == 48, "FOS Fabric ABI Window timestamp offset mismatch");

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
extern int theme_style, glass_surfaces;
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
void glass_set(int enabled);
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
#ifdef FOS_FABRIC_RUNTIME
void fos_wm_drag(Window *window, int mouse_x, int mouse_y, int drag_x, int drag_y, int work_y, int work_height);
void fos_wm_resize(Window *window, int origin_x, int origin_y, int origin_width, int origin_height, int delta_x, int delta_y, int zones, int minimum_width, int minimum_height);
int fos_scancode_to_key(uint8_t code, int shift, int caps_lock);
int fos_mouse_packet_step(int state[4], uint8_t value, int *dx, int *dy, int *buttons);
int fos_wm_find_app(Window *windows, int app);
int fos_wm_resize_zone(const Window *window, int x, int y);
void fos_wm_z_remove(int *order, int *count, int index);
void fos_wm_raise(int *order, int *count, int *active, Window *windows, int index);
int fos_wm_deactivate_top(int *order, int *count, int *active, Window *windows);
int fos_wm_focus_next(int *order, int *count, Window *windows);
void fos_wm_close(Window *window);
void fos_wm_minimize(Window *window);
void fos_wm_toggle_maximize(Window *window, const Rect *work_area);
int fos_wm_create_window(Window *windows, const Rect *work_area, int app, int width, int height, uint64_t opened);
int fos_wm_window_at(int *order, int *count, Window *windows, int x, int y);
void fos_ui_begin(void *widgets, int *count, int owner);
int fos_ui_widget(void *widgets, int *count, int owner, int id, const Rect *rect, int hover_owner, int hover_id);
int fos_ui_hovered(int owner, int id, int hover_owner, int hover_id);
int fos_ui_find_widget(void *widgets, int *count, int owner, int x, int y, void *output);
void fabric_app_terminal_print(void *lines, void *colors, void *count, void *scroll, double color, void *text);
double fabric_app_terminal_key(void *input, void *history, void *state, void *terminal_lines);
void fabric_app_files_widget(void *selection, double id);
void fabric_app_files_key(void *selection, double key, double module_count);
void fabric_app_settings_key(void *scroll, double key);
double fabric_app_term_split(void *command);
double fabric_app_term_command(void *command);
double fabric_app_lookup(void *name);
double fabric_app_theme_value(void *name);
double fabric_app_accent_index(void *name);
double fabric_app_settings_action(void *panel_position, void *panel_size, void *clock_format, void *date_visibility, double id);
#endif
