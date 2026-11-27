import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// The launcher: a centered overlay that takes the keyboard. Quickshell keeps
// it loaded, so opening it only maps the window (obuntu-menu toggle).
//
//   type       fuzzy search          Enter       run it, or open the category
//   ↑ ↓, Ctrl+K/J, Ctrl+P/N          Tab, →      open its sub-list (a category,
//   PgUp PgDn  move the selection                its list, a command's actions)
//   Esc        close                 Backspace,  with nothing typed: back up
//   @ ! first  search Apps / System  ←, Shift+Tab
Scope {
    id: launcher

    property bool shown: false
    property string query: ""
    // The sub-list stack: [{ id, title, items? }]. items is set for a
    // command's actions, which aren't a category.
    property var stack: []
    property var results: []
    property string scope: ""     // what the results come from: the list, or "" for everything
    property int selected: 0
    property var armed: null      // an item with confirm = true, waiting for a second Enter
    property string message: ""

    // For obuntu-menu bench: milliseconds from the IPC call arriving to the
    // first frame drawn after it, on a monotonic clock (the wall clock can
    // jump). -1 until that frame is drawn.
    property bool benchArmed: false
    property int benchFrameMs: -1
    ElapsedTimer { id: benchClock }

    // Warm-up: the very first map of a window costs ~250 ms (surfaces, the
    // scene graph, glyph caches, icons). So shortly after Quickshell starts,
    // the launcher is mapped once, invisible and without the keyboard, for a
    // single frame. Every real open after that is a warm one.
    property bool warming: false
    Timer {
        interval: 400
        running: true
        onTriggered: if (!launcher.shown) { launcher.warming = true; launcher.rerank(); launcher.shown = true; }
    }

    readonly property var level: stack.length ? stack[stack.length - 1] : null
    readonly property string path: level && !level.items ? level.id : ""

    function show(category) {
        warming = false;
        stack = [];
        if (category) stack = Catalog.trail(category);
        query = "";
        armed = null;
        message = "";
        selected = 0;
        rerank();
        shown = true;
        // Fresh apps, commands and themes, after the window is up.
        Qt.callLater(Catalog.refresh);
    }
    function hide() {
        shown = false;
        armed = null;
    }
    function toggle() { if (shown) hide(); else show(""); }

    function rerank() {
        if (level && level.items) {
            const q = query.trim();
            results = level.items.filter(it => !q || it.title.toLowerCase().indexOf(q.toLowerCase()) >= 0);
            scope = path;
        } else {
            const r = Catalog.search(query, path, 0);
            results = r.items;
            scope = r.scope;
        }
        if (selected >= results.length) selected = Math.max(0, results.length - 1);
        selected = selectable(selected, 1);
    }

    // The nearest row from `at` in direction `step` that can be selected
    // (headings can't), or `at` itself if there's none.
    function selectable(at, step) {
        for (let i = at; i >= 0 && i < results.length; i += step)
            if (results[i].kind !== "heading") return i;
        for (let i = at; i >= 0 && i < results.length; i -= step)
            if (results[i].kind !== "heading") return i;
        return at;
    }

    function move(delta) {
        if (!results.length) return;
        const to = Math.max(0, Math.min(results.length - 1, selected + delta));
        selected = selectable(to, delta > 0 ? 1 : -1);
        armed = null;
    }

    function enter(item) {
        if (item.kind === "category") {
            stack = stack.concat([{ id: item.id, title: item.title }]);
        } else if (item.actions && item.actions.length) {
            stack = stack.concat([{ id: item.key, title: item.title, items: [item].concat(item.actions) }]);
        } else if (item.category && item.category !== path) {
            // A search result from elsewhere: go to the list it is in.
            stack = Catalog.trail(item.category);
        } else {
            return;
        }
        query = "";
        selected = 0;
        armed = null;
        rerank();
        // Land on the item Tab was pressed on, if it's in the new list.
        const at = results.findIndex(r => r.key === item.key);
        if (at > 0) selected = at;
    }

    function back() {
        if (!stack.length) return false;
        stack = stack.slice(0, -1);
        selected = 0;
        armed = null;
        rerank();
        return true;
    }

    function activate(item) {
        if (!item) return;
        if (item.kind === "category") { enter(item); return; }
        if (item.kind === "info" || item.kind === "heading") return;
        if (item.confirm && armed !== item) {
            armed = item;
            return;
        }
        armed = null;
        Catalog.bump(item.key);
        if (item.internal === "reload") {
            hide();
            Quickshell.reload(true);
            return;
        }
        if (item.internal === "quit") {
            hide();
            Qt.quit();
            return;
        }
        Quickshell.execDetached([Catalog.helper + "/menu-run", item.title].concat(item.argv));
        if (item.backgrounds) Catalog.refreshBackgrounds();
        if (item.keepOpen) {
            message = item.kind === "theme" ? "Applying " + item.name + "…" : "Ran " + item.title;
            messageTimer.restart();
        } else {
            hide();
        }
    }

    Connections {
        target: Catalog
        function onRevisionChanged() { if (launcher.shown) launcher.rerank(); }
        function onUsageChanged() { if (launcher.shown && !launcher.query) launcher.rerank(); }
    }
    Timer { id: messageTimer; interval: 2500; onTriggered: launcher.message = "" }

    IpcHandler {
        target: "launcher"
        function toggle(): void { launcher.toggle(); }
        function hide(): void { launcher.hide(); }
        // A category id: "apps", "appearance", "themes" (Obuntu Themes),
        // "appearance/omarchy", "keybinds", "services", "about", "system",
        // "system/settings", or one from a command file.
        function open(category: string): void { launcher.show(category); }
        function isOpen(): bool { return launcher.shown; }
        // Run one item by its key, as if picked: "theme:rose-pine", "sys:lock",
        // "set:wifi", "look:dark-mode", "about:reload", "cmd:<id>",
        // "app:<desktop id>". Returns false if there's no such item.
        function run(key: string): bool {
            const item = Catalog.find(key);
            if (!item) return false;
            launcher.activate(item);
            return true;
        }
        function benchShow(): void {
            benchClock.restart();
            launcher.hide();
            launcher.benchFrameMs = -1;
            launcher.benchArmed = true;
            launcher.show("");
        }
        function benchFrameMs(): int { return launcher.benchFrameMs; }
        // For checking the look without a screenshot tool: saves the box as a PNG.
        function grab(path: string): void { box.grabToImage(r => r.saveToFile(path)); }
    }

    PanelWindow {
        id: window
        visible: launcher.shown
        color: "transparent"
        // The whole output, so a click outside the box closes it.
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: launcher.warming ? WlrKeyboardFocus.None : WlrKeyboardFocus.Exclusive
        WlrLayershell.namespace: "obuntu-launcher"

        // The warm-up's frame is drawn: unmap again.
        FrameAnimation {
            running: launcher.warming && launcher.shown
            onTriggered: { launcher.shown = false; launcher.warming = false; }
        }

        // The first frame after an open, for obuntu-menu bench.
        FrameAnimation {
            running: launcher.shown && launcher.benchArmed
            onTriggered: {
                launcher.benchFrameMs = benchClock.elapsedMs();
                launcher.benchArmed = false;
            }
        }

        MouseArea {
            anchors.fill: parent
            enabled: !launcher.warming
            onClicked: launcher.hide()
        }

        Rectangle {
            id: box
            opacity: launcher.warming ? 0 : 1
            width: Math.min(680, parent.width - 48)
            height: column.implicitHeight + 24
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.round(parent.height * 0.18)
            radius: 12
            color: Theme.background
            border.width: 2
            border.color: Theme.border

            // Clicks inside the box don't close it.
            MouseArea { anchors.fill: parent }

            Column {
                id: column
                x: 12
                y: 12
                width: parent.width - 24
                spacing: 8

                // ---- The query line ----
                Rectangle {
                    width: parent.width
                    height: 48
                    radius: 8
                    color: Theme.backgroundLight

                    Row {
                        id: crumbs
                        anchors.left: parent.left
                        anchors.leftMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        Text {
                            textFormat: Text.PlainText
                            text: ""
                            color: Theme.accent
                            font.family: Theme.font
                            font.pixelSize: 18
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Repeater {
                            model: launcher.stack
                            Rectangle {
                                required property var modelData
                                anchors.verticalCenter: parent.verticalCenter
                                height: 26
                                width: crumb.implicitWidth + 16
                                radius: 6
                                color: Theme.accent
                                Text {
                                    textFormat: Text.PlainText
                                    id: crumb
                                    anchors.centerIn: parent
                                    text: modelData.title
                                    color: Theme.background
                                    font.family: Theme.font
                                    font.pixelSize: 13
                                    font.bold: true
                                }
                            }
                        }
                    }

                    TextInput {
                        id: input
                        anchors.left: crumbs.right
                        anchors.leftMargin: 10
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        focus: true
                        text: launcher.query
                        color: Theme.foreground
                        selectionColor: Theme.selection
                        selectedTextColor: Theme.selectionText
                        font.family: Theme.font
                        font.pixelSize: 18
                        clip: true
                        onTextChanged: {
                            if (text !== launcher.query) {
                                launcher.query = text;
                                launcher.selected = 0;
                                launcher.armed = null;
                                launcher.rerank();
                            }
                        }

                        Text {
                            textFormat: Text.PlainText
                            visible: !input.text
                            text: launcher.level ? "Search " + launcher.level.title : "Go…"
                            color: Theme.muted
                            font: input.font
                        }

                        Keys.onPressed: event => {
                            const ctrl = event.modifiers & Qt.ControlModifier;
                            const item = launcher.results[launcher.selected];
                            if (event.key === Qt.Key_Escape) {
                                if (launcher.armed) launcher.armed = null; else launcher.hide();
                            } else if (event.key === Qt.Key_Down || (ctrl && (event.key === Qt.Key_J || event.key === Qt.Key_N))) {
                                launcher.move(1);
                            } else if (event.key === Qt.Key_Up || (ctrl && (event.key === Qt.Key_K || event.key === Qt.Key_P))) {
                                launcher.move(-1);
                            } else if (event.key === Qt.Key_PageDown) {
                                launcher.move(8);
                            } else if (event.key === Qt.Key_PageUp) {
                                launcher.move(-8);
                            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                launcher.activate(item);
                            } else if (event.key === Qt.Key_Tab) {
                                if (item) launcher.enter(item);
                            } else if (event.key === Qt.Key_Right && input.cursorPosition === input.text.length
                                       && item && (item.kind === "category" || (item.actions && item.actions.length))) {
                                launcher.enter(item);
                            } else if (event.key === Qt.Key_Left && !input.text && launcher.stack.length) {
                                launcher.back();
                            } else if (event.key === Qt.Key_Backtab) {
                                launcher.back();
                            } else if (event.key === Qt.Key_Backspace && !input.text) {
                                launcher.back();
                            } else {
                                return;
                            }
                            event.accepted = true;
                        }
                    }
                }

                // ---- Results ----
                ListView {
                    id: list
                    width: parent.width
                    height: Math.min(contentHeight, 9 * 44)
                    clip: true
                    model: launcher.results
                    currentIndex: launcher.selected
                    highlightMoveDuration: 0
                    boundsBehavior: Flickable.StopAtBounds
                    visible: count > 0

                    delegate: Item {
                        id: row
                        required property var modelData
                        required property int index
                        readonly property bool current: index === launcher.selected
                        readonly property bool heading: modelData.kind === "heading"
                        width: list.width
                        height: heading ? 30 : 44

                        // A section label in Keybinds: never selected.
                        Text {
                            textFormat: Text.PlainText
                            visible: row.heading
                            x: 12
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 4
                            text: row.modelData.title.toUpperCase()
                            color: Theme.accent
                            font.family: Theme.font
                            font.pixelSize: 11
                            font.bold: true
                            font.letterSpacing: 1
                        }

                        Rectangle {
                            anchors.fill: parent
                            visible: !row.heading
                            radius: 8
                            color: row.current ? Theme.selection : "transparent"
                            Rectangle {
                                visible: row.current
                                width: 3
                                radius: 2
                                height: parent.height - 16
                                anchors.verticalCenter: parent.verticalCenter
                                color: Theme.accent
                            }
                        }

                        // Icon: an app's own, a theme's colors, or a glyph.
                        Item {
                            id: iconBox
                            visible: !row.heading
                            x: 12
                            width: 28
                            height: 28
                            anchors.verticalCenter: parent.verticalCenter

                            Image {
                                id: appIcon
                                anchors.fill: parent
                                visible: !!row.modelData.icon && status === Image.Ready
                                source: row.modelData.icon || ""
                                sourceSize: Qt.size(56, 56)
                                asynchronous: true
                                smooth: true
                            }
                            Row {
                                visible: row.modelData.kind === "theme"
                                anchors.centerIn: parent
                                spacing: 0
                                Repeater {
                                    model: row.modelData.swatch || []
                                    Rectangle {
                                        required property var modelData
                                        required property int index
                                        width: index === 0 ? 10 : 4
                                        height: 22
                                        color: modelData
                                        border.width: index === 0 ? 1 : 0
                                        border.color: Theme.inactiveBorder
                                    }
                                }
                            }
                            Text {
                                textFormat: Text.PlainText
                                anchors.centerIn: parent
                                visible: row.modelData.kind !== "theme" && appIcon.status !== Image.Ready
                                text: row.modelData.glyph || ""
                                color: row.current ? Theme.accent : Theme.foregroundDim
                                font.family: Theme.font
                                font.pixelSize: 18
                            }
                        }

                        Column {
                            visible: !row.heading
                            anchors.left: iconBox.right
                            anchors.leftMargin: 12
                            anchors.right: side.left
                            anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 1
                            Text {
                                textFormat: Text.PlainText
                                width: parent.width
                                elide: Text.ElideRight
                                text: row.modelData.kind === "theme" && launcher.path === row.modelData.category ? row.modelData.name : row.modelData.title
                                color: row.current ? Theme.selectionText : Theme.foreground
                                font.family: Theme.font
                                font.pixelSize: 15
                            }
                            Text {
                                textFormat: Text.PlainText
                                width: parent.width
                                visible: text.length > 0
                                elide: Text.ElideRight
                                text: launcher.armed === row.modelData ? "Press Enter again to run it" : (row.modelData.subtitle || "")
                                color: launcher.armed === row.modelData ? Theme.yellow : Theme.muted
                                font.family: Theme.font
                                font.pixelSize: 12
                            }
                        }

                        // Right edge: where it lives, or that Tab opens it.
                        Text {
                            textFormat: Text.PlainText
                            id: side
                            visible: !row.heading
                            anchors.right: parent.right
                            anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            color: (row.modelData.theme && row.modelData.theme === Theme.name) || row.modelData.shown ? Theme.accent : Theme.muted
                            font.family: Theme.font
                            font.pixelSize: 12
                            text: {
                                const m = row.modelData;
                                if (m.kind === "category") return "›";
                                if (m.theme && m.theme === Theme.name) return " current";
                                if (m.shown) return " current";
                                if (m.actions && m.actions.length) return m.actions.length + " more ";
                                if (m.hint) return m.hint;
                                // A search result from outside this list: where it lives.
                                if (m.kind === "app" && launcher.path !== "apps") return "App";
                                if ((m.category || "") !== launcher.path && m.category) return Catalog.categoryTitle(m.category);
                                if (m.kind === "command" && !m.category && launcher.path !== "") return "Home";
                                return "";
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: false
                            enabled: !row.heading
                            onClicked: { launcher.selected = row.index; launcher.activate(row.modelData); }
                        }
                    }
                }

                Text {
                    textFormat: Text.PlainText
                    visible: list.count === 0
                    width: parent.width
                    height: 44
                    verticalAlignment: Text.AlignVCenter
                    horizontalAlignment: Text.AlignHCenter
                    text: "Nothing matches “" + launcher.query + "”"
                    color: Theme.muted
                    font.family: Theme.font
                    font.pixelSize: 14
                }

                // ---- Footer ----
                Item {
                    width: parent.width
                    height: 18
                    Text {
                        textFormat: Text.PlainText
                        anchors.left: parent.left
                        anchors.leftMargin: 4
                        text: launcher.message || (Catalog.problems.length
                            ? " " + Catalog.problems.length + " problem" + (Catalog.problems.length > 1 ? "s" : "") + " in the command files: menu-commands --check"
                            : "")
                        color: launcher.message ? Theme.accent : Theme.yellow
                        font.family: Theme.font
                        font.pixelSize: 11
                        elide: Text.ElideRight
                        width: parent.width - keys.implicitWidth - 16
                    }
                    Text {
                        textFormat: Text.PlainText
                        id: keys
                        anchors.right: parent.right
                        anchors.rightMargin: 4
                        text: launcher.level ? "↵ run   ⇥ open   ⌫ back   esc close" : "↵ run   ⇥ open   @ apps   ! system   esc close"
                        color: Theme.muted
                        font.family: Theme.font
                        font.pixelSize: 11
                    }
                }
            }
        }

        onVisibleChanged: if (visible) input.forceActiveFocus()
    }
}
