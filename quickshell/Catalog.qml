pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "Fuzzy.js" as Fuzzy

// Everything the launcher can find, in one list of plain objects:
//   app:<desktop id>   apps, from the .desktop files in the XDG data dirs
//   cmd:<id>           commands from ~/.config/obuntu/menu/commands/*.toml
//   theme:<name>       themes, from theme-list --swatches
//   bg:<file>          the current theme's wallpapers, from theme-bg-next --list
//   sys:<id> set:<id> look:<id> about:<id>
//                      built-ins: System, its Settings panels, Appearance, About
//   key:<id> kb:<id>   Keybinds rows (read only): the launcher's, and the
//                      command files' [[keybind]] tables
//   cat:<id>           categories, which open a sub-list
// and how often each was used (~/.local/state/obuntu/usage.json).
//
// The home menu, like the launcher this one is modelled on:
//   Apps · Appearance (Obuntu Themes, Omarchy Themes, …) · Keybinds ·
//   Services · About · System (… Settings)
// then the command files' own categories.
Singleton {
    id: catalog

    readonly property string home: Quickshell.env("HOME")
    readonly property string bin: home + "/.local/bin"
    readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || (home + "/.local/state")
    readonly property string usagePath: stateHome + "/obuntu/usage.json"
    readonly property string helper: Quickshell.shellDir + "/helper"

    property var apps: []
    property var commands: []
    property var userCategories: []
    property var themes: []
    property var backgrounds: []
    property var problems: []
    property var usage: ({})
    // Bumped whenever any list above changes, so views re-rank.
    property int revision: 0

    readonly property string dataDir: (Quickshell.env("XDG_DATA_HOME") || (home + "/.local/share")) + "/obuntu"
    readonly property string configDir: (Quickshell.env("XDG_CONFIG_HOME") || (home + "/.config")) + "/obuntu"
    property string version: ""
    property var keybinds: []

    // The home menu and its fixed sub-lists. Command files add to any of
    // them by id ("services", "system", ...) and add categories of their
    // own, which sort after these (order 100). A category with nothing in
    // it is hidden.
    function cat(id, title, subtitle, glyph, parent, order, keywords) {
        return { key: "cat:" + id, kind: "category", id: id, title: title, subtitle: subtitle,
                 glyph: glyph, parent: parent, order: order, keywords: keywords || "" };
    }
    readonly property var builtinCategories: [
        cat("apps", "Apps", "Launch and manage applications", "", "", 0, "apps programs"),
        cat("appearance", "Appearance", "Themes and dark mode", "", "", 1, "theme look"),
        cat("themes", "Obuntu Themes", "Obuntu's own themes, and yours", "", "appearance", 0, "theme"),
        cat("appearance/omarchy", "Omarchy Themes", "Themes from the Omarchy community", "", "appearance", 0, "omarchy theme community"),
        cat("appearance/background", "Background", "Cycle or pick the current theme's wallpapers", "", "appearance", 2, "background wallpaper"),
        cat("keybinds", "Keybinds", "Keyboard reference", "", "", 2, "shortcuts keys help"),
        cat("services", "Services", "Background services and daemons", "", "", 3, "daemons background"),
        cat("about", "About", "Obuntu Menu settings and info", "", "", 5, "obuntu launcher preferences reload quit"),
        cat("system", "System", "Lock, sleep, sound, power, settings", "", "", 6, "power shutdown sound"),
        cat("system/settings", "Settings", "GNOME Settings panels", "", "system", 100, "preferences system settings control center"),
    ]

    function sys(id, title, subtitle, glyph, order, keywords, argv, extra) {
        return Object.assign({ key: "sys:" + id, kind: "builtin", title: title, subtitle: subtitle, glyph: glyph,
                               category: "system", order: order, keywords: keywords, argv: argv }, extra || {});
    }
    function sh(script) { return ["/bin/bash", "-c", script]; }
    readonly property string sink: "@DEFAULT_AUDIO_SINK@"

    readonly property var systemItems: [
        sys("lock", "Lock Screen", "Lock now with swaylock", "", 0, "lock away swaylock", ["swaylock", "-f"]),
        sys("sleep", "Sleep", "Suspend this computer", "", 1, "suspend", ["systemctl", "suspend"]),
        sys("display-off", "Turn Off Display", "Any key or the mouse wakes it", "", 2, "screen off monitor",
            ["niri", "msg", "action", "power-off-monitors"]),
        sys("mute", "Mute / Unmute", "Toggle the output volume", "", 10, "sound audio silence volume",
            ["wpctl", "set-mute", sink, "toggle"], { keepOpen: true }),
        sys("volume-up", "Volume Up", "", "", 11, "sound louder audio",
            ["wpctl", "set-volume", "-l", "1.0", sink, "10%+"], { keepOpen: true }),
        sys("volume-down", "Volume Down", "", "", 12, "sound quieter audio",
            ["wpctl", "set-volume", sink, "10%-"], { keepOpen: true }),
        sys("restart", "Restart…", "Asks first: press Enter again", "", 20, "reboot power",
            ["systemctl", "reboot"], { confirm: true }),
        sys("shutdown", "Shut Down…", "Asks first: press Enter again", "", 21, "power off turn off halt",
            ["systemctl", "poweroff"], { confirm: true }),
        sys("logout", "Log Out…", "Asks first: press Enter again", "", 22, "sign out logoff quit exit niri session",
            ["niri", "msg", "action", "quit", "--skip-confirmation"], { confirm: true }),
        sys("reload-niri", "Reload niri Config", "Reread ~/.config/niri/config.kdl", "", 30, "niri config kdl refresh",
            ["niri", "msg", "action", "load-config-file"]),
    ]

    // GNOME Settings panels that work outside GNOME Shell. Their changes are
    // GNOME's own settings, shared with the GNOME session. The ones that only
    // set up GNOME Shell (displays, background, dock, multitasking) are left
    // out: niri has its own.
    readonly property var panes: [
        ["Wi-Fi", "wifi", "", "wifi wireless network internet"],
        ["Bluetooth", "bluetooth", "", "wireless headphones"],
        ["Network", "network", "", "ethernet vpn proxy internet"],
        ["Sound", "sound", "", "audio volume output input microphone"],
        ["Power", "power", "", "battery energy charging"],
        ["Keyboard", "keyboard", "", "input sources layout"],
        ["Mouse & Touchpad", "mouse", "", "trackpad touchpad gestures scroll"],
        ["Notifications", "notifications", "", "alerts"],
        ["Apps", "applications", "", "default apps permissions"],
        ["Privacy & Security", "privacy", "", "permissions location camera"],
        ["Online Accounts", "online-accounts", "", "google nextcloud accounts"],
        ["Sharing", "sharing", "", "remote desktop file sharing"],
        ["Accessibility", "universal-access", "", "zoom contrast reduce motion"],
        ["Printers", "printers", "", "printer scanner"],
        ["Color", "color", "", "color profile calibration"],
        ["System", "system", "", "about users date time region language updates"],
    ]
    readonly property var settingsItems: panes.map((p, n) => ({
        key: "set:" + p[1], kind: "builtin", title: p[0], subtitle: "GNOME Settings", glyph: p[2],
        category: "system/settings", order: n, keywords: p[3] + " settings preferences",
        argv: ["env", "XDG_CURRENT_DESKTOP=GNOME", "gnome-control-center", p[1]],
    }))

    readonly property var appearanceItems: [
        { key: "look:dark-mode", kind: "builtin", title: "Toggle Dark Mode", glyph: "", category: "appearance", order: 1,
          subtitle: "GNOME's color scheme; only with OBUNTU_GNOME_SYNC=1", keywords: "dark light night theme", keepOpen: true,
          argv: [dataDir + "/theme-manager/bin/theme-dark-mode"] },
        { key: "look:customize-theme", kind: "builtin", title: "Customize Current Theme…", glyph: "", category: "appearance", order: 3,
          subtitle: "Make an editable copy in ~/.config/obuntu/themes", keywords: "edit theme colors fonts",
          argv: [helper + "/menu-theme-copy"] },
        { key: "look:themes-folder", kind: "builtin", title: "Open Themes Folder", glyph: "", category: "appearance", order: 4,
          subtitle: "~/.config/obuntu/themes", keywords: "theme folder",
          argv: sh('mkdir -p "' + configDir + '/themes" && exec xdg-open "' + configDir + '/themes"') },
        { key: "look:default-theme", kind: "builtin", title: "Back to the Default Theme", glyph: "", category: "themes", order: -1,
          subtitle: "tmac2k", keywords: "theme reset default", keepOpen: true, argv: [bin + "/theme-set", "tmac2k"] },
    ]

    readonly property var aboutItems: [
        { key: "about:reload", kind: "builtin", title: "Reload Configuration", glyph: "", category: "about", order: 1,
          subtitle: "Reread the QML, command files, themes and apps", keywords: "refresh rescan quickshell restart", internal: "reload" },
        { key: "about:edit-commands", kind: "builtin", title: "Edit Command Files", glyph: "", category: "about", order: 2,
          subtitle: "~/.config/obuntu/menu/commands", keywords: "settings preferences configure toml",
          argv: ["xdg-open", configDir + "/menu/commands"] },
        { key: "about:config-folder", kind: "builtin", title: "Open Config Folder", glyph: "", category: "about", order: 3,
          subtitle: "~/.config/obuntu", keywords: "settings folder", argv: ["xdg-open", configDir] },
        { key: "about:diagnostics", kind: "builtin", title: "Copy Diagnostics", glyph: "", category: "about", order: 5,
          subtitle: "Versions, command-file problems and obuntu doctor, to the clipboard", keywords: "debug status doctor",
          keepOpen: true,
          argv: sh('{ "' + bin + '/obuntu" version; echo; "' + helper + '/menu-commands" --check; echo; "' + bin + '/obuntu" doctor; } 2>&1 | wl-copy') },
        { key: "about:quit", kind: "builtin", title: "Quit Obuntu Menu", glyph: "", category: "about", order: 10,
          subtitle: "Also closes the bar until you log in again (or run obuntu shell)", keywords: "exit stop", confirm: true, internal: "quit" },
    ]

    // The launcher's own keys, under a heading after the keybinds from the
    // command files (niri's, orders below 998).
    function key(id, title, k, order) {
        return { key: "key:" + id, kind: "info", title: title, hint: k, glyph: "", category: "keybinds",
                 order: order, keywords: k };
    }
    readonly property var launcherKeys: [
        { key: "key:heading-obuntu-menu", kind: "heading", title: "Obuntu Menu", category: "keybinds", order: 998 },
        key("hotkey", "Open Obuntu Menu", "Super+Space", 999),
        key("move", "Move", "↑ ↓  Ctrl+J/K  Ctrl+N/P", 1000),
        key("page", "Page up / down", "PgUp  PgDn", 1001),
        key("run", "Run, or open the category", "Enter", 1002),
        key("more", "More actions, or open the category", "Tab  →", 1003),
        key("back", "Back (with empty search)", "Backspace  ←  Shift+Tab", 1004),
        key("close", "Close", "Esc", 1005),
        key("prefix-apps", "Search Apps only", "@", 1010),
        key("prefix-system", "Search System only", "!", 1011),
    ]
    readonly property var prefixes: ({ "@": "apps", "!": "system" })

    readonly property var builtins: systemItems.concat(settingsItems, appearanceItems, aboutItems, launcherKeys)

    // About's first row, with live counts.
    readonly property var versionItem: ({
        key: "about:version", kind: "info", title: "Obuntu Menu" + (version ? " " + version : ""), glyph: "",
        category: "about", order: 0, keywords: "version",
        subtitle: (apps.length + commands.length + themes.length + builtins.length + keybinds.length) + " items · theme "
            + (Theme.name || "none"),
    })

    // "1-synth-scape.jpg" → "Synth scape"
    function backgroundTitle(file) {
        const t = file.replace(/^.*\//, "").replace(/\.[^.]*$/, "").replace(/^\d+-/, "").replace(/[-_]+/g, " ").trim();
        return t ? t.charAt(0).toUpperCase() + t.slice(1) : file;
    }

    readonly property var categories: builtinCategories.concat(userCategories)
    readonly property var all: categories.concat(builtins, [versionItem], keybinds, apps, commands, themes, backgrounds)

    function find(key) {
        for (const it of all) if (it.key === key) return it;
        return null;
    }
    function categoryTitle(id) {
        for (const c of categories) if (c.id === id) return c.title;
        return id;
    }
    function uses(key) {
        const u = usage[key];
        return u ? u.count : 0;
    }

    // ---- Refreshing ----
    // Apps follow DesktopEntries, which watches the XDG data dirs itself.
    // Command files and themes are read by helper processes, so nothing here
    // blocks the launcher; they're reread when the launcher opens, at most
    // every 20 seconds, and at once after theme-set or theme-update (the
    // palette file changes).

    property double lastRefresh: 0
    function refresh(force) {
        const now = Date.now();
        if (!force && now - lastRefresh < 20000) return;
        lastRefresh = now;
        if (!commandsProc.running) commandsProc.running = true;
        if (!themesProc.running) themesProc.running = true;
        refreshBackgrounds();
    }
    // Also after a wallpaper change: theme-bg-next runs detached, so this
    // looks again once it has had time to move the link.
    function refreshBackgrounds() {
        if (backgroundsProc.running) backgroundsAgain.restart();
        else backgroundsProc.running = true;
    }
    Timer { id: backgroundsAgain; interval: 400; onTriggered: catalog.refreshBackgrounds() }
    Component.onCompleted: { rebuildApps(); refresh(true); }
    Connections {
        target: Theme
        function onNameChanged() { catalog.refresh(true); }
    }

    function rebuildApps() {
        const list = [];
        const seen = {};
        for (const e of DesktopEntries.applications.values) {
            if (!e || e.noDisplay || !e.name || seen[e.id]) continue;
            seen[e.id] = true;
            const icon = e.icon ? Quickshell.iconPath(e.icon, true) : "";
            let argv = e.command.slice();
            if (e.runInTerminal) argv = ["ghostty", "-e"].concat(argv);
            list.push({
                key: "app:" + e.id,
                kind: "app",
                title: e.name,
                subtitle: e.genericName || e.comment || "",
                keywords: (e.keywords || []).join(" ") + " " + e.id.replace(/\.desktop$/, "").split(".").pop(),
                icon: icon,
                glyph: "",
                category: "apps",
                argv: argv,
            });
        }
        list.sort((a, b) => a.title.localeCompare(b.title));
        apps = list;
        revision++;
    }

    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() { catalog.rebuildApps(); }
    }

    Process {
        id: commandsProc
        command: ["python3", "-I", catalog.helper + "/menu-commands"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const out = JSON.parse(text);
                    catalog.userCategories = out.categories.map(c => ({
                        key: "cat:" + c.id, kind: "category", id: c.id, title: c.title,
                        subtitle: c.subtitle, parent: c.parent, glyph: c.glyph || "",
                        keywords: c.keywords, order: c.order,
                    }));
                    catalog.commands = out.commands.map(c => ({
                        key: "cmd:" + c.id, kind: "command", title: c.title, subtitle: c.subtitle,
                        keywords: c.keywords, glyph: c.glyph || "", hint: c.hint,
                        category: c.category, alsoIn: c.also_in, argv: c.argv,
                        confirm: c.confirm, keepOpen: c.keep_open, order: c.order,
                        actions: c.actions.map((a, i) => ({
                            key: "cmd:" + c.id + "#" + i, kind: "action", title: a.title,
                            subtitle: c.title, glyph: a.glyph || "", argv: a.argv, confirm: a.confirm,
                        })),
                    }));
                    catalog.keybinds = out.keybinds.map(k => k.heading
                        ? { key: "kb:" + k.id, kind: "heading", title: k.title, category: "keybinds", order: k.order }
                        : { key: "kb:" + k.id, kind: "info", title: k.title, subtitle: k.subtitle, hint: k.key,
                            glyph: "", category: "keybinds", order: k.order, keywords: k.keywords });
                    catalog.version = out.version || "";
                    catalog.problems = out.errors;
                    for (const e of out.errors) console.warn("menu commands: " + e);
                    catalog.revision++;
                } catch (e) {
                    console.warn("menu commands: could not read the helper's output: " + e);
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: if (text.length) console.warn("menu commands: " + text.trim())
        }
    }

    Process {
        id: themesProc
        command: [catalog.bin + "/theme-list", "--swatches"]
        stdout: StdioCollector {
            onStreamFinished: {
                const list = [];
                for (const line of text.split("\n")) {
                    const f = line.split("\t");
                    if (f.length < 11 || !f[0]) continue;
                    // Field 12: obuntu, omarchy or yours (older theme-lists: none).
                    const omarchy = f[11] === "omarchy";
                    list.push({
                        key: "theme:" + f[0],
                        kind: "theme",
                        name: f[1],
                        title: "Theme: " + f[1],
                        subtitle: (f[2] === "light" ? "Light" : "Dark") + (f[11] === "yours" ? " · yours" : ""),
                        keywords: "theme colors " + f[0] + " " + f[2] + (omarchy ? " omarchy" : ""),
                        category: omarchy ? "appearance/omarchy" : "themes",
                        theme: f[0],
                        swatch: [f[3], f[5], f[6], f[7], f[8], f[9]].filter(c => c),
                        swatchFg: f[4],
                        argv: [catalog.bin + "/theme-set", f[0]],
                        keepOpen: true,
                    });
                }
                catalog.themes = list;
                catalog.revision++;
            }
        }
    }

    Process {
        id: backgroundsProc
        command: [catalog.bin + "/theme-bg-next", "--list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const files = [];
                for (const line of text.split("\n")) {
                    const tab = line.indexOf("\t");
                    if (tab < 0 || !line.slice(tab + 1)) continue;
                    files.push({ file: line.slice(tab + 1), shown: line.slice(0, tab) === "*" });
                }
                const list = [];
                if (files.length) {
                    const n = files.findIndex(f => f.shown);
                    const where = (n >= 0 ? (n + 1) + " of " : "") + files.length;
                    list.push({ key: "bg:next", kind: "builtin", title: "Next Background", glyph: "",
                                subtitle: where, category: "appearance/background", order: 0,
                                keywords: "next background wallpaper cycle", keepOpen: true, backgrounds: true,
                                argv: [catalog.bin + "/theme-bg-next"] });
                    list.push({ key: "bg:previous", kind: "builtin", title: "Previous Background", glyph: "",
                                subtitle: where, category: "appearance/background", order: 1,
                                keywords: "previous back background wallpaper cycle", keepOpen: true, backgrounds: true,
                                argv: [catalog.bin + "/theme-bg-next", "--previous"] });
                }
                files.forEach((f, i) => list.push({
                    key: "bg:" + f.file, kind: "background", title: catalog.backgroundTitle(f.file),
                    subtitle: f.file.replace(/^.*\//, ""), glyph: "", icon: "file://" + f.file,
                    category: "appearance/background", order: 10 + i, shown: f.shown,
                    keywords: "background wallpaper", keepOpen: true, backgrounds: true,
                    argv: [catalog.bin + "/theme-bg-set", f.file],
                }));
                catalog.backgrounds = list;
                catalog.revision++;
            }
        }
    }

    // ---- Usage counts ----

    FileView {
        id: usageFile
        path: catalog.usagePath
        printErrors: false
        atomicWrites: true
        onLoaded: {
            try {
                const u = JSON.parse(text());
                if (u && typeof u === "object" && !Array.isArray(u)) catalog.usage = u;
            } catch (e) {
                console.warn("usage.json is damaged; starting the counts again");
            }
        }
    }

    function bump(key) {
        const u = Object.assign({}, usage);
        const old = u[key] || { count: 0 };
        u[key] = { count: old.count + 1, last: Math.floor(Date.now() / 1000) };
        usage = u;
        usageFile.setText(JSON.stringify(u, null, 1) + "\n");
    }

    // ---- Search ----

    function inList(it, path) {
        if (it.kind === "category") return it.parent === path;
        if (it.kind === "action") return false;
        return (it.category || "") === path || (it.alsoIn && it.alsoIn.indexOf(path) >= 0);
    }

    // Categories with something in them, at any depth (empty ones are hidden).
    readonly property var liveCategories: {
        const live = {};
        for (const it of all) {
            if (it.kind === "category" || it.kind === "action" || it.kind === "heading") continue;
            for (const c of [it.category || ""].concat(it.alsoIn || [])) {
                // Mark the category and every parent above it.
                let id = c, guard = 0;
                while (id && !live[id] && guard++ < 16) {
                    live[id] = true;
                    const cat = categories.find(x => x.id === id);
                    id = cat ? cat.parent : "";
                }
            }
        }
        return live;
    }
    function shown(it) { return it.kind !== "category" || liveCategories[it.id] === true; }

    // The rows of one list, unsearched: the home menu (path ""), or a
    // category. In order, then by title; on the home menu, the categories
    // come first and commands without a category after them.
    function itemsIn(path) {
        const out = all.filter(it => inList(it, path) && shown(it));
        const group = it => path === "" && it.kind !== "category" ? 1 : 0;
        out.sort((a, b) => group(a) - group(b) || (a.order || 0) - (b.order || 0) || a.title.localeCompare(b.title));
        return out;
    }

    // The category a list at `path` is in, and the path down to it.
    function trail(id) {
        const out = [];
        let guard = 0;
        while (id && guard++ < 16) {
            const c = categories.find(x => x.id === id);
            if (!c) break;
            out.unshift({ id: c.id, title: c.title });
            id = c.parent;
        }
        return out;
    }

    // With no query: the list, in order. With a query: everything under the
    // list (everything at all from the home menu), ranked by match tier, then
    // by use, then by how close the match is, then by title. A query that
    // finds nothing inside a category searches everything instead. A query
    // starting with a prefix (@ apps, ! system) searches that category only.
    // Returns { items, scope }: scope says what was searched, for the view.
    function search(query, path, limit) {
        let q = query.trim();
        let scope = path;
        if (q && prefixes[q[0]] !== undefined) {
            scope = prefixes[q[0]];
            q = q.slice(1).trim();
            if (!q) return { items: itemsIn(scope).slice(0, limit || 60), scope: scope };
        }
        if (!q) return { items: itemsIn(path).slice(0, limit || 200), scope: path };
        let hits = rank(q, scope);
        let searched = scope;
        if (!hits.length && scope !== "" && scope === path) {
            hits = rank(q, "");
            searched = "";
        }
        return { items: hits.slice(0, limit || 60), scope: searched };
    }

    function under(it, scope) {
        if (scope === "") return true;
        const ids = [it.kind === "category" ? it.parent : (it.category || "")].concat(it.alsoIn || []);
        for (let id of ids) {
            let guard = 0;
            while (id && guard++ < 16) {
                if (id === scope) return true;
                const c = categories.find(x => x.id === id);
                id = c ? c.parent : "";
            }
        }
        return false;
    }

    function rank(q, scope) {
        const scored = [];
        for (const it of all) {
            if (it.kind === "action" || it.kind === "heading" || !shown(it) || !under(it, scope)) continue;
            const s = Fuzzy.itemScore(q, it);
            if (s <= 0) continue;
            scored.push({ it: it, s: s, tier: Math.floor(s / 100), u: uses(it.key) });
        }
        scored.sort((a, b) => b.tier - a.tier || b.u - a.u || b.s - a.s || a.it.title.localeCompare(b.it.title));
        return scored.map(x => x.it);
    }
}
