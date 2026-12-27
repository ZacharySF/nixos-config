# A chat's tests and builds must wait for their turn from omp-mode, and nothing else
# about them or any other command may change. Drives the real omp offline, with a
# scripted model and a stand-in for omp-mode (mode.py).
# Run: nix build .#checks.x86_64-linux.omp-job-queue
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
home = Path(tempfile.mkdtemp())
runtime, project, agent = home / "run", home / "project", home / ".omp/agent"
for directory in (runtime / "omp-mode", project / "sub", agent / "extensions", home / "bin"):
    directory.mkdir(parents=True)
# Nothing else on PATH: the test must not really build or download anything.
for program in ("omp", "python3"):
    (home / "bin" / program).symlink_to(shutil.which(program))
(agent / "config.yml").write_text("setupVersion: 3\nmodelRoles:\n  default: fake/fake\n")
(agent / "extensions/job-queue.ts").symlink_to(HERE / "job-queue.ts")
# Says what $SCRIPT holds: one list of bash calls per turn, then "done". A subagent
# follows $SUBAGENT instead.
(agent / "extensions/fake-model.ts").write_text("""
import { AssistantMessageEventStream } from "@oh-my-pi/pi-ai";
export default pi => pi.registerProvider("fake", {
  baseUrl: "https://fake.invalid/", apiKey: "unused", api: "fake-api",
  streamSimple(model, context) {
    const none = { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 };
    const turn = context.messages.filter(message => message.role === "assistant").length;
    const subagent = JSON.stringify(context.messages[0]).includes("You are the subagent");
    const calls = JSON.parse(subagent ? process.env.SUBAGENT : process.env.SCRIPT)[turn] ?? [];
    const message = {
      role: "assistant", api: model.api, provider: model.provider, model: model.id,
      content: calls.length === 0 ? [{ type: "text", text: "done" }]
        : calls.map((call, n) => ({ type: "toolCall", id: `call_${turn}_${n}`, name: call.tool ?? "bash", arguments: call.arguments ?? call })),
      usage: { ...none, totalTokens: 0, cost: { ...none, total: 0 } },
      stopReason: calls.length === 0 ? "stop" : "toolUse", timestamp: Date.now(),
    };
    const stream = new AssistantMessageEventStream();
    stream.push({ type: "start", partial: message });
    message.content.forEach((toolCall, contentIndex) => {
      if (toolCall.type !== "toolCall") return;
      stream.push({ type: "toolcall_start", contentIndex, partial: message });
      stream.push({ type: "toolcall_end", contentIndex, toolCall, partial: message });
    });
    stream.push({ type: "done", reason: message.stopReason, message });
    return stream;
  },
  models: [{ id: "fake", name: "Fake", reasoning: false, input: ["text"],
    cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 }, contextWindow: 100000, maxTokens: 1000 }],
});
""")
# A test that takes a while and leaves its start and end behind.
(project / "slow.py").write_text(
    "import sys, time, pathlib\n"
    "name, seconds = sys.argv[1:]\n"
    "pathlib.Path(name + '.start').write_text(str(time.time()))\n"
    "time.sleep(float(seconds))\n"
    "pathlib.Path(name + '.end').write_text(str(time.time()))\n")

failed = 0


def check(what, ok, got=""):
    global failed
    print(("ok   " if ok else "FAIL ") + what + ("" if ok else f": {got}"), flush=True)
    failed += not ok


def at(name):
    """When a slow.py started or ended, None if it has not."""
    file = project / name
    return float(file.read_text()) if file.exists() and file.read_text() else None


def until(condition, seconds=15.0):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if value := condition():
            return value
        time.sleep(0.02)
    return condition()


class Asked:
    def __init__(self, connection):
        self.connection = connection
        self.request = json.loads(connection.makefile().readline())

    def tell(self, message):
        self.at = time.time()
        self.connection.sendall(json.dumps(message).encode() + b"\n")

    def left(self, seconds):
        self.connection.settimeout(seconds)
        try:
            return self.connection.recv(1) == b""
        except TimeoutError:
            return False


class Service:
    """Stands in for omp-mode."""

    def __enter__(self):
        self.path = runtime / "omp-mode/sock"
        self.path.unlink(missing_ok=True)
        self.listener = socket.socket(socket.AF_UNIX)
        self.listener.bind(str(self.path))
        self.listener.listen(64)
        return self

    def __exit__(self, *_):
        self.listener.close()
        self.path.unlink(missing_ok=True)

    def asked(self, seconds=20.0):
        self.listener.settimeout(seconds)
        try:
            return Asked(self.listener.accept()[0])
        except TimeoutError:
            return None


