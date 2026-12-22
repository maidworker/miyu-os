# Desktop visual system

FOS follows the KDE Plasma and Breeze interaction language and keeps its own name and application set.

## Rules

- **Type:** Noto Sans Regular and Bold for UI, Noto Sans Mono for the terminal. TrueType files are loaded at runtime and rasterized with antialiasing and a glyph cache.
- **Icons and cursor:** Breeze SVGs rasterized to PNG at 64 px by `tools/prepare_assets.py`. Symbolic `sym-*` icons are single-colour and tinted to the theme at draw time. The cursor is a 32x32 PNG with its hotspot at (4, 4).
- **Themes:** Breeze light and dark plus a Hyprland-inspired dark palette, and six accent colours. Select the palette in Settings; the `theme` and `accent` terminal commands still switch Breeze modes and accent colours.
- **Surfaces:** rounded windows with soft shadows, a floating panel at the bottom or top in three sizes, translucent launcher and popups. Settings can enable Liquid Glass-inspired translucent floating surfaces with a light-catching rim; the current renderer does not blur the backdrop.
- **Windows:** drag by the title bar, resize from any edge or corner, double-click the title to maximize, drag to a screen edge to snap left, right or maximized, Alt+Tab to switch, Alt+F4 to close.
- **Shell:** Super opens the launcher with search, Ctrl+Alt+T opens a terminal, right-click shows a context menu, desktop icons open apps.
- **Wallpapers:** three bundled 960x540 images, scaled to cover the screen.

## Rendering

Everything is drawn into a back buffer. Shapes use signed-distance fills for antialiased rounded corners and borders. A damage list limits each frame to the changed rectangles, and the cursor is composited on top at present time.

## References

- KDE Plasma Handbook: https://docs.kde.org/stable_kf6/en/plasma-desktop/plasma-desktop/plasma-desktop.html
- KDE Breeze: https://github.com/KDE/breeze
- KDE Breeze icons: https://github.com/KDE/breeze-icons
- KDE Human Interface Guidelines: https://develop.kde.org/hig/
