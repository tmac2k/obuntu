pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "Fuzzy.js" as Fuzzy

// Everything the launcher can find, in one list of plain objects:
//   app:<desktop id>   apps, from the .desktop files in the XDG data dirs
//   cmd:<id>           commands from ~/.config/obuntu/menu/commands/*.toml
//   theme:<name>       themes, from theme-list --swatches
//   sys:<id>           built-ins: lock, log out, reload the niri config
//   cat:<id>           categories, which open a sub-list
// and how often each was used (~/.local/state/obuntu/usage.json).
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
    property var problems: []
    property var usage: ({})
    // Bumped whenever any list above changes, so views re-rank.
    property int revision: 0

    readonly property var builtinCategories: [
        { key: "cat:apps", kind: "category", id: "apps", title: "Apps", glyph: "", parent: "", order: 1, subtitle: "Every installed app" },
        { key: "cat:themes", kind: "category", id: "themes", title: "Themes", glyph: "", parent: "", order: 2, subtitle: "Switch the whole desktop's colors" },
        { key: "cat:system", kind: "category", id: "system", title: "System", glyph: "", parent: "", order: 3, subtitle: "Lock, log out, niri" },
    ]
    readonly property var builtins: [
        { key: "sys:lock", kind: "builtin", title: "Lock Screen", glyph: "", category: "system", keywords: "lock swaylock screen", argv: ["swaylock", "-f"] },
        { key: "sys:logout", kind: "builtin", title: "Log Out", glyph: "", category: "system", keywords: "quit exit niri session sign out", argv: ["niri", "msg", "action", "quit", "--skip-confirmation"], confirm: true },
        { key: "sys:reload-niri", kind: "builtin", title: "Reload niri Config", glyph: "", category: "system", keywords: "niri config kdl refresh", argv: ["niri", "msg", "action", "load-config-file"] },
        { key: "sys:reload-shell", kind: "builtin", title: "Reload Launcher", subtitle: "Reread the QML and the command files", glyph: "", category: "system", keywords: "quickshell restart", internal: "reload" },
    ]

    readonly property var categories: builtinCategories.concat(userCategories)
    readonly property var all: categories.concat(builtins, apps, commands, themes)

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
    }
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
                    list.push({
                        key: "theme:" + f[0],
                        kind: "theme",
                        name: f[1],
                        title: "Theme: " + f[1],
                        subtitle: f[2] === "light" ? "Light" : "Dark",
                        keywords: "theme colors " + f[0] + " " + f[2],
                        category: "themes",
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

    // The items in one list: the root (path ""), or a category.
    function itemsIn(path) {
        if (path === "") return all;
        const out = [];
        for (const it of all) {
            if (it.kind === "category") {
                if (it.parent === path) out.push(it);
            } else if (it.category === path || (it.alsoIn && it.alsoIn.indexOf(path) >= 0)) {
                out.push(it);
            }
        }
        return out;
    }

    // Ranked results: by match tier, then by use, then by how close the
    // match is, then by title. With no query: what you use most, then the
    // categories, then everything else in order.
    function search(query, path, limit) {
        const items = itemsIn(path);
        const q = query.trim();
        const scored = [];
        for (const it of items) {
            if (it.kind === "action") continue;
            const s = q ? Fuzzy.itemScore(q, it) : 0;
            if (q && s <= 0) continue;
            scored.push({ it: it, s: s, tier: Math.floor(s / 100), u: uses(it.key) });
        }
        if (q) {
            scored.sort((a, b) => b.tier - a.tier || b.u - a.u || b.s - a.s || a.it.title.localeCompare(b.it.title));
        } else {
            const rank = it => it.kind === "category" ? 0 : 1;
            scored.sort((a, b) => b.u - a.u || rank(a.it) - rank(b.it) || (a.it.order || 0) - (b.it.order || 0)
                || a.it.title.localeCompare(b.it.title));
        }
        return scored.slice(0, limit || 60).map(x => x.it);
    }
}
