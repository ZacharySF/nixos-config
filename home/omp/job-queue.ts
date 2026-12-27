// Tests and builds wait for their turn from omp-mode (mode.py), so that all chats
// together start them one after another instead of all at once.
//
// The wait sits in front of omp's own bash tool: a command's timeout starts when it
// runs, and approval, output and backgrounding stay omp's. The tool_call event is too
// early for this, omp sends it for a whole batch before the first call starts;
// registering another bash would drop omp's check for destructive commands.
import { connect } from "node:net";
import { basename } from "node:path";
import { type BashTool, ExtensionToolWrapper } from "@oh-my-pi/pi-coding-agent";

const SOCKET = `${process.env.XDG_RUNTIME_DIR ?? `/run/user/${process.getuid?.()}`}/omp-mode/sock`;
// omp-mode lets nothing wait longer than 10 minutes. This is for when it hangs.
const PATIENCE = 12 * 60_000;

const words = (text: string) => new Set(text.trim().split(/\s+/));
const TOOLS = words(`
  pytest tox nox mypy pyright uv uvx cargo rustc go make gmake ninja cmake ctest meson gcc g++ cc c++ clang clang++
  npm npx pnpm yarn bun bunx deno tsc vue-tsc svelte-check vite vitest jest mocha playwright webpack rollup esbuild
  eslint prettier wrangler java javac mvn gradle nix nix-build nix-shell nixos-rebuild verilator iverilog vvp yosys
  sby openroad klayout magic netgen ngspice librelane ffmpeg blender firefox chromium latexmk pdflatex xelatex
  lualatex typst sage hyperfine`);
const SHELLS = words("bash sh zsh");
const INTERPRETERS = /^(python[\d.]*|node|tsx|ruby|perl)$/;
const PREFIXES = words("nice ionice timeout time env nohup exec command setsid stdbuf taskset xvfb-run sudo then do else ! { if while until");
// What may stand between a prefix and the program: options, numbers, cores, variables.
const PREFIX_ARGUMENT = /^-|^\d[\d.,-]*[smhd]?$|^\w+\+?=/;

/** The command without heredocs, quoted text, comments and output files, none of which is a program. */
function bare(command: string) {
  const lines: string[] = [];
  let ends: string[] = [];
  for (const line of command.split("\n")) {
    if (ends.length > 0) {
      if (line.trim() === ends[0]) ends.shift();
      continue;
    }
    lines.push(line);
    ends = [...line.matchAll(/<<-?\s*(['"]?)([A-Za-z_][\w-]*)\1/g)].map(match => match[2]);
  }
  return lines.join("\n").replace(/'[^']*'|"(?:\\.|[^"\\])*"/g, "Q").replace(/(^|\s)#.*|\d?>>?\s*[^\s;&|()]+/g, "$1");
}

/** Names the first program in a command that may need much CPU or RAM. */
function heavy(command: string): string | undefined {
  for (const part of bare(command).split(/&&|\|\||\$\(|[;|&\n()`]/)) {
    const [program = "", ...args] = withoutPrefixes(part.trim().split(/\s+/));
    const name = basename(program);
    if (TOOLS.has(name)) return args[0] && /^\w/.test(args[0]) ? `${name} ${args[0]}` : name;
    if (SHELLS.has(name) && args.length > 0) {
      const file = args.find(arg => !arg.startsWith("-"));
      return file && file !== "Q" ? basename(file) : name;
    }
    if (INTERPRETERS.test(name)) {
      for (const [n, arg] of args.entries()) {
        if (arg === "-m") return args[n + 1];
        if (arg === "--test") return `${name} --test`;
        if (/^-[cep]?$|^</.test(arg)) break; // a line of code, not a program
        if (!arg.startsWith("-")) return basename(arg);
      }
    } else if (/^[\w.][^$]*\//.test(program)) {
      return name; // a program of the project's own
    }
  }
}

function withoutPrefixes(words: string[]) {
  let at = 0;
  for (let prefix = ""; at < words.length; at++) {
    if (PREFIXES.has(words[at])) prefix = words[at];
    else if (prefix === "env" && words[at - 1] === "-u") continue;
    else if (!PREFIX_ARGUMENT.test(words[at])) break;
  }
  return words.slice(at);
}

/** Resolves once the command may start, with what to call when it is done. */
async function turn(request: object, stop: AbortSignal, waiting: (ahead: number) => void) {
  for (let attempt = 0; attempt < 5 && !stop.aborted; attempt++) {
    const socket = connect(SOCKET);
    socket.unref();
    const { promise, resolve } = Promise.withResolvers<"start" | "again">();
    const start = () => resolve("start");
    let connected = false;
    let received = "";
    stop.addEventListener("abort", start, { once: true });
    socket.on("connect", () => {
      connected = true;
      socket.write(`${JSON.stringify(request)}\n`);
    });
    socket.on("data", data => {
      received += data;
      const lines = received.split("\n");
      received = lines.pop()!;
      for (const line of lines) {
        const { go, ahead } = JSON.parse(line);
        if (go) start();
        else waiting(ahead);
      }
    });
    // Without omp-mode nothing waits. Lost halfway, it is only restarting.
    socket.on("error", () => {});
    socket.on("close", () => resolve(connected ? "again" : "start"));
    const next = await promise;
    stop.removeEventListener("abort", start);
    if (next === "start") {
      if (stop.aborted) socket.destroy();
      return () => socket.destroy();
    }
    await Bun.sleep(1000);
  }
  return () => {};
}

const QUEUED = Symbol.for("omp-mode.queued");

export default function jobQueue() {
  // Every tool call of all chats and subagents in this thread goes through it. Not
  // BashTool itself: a chat that is already open keeps the execute it started with.
  const calls = ExtensionToolWrapper.prototype as ExtensionToolWrapper & { [QUEUED]?: true };
  if (calls[QUEUED]) return;
  calls[QUEUED] = true;

  const execute = calls.execute;
  calls.execute = async function (id, input, signal, onUpdate, ctx) {
    // A named command is a server, not a test. One started by an eval cell has to
    // finish within the cell's own timeout.
    const queued = this.tool.name === "bash" && !input.name && !ctx?.parentToolCallId;
    const what = queued ? heavy(input.command) : undefined;
    if (!what) return execute.call(this, id, input, signal, onUpdate, ctx);

    const { session } = this.tool as BashTool;
    const directory = /^\s*cd\s+["']?([^\s;&|"']+)/.exec(input.command)?.[1] ?? session.cwd;
    // A message from you ends the wait: omp then moves the command to the background
    // and answers.
    const stop = [signal, ctx?.toolCall?.steeringSignal, AbortSignal.timeout(PATIENCE)].filter(s => s !== undefined);
    const done = await turn({ do: "run", what, where: basename(directory) }, AbortSignal.any(stop), ahead =>
      onUpdate?.({ content: [{ type: "text", text: `Waiting for its turn (omp-mode), ${ahead} ahead` }], details: {} }),
    );
    try {
      return await execute.call(this, id, input, signal, onUpdate, ctx);
    } finally {
      done();
    }
  };
}
