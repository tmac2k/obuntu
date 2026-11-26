//@ pragma StateDir $BASE/obuntu/quickshell
//@ pragma CacheDir $BASE/obuntu/quickshell
//@ pragma DataDir $BASE/obuntu/quickshell-data
// Obuntu's Quickshell: the launcher and the bar. Started by the niri session
// (obuntu shell); `qs -p` this folder to try changes, and Quickshell reloads
// the QML whenever a file here is saved.
import Quickshell

ShellRoot {
    Launcher { id: launcher }
    Bar { onLauncherRequested: launcher.toggle() }
}
