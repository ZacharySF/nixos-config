pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Memory cap shared by all omp sessions and what they start (omp.slice, set up
// in home/omp.nix). systemd holds the value: set-property applies it at once
// and keeps it across reboots.
Singleton {
    id: root

    property string slice: "omp.slice"
    // Set by the popover; refreshes every 3 s.
    property bool watching: false

    property real total: 0 // bytes of RAM
    // Shares of RAM, 0..1.
    property real cap: 1
    property real used: 0 // held by the sessions, without file cache
    // Slider position until systemd has applied it.
    property real pending: -1
    property bool dirty: false
    readonly property real shown: pending >= 0 ? pending : cap
    // The kernel kills sessions when the cap drops below what they hold.
    readonly property real floor: Math.min(1, Math.max(0.2, used + 0.05))

    function gb(share) {
        return (share * total / 1073741824).toFixed(1);
    }

    function request(v) {
        pending = Math.max(floor, Math.min(1, v));
        dirty = true;
        if (!setter.running)
            flush();
    }

    function flush() {
        dirty = false;
        setter.command = ["systemctl", "--user", "set-property", slice, `MemoryMax=${Math.round(pending * 100)}%`];
        setter.running = true;
    }

    Process {
        id: setter

        onExited: {
            if (root.dirty)
                root.flush();
            else
                reader.running = true;
        }
    }

    // RAM, cap and use in bytes, one per line. A slice without sessions has no
    // cgroup, so no third line.
    Process {
        id: reader

        command: ["sh", "-c", `
awk '/^MemTotal/ { printf "%d\\n", $2 * 1024 }' /proc/meminfo
systemctl --user show -P MemoryMax "$1"
cg=$(systemctl --user show -P ControlGroup "$1")
[ -z "$cg" ] || awk '/^(anon|shmem|kernel) / { n += $2 } END { printf "%d\\n", n }' "/sys/fs/cgroup$cg/memory.stat"
`, "sh", root.slice]
        stdout: StdioCollector {
            onStreamFinished: {
                const [total, cap, used] = text.trim().split("\n");
                root.total = Number(total);
                root.cap = cap === "infinity" ? 1 : Number(cap) / root.total;
                root.used = Number(used ?? 0) / root.total;
                if (!setter.running)
                    root.pending = -1;
            }
        }
    }

    Timer {
        interval: 3000
        running: root.watching
        repeat: true
        triggeredOnStart: true
        onTriggered: reader.running = true
    }
}
