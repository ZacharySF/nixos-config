import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

// Moves the omp memory slider against a throwaway slice and reads back the
// limit systemd applied.
ShellRoot {
    id: check

    // Slider position and the limit that must result, share and % of RAM.
    readonly property var cases: [
        { ask: 0.6, want: 60 },
        { ask: 0, want: 20 }, // never down to nothing
        { ask: 0.9, want: 70 }, // never above the point where the kernel kills
    ]
    property int at: -1 // -1: OmpLimit is still reading the slice
    property int failed: 0

    function next() {
        if (++at === cases.length) {
            cleanup.running = true;
            return;
        }
        OmpLimit.request(0.5); // a drag passes other values on the way
        OmpLimit.request(cases[at].ask);
        settle.start();
    }

    Process {
        running: true
        command: ["systemctl", "--user", "set-property", "--runtime", "ompcheck.slice", "MemoryMax=70%"]
        onExited: {
            OmpLimit.slice = "ompcheck.slice";
            OmpLimit.watching = true;
            settle.start();
        }
    }

    Timer {
        id: settle

        interval: 1000
        onTriggered: {
            if (check.at < 0)
                check.next();
            else
                show.running = true;
        }
    }

    Process {
        id: show

        command: ["sh", "-c", "systemctl --user show -P MemoryHigh ompcheck.slice; awk '/^MemTotal/ { printf \"%d\", $2 * 1024 }' /proc/meminfo"]
        stdout: StdioCollector {
            onStreamFinished: {
                const [high, total] = text.split("\n").map(Number);
                const got = Math.round(high / total * 100);
                const c = check.cases[check.at];
                if (got !== c.want) {
                    console.error(`FAIL: slider at ${c.ask * 100}% gives a ${got}% limit, want ${c.want}%`);
                    check.failed++;
                }
                check.next();
            }
        }
    }

    Process {
        id: cleanup

        command: ["systemctl", "--user", "revert", "ompcheck.slice"]
        onExited: {
            if (check.failed === 0)
                console.log("PASS: the slider sets how much RAM omp keeps, between 20% and the point where the kernel kills");
            Qt.exit(check.failed === 0 ? 0 : 1);
        }
    }
}
