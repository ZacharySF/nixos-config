pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Work and sleep mode of omp-mode (home/omp/mode.py): the mode, and which tests wait
// for their turn. The service replaces the file on every change.
Singleton {
    id: root

    property string file: (Quickshell.env("XDG_RUNTIME_DIR") ?? "") + "/omp-mode/status.json"
    property string command: "omp-mode"

    property string mode: "" // "" while the service is not running
    property var waiting: [] // [{ what, where }]

    function toggle() {
        Quickshell.execDetached([command, mode === "sleep" ? "work" : "sleep"]);
    }

    FileView {
        path: root.file
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const status = JSON.parse(text());
            root.mode = status.mode;
            root.waiting = status.waiting;
        }
        onLoadFailed: root.mode = ""
    }
}
