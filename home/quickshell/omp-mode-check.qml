import QtQuick
import Quickshell
import Quickshell.Io
import qs.bar
import qs.services

// The mode button must follow omp-mode's status file and switch to the other mode
// on click. A shell script stands in for omp-mode: it writes the file.
ShellRoot {
    id: check

    readonly property string dir: "/tmp/omp-mode-check"
    // Status, then what the button must show: icon, number, words in the tooltip.
    readonly property var cases: [
        { visible: false }, // omp-mode is not running
        { status: { mode: "work", waiting: [] }, visible: true, icon: "computer", number: "", tooltip: "Work mode" },
        {
            status: { mode: "work", waiting: [{ what: "pytest", where: "kitty" }, { what: "cargo build", where: "cram" }] },
            visible: true, icon: "computer", number: "2", tooltip: "Waiting: cargo build in cram"
        },
        { click: true, visible: true, icon: "bedtime", number: "", tooltip: "Sleep mode" },
        { click: true, visible: true, icon: "computer", number: "", tooltip: "Work mode" },
    ]
    property int at: 0
    property int failed: 0

    function next() {
        if (++at === cases.length) {
            if (failed === 0)
                console.log("PASS: the bar shows omp's mode and queue, and a click switches it");
            Qt.exit(failed === 0 ? 0 : 1);
            return;
        }
        const c = cases[at];
        if (c.click)
            button.clicked();
        else
            write.exec(["sh", "-c", `printf %s "$1" > ${dir}/new && mv ${dir}/new ${dir}/status.json`, "sh", JSON.stringify(c.status)]);
        settle.start();
    }

    function verify() {
        const c = cases[at];
        const parts = Array.from(button.content);
        const icon = parts.find(item => item.name !== undefined);
        const label = parts.find(item => item.name === undefined && item.text !== undefined);
        const got = {
            visible: button.visible,
            icon: icon.name,
            number: label.visible ? `${label.text}` : "",
        };
        const wrong = got.visible !== c.visible || c.visible && (got.icon !== c.icon || got.number !== c.number || !button.tooltip.includes(c.tooltip));
        if (wrong) {
            console.error(`FAIL case ${at}: got ${JSON.stringify(got)} "${button.tooltip}", want ${JSON.stringify(c)}`);
            failed++;
        }
        next();
    }

    FloatingWindow {
        SleepMode {
            id: button
        }
    }

    Process {
        running: true
        command: ["sh", "-c", `rm -rf ${check.dir} && mkdir ${check.dir} && printf %s "$1" > ${check.dir}/omp-mode && chmod +x ${check.dir}/omp-mode`, "sh", `#!/bin/sh
echo '{"mode":"'$1'","waiting":[]}' > ${check.dir}/new
mv ${check.dir}/new ${check.dir}/status.json
`]
        onExited: {
            OmpMode.file = `${check.dir}/status.json`;
            OmpMode.command = `${check.dir}/omp-mode`;
            settle.start();
        }
    }
    Process {
        id: write
    }
    Timer {
        id: settle

        interval: 700
        onTriggered: check.verify()
    }
}
