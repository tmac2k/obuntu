import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Networking

// The top bar: one per output, on the top edge, with an exclusive zone so
// windows sit below it. Colors and font from the theme (Theme.qml).
//
//   [O] 1 2 3                Thu 26 Nov  17:52                  vol net bat
Scope {
    id: bar

    signal launcherRequested()

    readonly property int barHeight: 30

    // Material Design glyphs from the Nerd Font, by code point.
    function glyph(cp) { return String.fromCodePoint(cp); }

    // ---- Shared state, for every output's bar ----

    PwObjectTracker { objects: Pipewire.defaultAudioSink ? [Pipewire.defaultAudioSink] : [] }
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var audio: sink && sink.audio ? sink.audio : null
    readonly property string volumeGlyph: {
        if (!audio) return glyph(0xF0581);
        if (audio.muted || audio.volume <= 0.001) return glyph(0xF0581);
        if (audio.volume < 0.34) return glyph(0xF057F);
        if (audio.volume < 0.67) return glyph(0xF0580);
        return glyph(0xF057E);
    }
    function changeVolume(delta) {
        if (!audio) return;
        audio.muted = false;
        audio.volume = Math.max(0, Math.min(1, Math.round((audio.volume + delta) * 100) / 100));
    }

    // The device that carries the connection: wired first, then Wi-Fi.
    readonly property var netDevice: {
        let best = null;
        for (const d of Networking.devices.values) {
            if (!d.connected) continue;
            if (d.type === DeviceType.Wired) return d;
            if (d.type === DeviceType.Wifi && !best) best = d;
        }
        return best;
    }
    readonly property var wifiNetwork: {
        if (!netDevice || netDevice.type !== DeviceType.Wifi) return null;
        for (const n of netDevice.networks.values) if (n.connected) return n;
        return null;
    }
    readonly property string netGlyph: {
        if (!netDevice) return glyph(0xF0318);                 // lan-disconnect
        if (netDevice.type === DeviceType.Wired) return glyph(0xF0200); // ethernet
        const s = wifiNetwork ? wifiNetwork.signalStrength : 0;
        if (s >= 0.75) return glyph(0xF0928);
        if (s >= 0.5) return glyph(0xF0925);
        if (s >= 0.25) return glyph(0xF0922);
        return glyph(0xF091F);
    }
    readonly property string netTitle: !netDevice ? "Offline"
        : wifiNetwork ? wifiNetwork.name + " (" + Math.round(wifiNetwork.signalStrength * 100) + "%)"
        : netDevice.name

    readonly property var battery: UPower.displayDevice
    readonly property bool hasBattery: !!battery && battery.isLaptopBattery && battery.isPresent
    readonly property bool charging: hasBattery && (battery.state === UPowerDeviceState.Charging
        || battery.state === UPowerDeviceState.FullyCharged || battery.state === UPowerDeviceState.PendingCharge)
    readonly property int batteryPercent: hasBattery ? Math.round(battery.percentage * 100) : 0
    readonly property string batteryGlyph: {
        if (charging) return glyph(0xF0084);
        if (batteryPercent >= 95) return glyph(0xF0079);
        const step = Math.max(1, Math.min(9, Math.floor(batteryPercent / 10)));
        return glyph(0xF007A + step - 1);                       // battery-10 .. battery-90
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    // 12-hour (AM/PM) or 24-hour clock; double-click the clock to switch.
    // Kept in ~/.local/state/obuntu/bar.json so it survives a restart.
    property bool clock24h: false
    readonly property string statePath: (Quickshell.env("XDG_STATE_HOME")
        || (Quickshell.env("HOME") + "/.local/state")) + "/obuntu/bar.json"
    FileView {
        id: stateFile
        path: bar.statePath
        printErrors: false
        atomicWrites: true
        onLoaded: {
            try {
                const s = JSON.parse(text());
                if (s && typeof s.clock24h === "boolean") bar.clock24h = s.clock24h;
            } catch (e) {
                console.warn("bar.json is damaged; using the 12-hour clock");
            }
        }
    }
    function toggleClockFormat() {
        clock24h = !clock24h;
        stateFile.setText(JSON.stringify({ clock24h: clock24h }) + "\n");
    }

    // For checking the look without a screenshot tool: saves the first
    // output's bar as a PNG.
    IpcHandler {
        target: "bar"
        function grab(path: string): void {
            const w = bars.instances[0];
            if (w) w.content.grabToImage(r => r.saveToFile(path));
        }
        function count(): int { return bars.instances.length; }
    }

    // ---- One bar per output ----

    Variants {
        id: bars
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            anchors { top: true; left: true; right: true }
            implicitHeight: bar.barHeight
            color: Theme.backgroundDark
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.namespace: "obuntu-bar"
            exclusionMode: ExclusionMode.Auto

            readonly property var workspaces: Niri.on(modelData.name)
            readonly property Item content: content

            Item {
            id: content
            anchors.fill: parent

            // A thin line in the theme's border color along the bottom.
            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 1
                color: Theme.inactiveBorder
            }

            // ---- Left: the button and the workspaces ----
            Row {
                anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                spacing: 6

                // The Obuntu mark: a ring with a dot, in the accent color.
                Rectangle {
                    id: logo
                    width: 26
                    height: 22
                    radius: 6
                    anchors.verticalCenter: parent.verticalCenter
                    color: logoMouse.containsMouse ? Theme.backgroundLight : "transparent"
                    Rectangle {
                        anchors.centerIn: parent
                        width: 14; height: 14; radius: 7
                        color: "transparent"
                        border.width: 2
                        border.color: Theme.accent
                        Rectangle {
                            anchors.centerIn: parent
                            width: 4; height: 4; radius: 2
                            color: Theme.accent
                        }
                    }
                    MouseArea {
                        id: logoMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: bar.launcherRequested()
                    }
                }

                Repeater {
                    model: win.workspaces
                    Rectangle {
                        id: ws
                        required property var modelData
                        anchors.verticalCenter: parent.verticalCenter
                        height: 20
                        width: Math.max(22, label.implicitWidth + 12)
                        radius: 5
                        color: modelData.isFocused ? Theme.accent
                            : modelData.isActive ? Theme.selection
                            : wsMouse.containsMouse ? Theme.backgroundLight : "transparent"
                        border.width: modelData.isUrgent ? 1 : 0
                        border.color: Theme.red
                        Text {
                            textFormat: Text.PlainText
                            id: label
                            anchors.centerIn: parent
                            text: ws.modelData.name || ws.modelData.idx
                            font.family: Theme.font
                            font.pixelSize: 13
                            font.bold: ws.modelData.isFocused
                            color: ws.modelData.isFocused ? Theme.background
                                : ws.modelData.hasWindows || ws.modelData.isActive ? Theme.barText : Theme.muted
                        }
                        MouseArea {
                            id: wsMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Niri.focus(ws.modelData)
                        }
                    }
                }
            }

            // Scrolling on the bar's empty space switches workspaces.
            MouseArea {
                anchors.fill: parent
                z: -1
                acceptedButtons: Qt.NoButton
                onWheel: wheel => Niri.focusRelative(wheel.angleDelta.y < 0 ? 1 : -1)
            }

            // ---- Centre: the clock ----
            Text {
                textFormat: Text.PlainText
                anchors.centerIn: parent
                text: Qt.formatDateTime(clock.date, bar.clock24h ? "ddd d MMM   HH:mm" : "ddd d MMM   h:mm AP")
                font.family: Theme.font
                font.pixelSize: 13
                font.bold: true
                color: Theme.barText

                MouseArea {
                    anchors.fill: parent
                    onDoubleClicked: bar.toggleClockFormat()
                }
            }

            // ---- Right: volume, network, battery ----
            Row {
                anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                spacing: 14

                Text {
                    textFormat: Text.PlainText
                    anchors.verticalCenter: parent.verticalCenter
                    text: bar.volumeGlyph
                    font.family: Theme.font
                    font.pixelSize: 16
                    color: bar.audio && bar.audio.muted ? Theme.muted : Theme.barText
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -4
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (bar.audio) bar.audio.muted = !bar.audio.muted
                        onWheel: wheel => bar.changeVolume(wheel.angleDelta.y > 0 ? 0.05 : -0.05)
                    }
                }

                Text {
                    textFormat: Text.PlainText
                    anchors.verticalCenter: parent.verticalCenter
                    text: bar.netGlyph
                    font.family: Theme.font
                    font.pixelSize: 16
                    color: bar.netDevice ? Theme.barText : Theme.muted
                }

                Row {
                    visible: bar.hasBattery
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4
                    Text {
                        textFormat: Text.PlainText
                        anchors.verticalCenter: parent.verticalCenter
                        text: bar.batteryGlyph
                        font.family: Theme.font
                        font.pixelSize: 16
                        color: !bar.charging && bar.batteryPercent <= 15 ? Theme.red : Theme.barText
                    }
                    Text {
                        textFormat: Text.PlainText
                        anchors.verticalCenter: parent.verticalCenter
                        text: bar.batteryPercent + "%"
                        font.family: Theme.font
                        font.pixelSize: 12
                        color: Theme.barText
                    }
                }
            }
            }
        }
    }
}
