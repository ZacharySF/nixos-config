import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

// Moves the omp memory slider against a throwaway slice and reads back the
// cap systemd applied.
ShellRoot {
    id: check

    // Slider position, share of RAM the sessions hold, cap that must result.
    readonly property var cases: [
        { ask: 0.6, used: 0, want: 60 },
        { ask: 0, used: 0, want: 20 }, // never down to nothing
        { ask: 0.3, used: 0.5, want: 55 }, // never below what sessions hold
    ]
    property int at: 0
    property int failed: 0

    function next() {
        OmpLimit.used = cases[at].used;
        OmpLimit.request(0.9); // a drag passes other values on the way
        OmpLimit.request(cases[at].ask);
        settle.start();
    }

    Component.onCompleted: {
        OmpLimit.slice = "ompcheck.slice";
        next();
    }

    Timer {
        id: settle

        interval: 1000
        onTriggered: show.running = true
    }

    Process {
        id: show

        command: ["sh", "-c", "systemctl --user show -P MemoryMax ompcheck.slice; awk '/^MemTotal/ { printf \"%d\", $2 * 1024 }' /proc/meminfo"]
        stdout: StdioCollector {
            onStreamFinished: {
                const [max, total] = text.split("\n").map(Number);
                const got = Math.round(max / total * 100);
                const c = check.cases[check.at];
                if (got !== c.want) {
                    console.error(`FAIL: slider at ${c.ask * 100}% with ${c.used * 100}% held gives a ${got}% cap, want ${c.want}%`);
                    check.failed++;
                }
                if (++check.at < check.cases.length)
                    check.next();
                else
                    cleanup.running = true;
            }
        }
    }

    Process {
        id: cleanup

        command: ["systemctl", "--user", "revert", "ompcheck.slice"]
        onExited: {
            if (check.failed === 0)
                console.log("PASS: the slider sets the omp memory cap and stops above what sessions hold");
            Qt.exit(check.failed === 0 ? 0 : 1);
        }
    }
}
