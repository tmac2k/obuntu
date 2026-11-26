pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// niri's workspaces, live from its IPC event stream
// (`niri msg --json event-stream`, one JSON event per line). The stream
// starts with the full state, then sends changes. If niri isn't running (a
// `qs -p` outside the niri session), the list stays empty.
Singleton {
    id: niri

    // [{ id, idx, name, output, isActive, isFocused, isUrgent, hasWindows }],
    // sorted by output, then idx.
    property var workspaces: []
    readonly property bool available: Quickshell.env("NIRI_SOCKET") !== ""

    function on(output) {
        return workspaces.filter(w => w.output === output);
    }

    // Go to a workspace by its id. The CLI only takes an index or a name, and
    // an index is per output, so focus its output first.
    function focus(ws) {
        if (!ws) return;
        const target = ws.name ? ws.name : String(ws.idx);
        Quickshell.execDetached(["sh", "-c", 'niri msg action focus-monitor "$1" && niri msg action focus-workspace "$2"',
                                 "sh", ws.output || "", target]);
    }
    function focusRelative(delta) {
        Quickshell.execDetached(["niri", "msg", "action", delta > 0 ? "focus-workspace-down" : "focus-workspace-up"]);
    }

    function setAll(list) {
        const out = list.map(w => ({
            id: w.id, idx: w.idx, name: w.name || "", output: w.output || "",
            isActive: !!w.is_active, isFocused: !!w.is_focused, isUrgent: !!w.is_urgent,
            hasWindows: w.active_window_id !== null && w.active_window_id !== undefined,
        }));
        out.sort((a, b) => a.output.localeCompare(b.output) || a.idx - b.idx);
        workspaces = out;
    }

    function update(fn) {
        workspaces = workspaces.map(w => fn(Object.assign({}, w)));
    }

    function handle(line) {
        let ev;
        try { ev = JSON.parse(line); } catch (e) { return; }
        if (ev.WorkspacesChanged) {
            setAll(ev.WorkspacesChanged.workspaces);
        } else if (ev.WorkspaceActivated) {
            const id = ev.WorkspaceActivated.id;
            const focused = ev.WorkspaceActivated.focused;
            const target = workspaces.find(w => w.id === id);
            if (!target) return;
            update(w => {
                if (w.output === target.output) w.isActive = w.id === id;
                if (focused) w.isFocused = w.id === id;
                return w;
            });
        } else if (ev.WorkspaceActiveWindowChanged) {
            const e = ev.WorkspaceActiveWindowChanged;
            update(w => {
                if (w.id === e.workspace_id) w.hasWindows = e.active_window_id !== null;
                return w;
            });
        } else if (ev.WorkspaceUrgencyChanged) {
            const e = ev.WorkspaceUrgencyChanged;
            update(w => { if (w.id === e.id) w.isUrgent = e.urgent; return w; });
        }
    }

    Process {
        id: stream
        running: niri.available
        command: ["niri", "msg", "--json", "event-stream"]
        stdout: SplitParser {
            onRead: line => niri.handle(line)
        }
        // niri restarted or the stream broke: connect again shortly.
        onExited: if (niri.available) retry.restart()
    }
    Timer {
        id: retry
        interval: 1000
        onTriggered: stream.running = true
    }
}
