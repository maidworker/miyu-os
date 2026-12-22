#include <stdint.h>
#include "ui.h"

_Static_assert(sizeof(void *) == 8, "FOS Fabric UI bridge requires x86-64 pointers");

extern void fabric_fmt_kib(void *buffer, double capacity, double kib);
extern void fabric_fmt_size(void *buffer, double capacity, double bytes);
extern void fabric_wm_drag(void *window, void *arguments);
extern void fabric_wm_resize(void *window, void *arguments);
extern double fabric_wm_find_app(void *windows, double app);
extern double fabric_wm_resize_zone(void *window, double x, double y);
extern void fabric_wm_z_remove(void *order, void *count, double index);
extern void fabric_wm_raise(void *order, void *count, void *active, void *windows, double index);
extern double fabric_wm_deactivate_top(void *order, void *count, void *active, void *windows);
extern double fabric_wm_focus_next(void *order, void *count, void *windows);
extern void fabric_wm_close(void *window);
extern void fabric_wm_minimize(void *window);
extern void fabric_wm_toggle_maximize(void *window, void *work_area);
extern double fabric_wm_create_window(void *windows, void *work_area, double app, double width, double height, double opened);
extern double fabric_wm_window_at(void *order, void *count, void *windows, double x, double y);
extern void fabric_ui_begin(void *widgets, void *count, double owner);
extern double fabric_ui_widget(void *widgets, void *count, void *rect, void *arguments);
extern double fabric_ui_hovered(double owner, double id, double hover_owner, double hover_id);
extern double fabric_ui_find_widget(void *widgets, void *count, double owner, double x, double y, void *output);
extern double fabric_scancode_to_key(double code, double shift, double caps_lock);
extern double fabric_mouse_packet_step(void *state, double value);

void fmt_kib(char *buffer, size_t capacity, uint64_t kib) {
    fabric_fmt_kib(buffer, (double)capacity, (double)kib);
}

void fmt_size(char *buffer, size_t capacity, uint64_t bytes) {
    fabric_fmt_size(buffer, (double)capacity, (double)bytes);
}

void fos_wm_drag(Window *window, int mouse_x, int mouse_y, int drag_x, int drag_y, int work_y, int work_height) {
    const int arguments[6] = { mouse_x, mouse_y, drag_x, drag_y, work_y, work_height };
    fabric_wm_drag(window, (void *)arguments);
}

void fos_wm_resize(Window *window, int origin_x, int origin_y, int origin_width, int origin_height, int delta_x, int delta_y, int zones, int minimum_width, int minimum_height) {
    const int arguments[9] = { origin_x, origin_y, origin_width, origin_height, delta_x, delta_y, zones, minimum_width, minimum_height };
    fabric_wm_resize(window, (void *)arguments);
}

int fos_scancode_to_key(uint8_t code, int shift, int caps_lock) {
    return (int)fabric_scancode_to_key((double)code, (double)shift, (double)caps_lock);
}

int fos_mouse_packet_step(int state[4], uint8_t value, int *dx, int *dy, int *buttons) {
    uint32_t packed = (uint32_t)fabric_mouse_packet_step(state, (double)value);
    if (!(packed & 0x80000000u)) return 0;
    *dx = (int8_t)(packed & 0xffu);
    *dy = (int8_t)((packed >> 8) & 0xffu);
    *buttons = (int)((packed >> 16) & 7u);
    return 1;
}

int fos_wm_find_app(Window *windows, int app) {
    return (int)fabric_wm_find_app(windows, (double)app);
}

int fos_wm_resize_zone(const Window *window, int x, int y) {
    return (int)fabric_wm_resize_zone((void *)window, (double)x, (double)y);
}

void fos_wm_z_remove(int *order, int *count, int index) {
    fabric_wm_z_remove(order, count, (double)index);
}

void fos_wm_raise(int *order, int *count, int *active, Window *windows, int index) {
    fabric_wm_raise(order, count, active, windows, (double)index);
}

int fos_wm_deactivate_top(int *order, int *count, int *active, Window *windows) {
    return (int)fabric_wm_deactivate_top(order, count, active, windows);
}

int fos_wm_focus_next(int *order, int *count, Window *windows) {
    return (int)fabric_wm_focus_next(order, count, windows);
}

void fos_ui_begin(void *widgets, int *count, int owner) {
    fabric_ui_begin(widgets, count, (double)owner);
}

int fos_ui_widget(void *widgets, int *count, int owner, int id, const Rect *rect, int hover_owner, int hover_id) {
    int32_t arguments[4] = {owner, id, hover_owner, hover_id};
    return (int)fabric_ui_widget(widgets, count, (void *)rect, arguments);
}

int fos_ui_hovered(int owner, int id, int hover_owner, int hover_id) {
    return (int)fabric_ui_hovered((double)owner, (double)id, (double)hover_owner, (double)hover_id);
}

int fos_ui_find_widget(void *widgets, int *count, int owner, int x, int y, void *output) {
    return (int)fabric_ui_find_widget(widgets, count, (double)owner, (double)x, (double)y, output);
}

void fos_wm_close(Window *window) {
    fabric_wm_close(window);
}

void fos_wm_minimize(Window *window) {
    fabric_wm_minimize(window);
}

void fos_wm_toggle_maximize(Window *window, const Rect *work_area) {
    fabric_wm_toggle_maximize(window, (void *)work_area);
}

int fos_wm_create_window(Window *windows, const Rect *work_area, int app, int width, int height, uint64_t opened) {
    return (int)fabric_wm_create_window(windows, (void *)work_area, (double)app, (double)width, (double)height, (double)opened);
}

int fos_wm_window_at(int *order, int *count, Window *windows, int x, int y) {
    return (int)fabric_wm_window_at(order, count, windows, (double)x, (double)y);
}
