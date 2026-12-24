// Ctrl+P names this omp window. The name leads the terminal title as ⟦name⟧,
// where the bar picks it up (home/quickshell/bar/FocusedWindow.qml). It is saved
// in the open session, so reopening that session brings it back.
import type { ExtensionAPI, ExtensionContext } from "@oh-my-pi/pi-coding-agent";
import { setTerminalTitlePrefix } from "@oh-my-pi/pi-coding-agent/utils/title-generator";

const ENTRY = "nixos-config.window-name";

export default function windowName(pi: ExtensionAPI) {
  let name = "";

  // "" once a name was removed, undefined if there never was one. Reads the whole
  // session, not just the current branch, so going back in it keeps the name.
  function savedName(ctx: ExtensionContext) {
    let saved: string | undefined;
    for (const entry of ctx.sessionManager.getEntries())
      if (entry.type === "custom" && entry.customType === ENTRY && typeof entry.data === "string") saved = entry.data;
    return saved;
  }

  function showAndSave(ctx: ExtensionContext) {
    // Not the tui.titlePrefix setting: omp starts following changes to it only
    // after session_start, too late for a name that is brought back.
    setTerminalTitlePrefix(name && `⟦${name}⟧`);
    if (name !== (savedName(ctx) ?? "")) pi.appendEntry(ENTRY, name);
  }

  // The window has moved to another session. A reopened one shows its own name; a
  // new one, or one that was never named, gets the window's.
  function follow(ctx: ExtensionContext, reopened: boolean) {
    // Subagents and omp -p load this file too, but only a window has a composer.
    if (!ctx.ui.composer) return;
    if (reopened) name = savedName(ctx) ?? name;
    showAndSave(ctx);
  }

  async function rename(ctx: ExtensionContext) {
    const typed = await ctx.ui.input(
      name ? `Name this window (now "${name}", empty removes it)` : "Name this window",
    );
    if (typed === undefined) return;
    name = typed.trim();
    showAndSave(ctx);
  }

  pi.on("session_start", (_event, ctx) => {
    follow(ctx, true);
    // registerShortcut ignores Ctrl+P (omp reserves it), so take it in the
    // composer; keybindings.yml unbinds the role cycling that would get it first.
    ctx.ui.composer?.addKeyHandler(key => {
      if (key.id !== "ctrl+p" || key.kind !== "press") return false;
      // Detached, so an uncaught rejection here would end the omp session.
      rename(ctx).catch(error => ctx.ui.notify(`Window name: ${error}`, "error"));
      return true;
    });
  });
  pi.on("session_switch", (event, ctx) => follow(ctx, event.reason === "resume"));
  // Forking from an earlier message copies the session only up to there, which can
  // leave the name out.
  pi.on("session_branch", (_event, ctx) => follow(ctx, false));
}
