import QtQuick
import Quickshell
import qs.bar
import qs.services

// Run with NIRI_SOCKET unset, so the windows below are the only ones.
ShellRoot {
    FocusedWindow { id: button }
    Timer {
        interval: 500
        running: true
        onTriggered: {
            // [app id, window title, bar label]
            const cases = [
                ["org.wezfurlong.wezterm", "⟦Cram lab⟧ π > 📚 CRAM: Add restart guide", "Cram lab"],
                ["org.wezfurlong.wezterm", "⟦Cram lab⟧ π ⠙ tmp", "Cram lab"],
                // WezTerm numbers the title once a window has several tabs.
                ["org.wezfurlong.wezterm", "[1/2] ⟦Cram lab⟧ π > tmp", "Cram lab"],
                // Tern's native title has no π.
                ["so.stencil.tern", "⟦Cram lab⟧ Add restart guide", "Cram lab"],
                ["org.wezfurlong.wezterm", "π > 📚 CRAM: Add restart guide", "wezterm"],
                ["firefox", "What does ⟦e⟧ mean? — Mozilla Firefox", "firefox"],
            ];
            let failed = 0;
            for (const [app_id, title, want] of cases) {
                Niri.handle(JSON.stringify({ WindowsChanged: { windows: [{ id: 1, app_id, title, is_focused: true }] } }));
                const got = Array.from(button.content).find(item => item.text !== undefined).text;
                if (got === want) continue;
                console.error(`FAIL: "${title}" shows "${got}", want "${want}"`);
                failed++;
            }
            if (failed === 0) console.log("PASS: bar shows the names given to omp windows");
            Qt.exit(failed === 0 ? 0 : 1);
        }
    }
}
