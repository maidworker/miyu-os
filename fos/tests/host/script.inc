#define SUPER {"ext", 0x5b, 0, 0}
static Step script[] = {
    {"wait", 3000, 0, 0},
    {"type", 0, 0, "help\n"}, {"type", 0, 0, "cpu\n"}, {"type", 0, 0, "mem\n"}, {"type", 0, 0, "ls\n"},
    {"wait", 0, 0, 0}, {"shot", 0, 0, "10_term"},
    {"type", 0, 0, "theme dark\n"}, {"wait", 0, 0, 0}, {"shot", 0, 0, "11_dark"},
    SUPER, {"type", 0, 0, "monitor"}, {"key", 0x1c, 0, 0}, {"wait", 0, 0, 0}, {"wait", 0, 0, 0},
    {"shot", 0, 0, "12_monitor"},
    SUPER, {"type", 0, 0, "settings"}, {"key", 0x1c, 0, 0}, {"wait", 0, 0, 0}, {"wait", 0, 0, 0},
    {"shot", 0, 0, "13_settings"},
    SUPER, {"type", 0, 0, "about"}, {"key", 0x1c, 0, 0}, {"wait", 0, 0, 0}, {"wait", 0, 0, 0},
    {"shot", 0, 0, "14_about"},
    SUPER, {"type", 0, 0, "task"}, {"key", 0x1c, 0, 0}, {"wait", 0, 0, 0}, {"wait", 0, 0, 0},
    {"shot", 0, 0, "15_tasks"},
    {"move", 1000, 400, 0}, {"click", 2, 0, 0}, {"wait", 0, 0, 0}, {"wait", 0, 0, 0},
    {"shot", 0, 0, "16_context"},
};