class Omp:
    def __init__(self, *turns):
        turns = [[call if isinstance(call, dict) else {"command": call} for call in turn] for turn in turns]
        self.process = subprocess.Popen(
            ["omp", "--mode", "rpc", "--no-session", "--no-title"], cwd=project, text=True,
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
            env={"HOME": str(home), "XDG_RUNTIME_DIR": str(runtime), "PATH": str(home / "bin"),
                 "LANG": "C.UTF-8", "SCRIPT": json.dumps(turns),
                 "SUBAGENT": json.dumps([[{"command": "python3 slow.py subagent 0"}]])})
        self.results = []
        self.say(id="1", type="prompt", message="go")

    def say(self, **command):
        self.process.stdin.write(json.dumps(command) + "\n")
        self.process.stdin.flush()

    def finish(self):
        """The text of every tool result, once the agent is done with the prompt."""
        for line in self.process.stdout:
            event = json.loads(line)
            if event.get("type") == "tool_execution_end":
                self.results.append("".join(part.get("text", "") for part in event["result"]["content"]))
            if event.get("type") == "prompt_result":
                break
        self.process.stdin.close()
        self.process.wait(timeout=20)
        return self.results


light = [
    "echo pytest; echo cargo build",
    "grep -c pytest slow.py; ls node_modules make; true",
    "cat > made.py <<'E'\nimport pytest\ncargo build\nE\nwc -l made.py",
    "python3 -c 'print(1)'; node -e '1'",
    "python3 - <<'E'\nprint('npm run build')\nE",
    "git --version # then make",
    "sleep 0.1 && pkill -f 'pytest -q nothing'",
    "sub/python - <<'E'\nE\n. ./env.sh; source env.sh",
    "python3 2>/dev/null -c 'print(1)' > made.txt",
]
heavy = {
    "cargo build --release 2>&1 | tail -3": "cargo build",
    "cd sub && nice -n 10 npx vitest run": "npx vitest",
    "env -u CI timeout -k 5 20 .venv/bin/python -m pytest -q tests/test_a.py": "pytest",
    "A=1 B='2 3' npm run -s check | tail -3": "npm run",
    "for f in a b; do node shots/$f.mjs; done": "$f.mjs",
    "echo 'first'; (make -j8)": "make",
    "node --experimental-strip-types --test tests/a.test.mjs": "node --test",
    "nix develop --command bash -c 'cargo test'": "nix develop",
    "xvfb-run -a bash -c 'pytest'": "bash",
    "git status --short\n./build.sh": "build.sh",
    "x=$(uv run --quiet tool.py)": "uv run",
}

try:
    with Service() as service:
        omp = Omp([{"command": command} for command in light])
        asked = service.asked(3)
        check("light commands do not ask", asked is None, asked and asked.request)
        if asked:
            sys.exit(1)
        results = omp.finish()
        check("and run", len(results) == len(light) and any("pytest\ncargo build" in text for text in results), results)

        omp = Omp(*([command] for command in heavy))
        got = []
        for _ in heavy:
            if (one := service.asked()) is None:
                break
            got.append(one.request)
            one.tell({"go": True})
        omp.finish()
        want = [{"do": "run", "what": what, "where": "sub" if command.startswith("cd sub") else "project"}
                for command, what in heavy.items()]
        for command, expected, request in zip(heavy, want, got + [None] * len(heavy)):
            check(f"asks before: {command.splitlines()[-1]}", request == expected, request)

        omp = Omp([{"command": "python3 slow.py a 1", "timeout": 6}, "python3 slow.py b 1", "echo light > light.txt"])
        a, b = service.asked(), service.asked()
        a.tell({"ahead": 0})
        b.tell({"ahead": 1})
        until((project / "light.txt").exists, 5)
        time.sleep(7)
        check("a test waits for its turn", at("a.start") is None and at("b.start") is None)
        check("a light command beside it does not", (project / "light.txt").exists())
        a.tell({"go": True})
        check("its turn ends with it", a.left(10) and at("a.end") is not None)
        check("two tests sent together take turns", at("b.start") is None)
        b.tell({"go": True})
        results = omp.finish()
        check("waiting does not count toward its timeout", at("b.end") and not any("deadline" in text for text in results), results)

        omp = Omp(["python3 slow.py stopped 1"])
        stopped = service.asked()
        omp.say(type="abort")
        check("Esc gives up its place", stopped.left(5))
        omp.finish()
        check("and it never runs", at("stopped.start") is None)

        omp = Omp(["python3 slow.py answered 1"])
        answered = service.asked()
        omp.say(type="steer", message="hello?")
        check("a message to a waiting chat gets through", until(lambda: at("answered.start"), 5) is not None)
        omp.finish()

        omp = Omp(["python3 slow.py restarted 1"])
        service.asked().connection.close()
        again = service.asked(10)
        check("a restart of omp-mode keeps it waiting", again is not None and at("restarted.start") is None)
        again.tell({"go": True})
        omp.finish()

        omp = Omp([{"tool": "task", "arguments": {"context": "none", "i": "Testing", "tasks": [
            {"name": "Sub", "task": "You are the subagent", "solutionSpace": "one command"}]}}])
        subagent = service.asked()
        check("a subagent's test waits too", subagent is not None and at("subagent.start") is None)
        if subagent:
            subagent.tell({"go": True})
            check("and starts on its turn", until(lambda: at("subagent.start"), 15) is not None)
        omp.finish()

    Omp(["python3 slow.py alone 0"]).finish()
    check("without omp-mode everything runs at once", at("alone.end") is not None)
finally:
    shutil.rmtree(home, ignore_errors=True)

sys.exit(failed > 0)
