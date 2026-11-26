pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// The current theme's colors, from ~/.config/obuntu/current/palette.json.
// theme-set rewrites that file and this picks the change up by itself, so
// the launcher and bar recolor live. Until the file exists, a dark default.
Singleton {
    id: theme

    readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")
    readonly property string palettePath: configHome + "/obuntu/current/palette.json"
    property var palette: ({})

    function color(key, fallback) {
        const v = palette[key];
        return (typeof v === "string" && /^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$/.test(v)) ? v : fallback;
    }
    function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a); }

    readonly property string name: palette.theme || ""
    readonly property bool light: palette.mode === "light"
    readonly property string font: (typeof palette.font === "string" && palette.font) || "JetBrainsMono Nerd Font"

    readonly property color background: color("background", "#1a1b26")
    readonly property color backgroundDark: color("backgroundDark", "#16161e")
    readonly property color backgroundLight: color("backgroundLight", "#24283b")
    readonly property color foreground: color("foreground", "#c0caf5")
    readonly property color foregroundDim: color("foregroundDim", "#a9b1d6")
    readonly property color foregroundBright: color("foregroundBright", "#ffffff")
    readonly property color accent: color("accent", "#7aa2f7")
    readonly property color selection: color("selection", "#33467c")
    readonly property color selectionText: color("selectionText", "#ffffff")
    readonly property color muted: color("muted", "#565f89")
    readonly property color border: color("border", accent)
    readonly property color inactiveBorder: color("inactiveBorder", "#414868")
    readonly property color barText: color("barText", foreground)
    readonly property color red: color("red", "#f7768e")
    readonly property color green: color("green", "#9ece6a")
    readonly property color yellow: color("yellow", "#e0af68")
    readonly property color blue: color("blue", "#7aa2f7")
    readonly property color error: color("error", red)

    FileView {
        path: theme.palettePath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const p = JSON.parse(text());
                if (p && typeof p === "object") theme.palette = p;
            } catch (e) {
                console.warn("Theme: " + theme.palettePath + " is not valid JSON; keeping the last colors");
            }
        }
    }
}
