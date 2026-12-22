// Ctrl+P names this omp window. The name leads the terminal title as ⟦name⟧,
// where the bar picks it up (home/quickshell/bar/FocusedWindow.qml). It belongs
// to the window: /new and /resume keep it, quitting omp drops it.
import type { ExtensionAPI, ExtensionContext } from "@oh-my-pi/pi-coding-agent";
import { lookup } from "@oh-my-pi/pi-coding-agent/config/registry";

export default function windowName(pi: ExtensionAPI) {
  let name = "";

  async function rename(ctx: ExtensionContext) {
    const typed = await ctx.ui.input(
      name ? `Name this window (now "${name}", empty removes it)` : "Name this window",
    );
    if (typed === undefined) return;
    name = typed.trim();
    const prefix = lookup("tui.titlePrefix")!;
    if (name) prefix.override(pi.pi.settings, `⟦${name}⟧`);
    else prefix.clearOverride(pi.pi.settings);
  }

  pi.on("session_start", (_event, ctx) => {
    // registerShortcut ignores Ctrl+P (omp reserves it), so take it in the
    // composer; keybindings.yml unbinds the role cycling that would get it first.
    ctx.ui.composer?.addKeyHandler(key => {
      if (key.id !== "ctrl+p" || key.kind !== "press") return false;
      // Detached, so an uncaught rejection here would end the omp session.
      rename(ctx).catch(error => ctx.ui.notify(`Window name: ${error}`, "error"));
      return true;
    });
  });
}
