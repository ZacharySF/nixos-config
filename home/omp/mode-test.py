# omp-mode must keep what omp starts away from the desktop in work mode, hand it
# the machine in sleep mode, and start heavy commands one after another. Runs the
# real service on slices of its own. It needs your systemd user manager, so it is
# not a flake check:
#
#   python3 home/omp/mode-test.py
import json
import os
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).parent
SLICE = "ompmodetest.slice"
JOBS = "ompmodetest-jobs.slice"
DESKTOP = "ompmodetest-desktop.slice"
MANAGER = Path(f"/sys/fs/cgroup/user.slice/user-{os.getuid()}.slice/user@{os.getuid()}.service")
DROP_INS = Path(os.environ["XDG_RUNTIME_DIR"]) / "systemd/user"

work = Path(tempfile.mkdtemp())
failed = 0
children = []


def check(what, ok, got=""):
    global failed
    print(("ok   " if ok else "FAIL ") + what + ("" if ok else f": {got}"), flush=True)
    failed += not ok


def until(condition, seconds=10.0):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if value := condition():
            return value
        time.sleep(0.05)
    return condition()


def cgroup(pid):
    return Path(f"/proc/{pid}/cgroup").read_text().strip().split("::")[1]


def cores(pid):
    return os.sched_getaffinity(pid)


def cpus(name):
    first, _, last = Path(name).read_text().strip().partition("-")
    return set(range(int(first), int(last or first) + 1))


def chat(script):
    """A stand-in for an omp session: a shell called omp, started like the launcher does."""
    process = subprocess.Popen(
        ["systemd-run", "--user", "--scope", f"--slice={SLICE}", "--quiet", "--collect", "--expand-environment=no",
         f"--unit=omp-{os.getpid()}-{len(children)}{time.time_ns()}", "--", str(work / "omp"), "-c", script],
        # Run by an omp chat, this test is itself kept on the small cores.
        preexec_fn=lambda: os.sched_setaffinity(0, every), stdout=subprocess.PIPE, text=True)
    children.append(process)
    return process


def pids(process, count):
    return [int(process.stdout.readline()) for _ in range(count)]


class Request:
    """What the omp extension does before it runs a heavy command."""

    def __init__(self, what):
        self.socket = socket.socket(socket.AF_UNIX)
        self.socket.connect(str(work / "run/sock"))
        self.socket.sendall(json.dumps({"do": "run", "what": what, "where": "here"}).encode() + b"\n")
        self.lines = self.socket.makefile()
        self.asked = time.monotonic()

    def go(self, seconds):
        """Seconds until it may start, None if it has to wait longer than that."""
        end = time.monotonic() + seconds
        while (left := end - time.monotonic()) > 0:
            self.socket.settimeout(left)
            try:
                if json.loads(self.lines.readline()).get("go"):
                    return time.monotonic() - self.asked
            except (TimeoutError, OSError):
                break
        # A timed-out file object cannot be read again.
        self.lines = self.socket.makefile()
        return None

    def done(self):
        self.lines.close()
        self.socket.close()


def mode(*args):
    return subprocess.run([sys.executable, HERE / "mode.py", *args], env=env, capture_output=True, text=True)


def protected():
    return subprocess.run(["systemctl", "--user", "show", "-P", "MemoryLow", DESKTOP], capture_output=True, text=True).stdout.strip()


def cleanup():
    for unit in (SLICE, JOBS, DESKTOP):
        shutil.rmtree(DROP_INS / f"{unit}.d", ignore_errors=True)
    service.send_signal(signal.SIGTERM)
    service.wait()
    subprocess.run(["systemctl", "--user", "stop", SLICE, JOBS], capture_output=True)
    subprocess.run(["systemctl", "--user", "daemon-reload"])
    shutil.rmtree(work)


small, every = cpus("/sys/devices/cpu_atom/cpus"), cpus("/sys/devices/system/cpu/online")
shutil.copy(shutil.which("bash"), work / "omp")
limits = work / "sleep"
limits.mkdir()
(limits / f"{SLICE}.conf").write_text("[Slice]\nCPUWeight=100\n")
(limits / f"{JOBS}.conf").write_text("[Slice]\nCPUWeight=100\nMemoryHigh=3G\n")
(limits / f"{DESKTOP}.conf").write_text("[Slice]\nMemoryLow=0\n")
(DROP_INS / f"{DESKTOP}.d").mkdir(parents=True, exist_ok=True)
(DROP_INS / f"{DESKTOP}.d/10-limits.conf").write_text("[Slice]\nMemoryLow=1G\n")
for unit in (SLICE, JOBS):
    (DROP_INS / f"{unit}.d").mkdir(parents=True, exist_ok=True)
    (DROP_INS / f"{unit}.d/10-limits.conf").write_text("[Slice]\nCPUWeight=idle\nMemoryHigh=2G\n")
subprocess.run(["systemctl", "--user", "daemon-reload"], check=True)

env = os.environ | {"OMP_MODE_SLICE": SLICE, "OMP_MODE_DIR": str(work / "run")}
service = subprocess.Popen(
    [sys.executable, HERE / "mode.py", "serve", "--sleep-limits", limits, "--settle", "1", "--max-wait", "6", "--busy", "0.02"], env=env)

try:
    until(lambda: (work / "run/sock").exists())
    check("it starts in work mode", mode().stdout.startswith("work"), mode())

    # A chat with a test that starts a program of its own a little later.
    session = chat("echo $$; bash -c 'echo $$; sleep 1.5; sleep 60 & echo $!; wait' & wait")
    omp, test = pids(session, 2)
    until(lambda: JOBS in cgroup(test))
    check("a test leaves the chat's group", f"{JOBS}/" in cgroup(test), cgroup(test))
    check("the chat stays in its own", JOBS not in cgroup(omp), cgroup(omp))
    check("in work mode a test only gets the small cores", cores(test) == small, cores(test))
    check("the chat keeps every core", cores(omp) == every, cores(omp))
    [later] = pids(session, 1)
    check("so does what the test starts later", JOBS in cgroup(later) and cores(later) == small, (cgroup(later), cores(later)))
    group = MANAGER / SLICE / JOBS
    check("the desktop always goes first", (MANAGER / SLICE / "cpu.idle").read_text() == "1\n")
    check("and keeps its RAM", protected() == str(1 << 30), protected())

    mode("sleep")
    check("sleep mode is on", mode().stdout.startswith("sleep"), mode())
    check("in sleep mode a running test gets every core", cores(test) == cores(later) == every, cores(test))
    check("and competes like any program", (group / "cpu.idle").read_text() == "0\n")
    check("and gets more memory", int((group / "memory.high").read_text()) == 3 << 30, (group / "memory.high").read_text())
    check("also what the desktop had reserved", protected() == "0", protected())
    asleep = pids(chat("bash -c 'echo $$; sleep 60' & wait"), 1)[0]
    until(lambda: JOBS in cgroup(asleep))
    check("a new test does too", JOBS in cgroup(asleep) and cores(asleep) == every, (cgroup(asleep), cores(asleep)))

    mode("work")
    check("work mode takes the big cores back", cores(test) == cores(asleep) == small, cores(test))
    check("and the memory", int((group / "memory.high").read_text()) == 2 << 30, (group / "memory.high").read_text())
    check("and goes last again", (group / "cpu.idle").read_text() == "1\n")
    check("and the desktop has its RAM back", protected() == str(1 << 30), protected())

    first = Request("first")
    waited = first.go(2)
    check("with nothing running a test starts at once", waited is not None and waited < 0.5, waited)
    busy = chat("for i in 1 2 3 4; do bash -c 'while :; do :; done' & echo $!; done; wait")
    hogs = pids(busy, 4)
    until(lambda: all(JOBS in cgroup(pid) for pid in hogs))
    time.sleep(2)
    second, gone, third = Request("second"), Request("gone"), Request("third")
    check("while a test keeps the small cores busy the next one waits", second.go(1.5) is None)
    status = json.loads((work / "run/status.json").read_text())
    check("the bar can show who waits", [job["what"] for job in status["waiting"]] == ["second", "gone", "third"], status)
    check("so does omp-mode", "second" in mode().stdout, mode())
    gone.done()
    for pid in hogs:
        os.kill(pid, signal.SIGKILL)
    first.done()
    waited = second.go(4)
    check("it starts once the first is done", waited is not None, waited)
    check("the one after it gives it a moment to show what it needs", third.go(0.5) is None)
    waited = third.go(4)
    check("and starts beside a test that needs little; one that gave up is skipped", waited is not None, waited)
    second.done()
    third.done()

    hogs = pids(chat("for i in 1 2 3 4; do bash -c 'while :; do :; done' & echo $!; done; wait"), 4)
    until(lambda: all(JOBS in cgroup(pid) for pid in hogs))
    time.sleep(2)
    stuck = Request("stuck")
    waited = stuck.go(10)
    check("nothing waits forever", waited is not None and 5 < waited < 8, waited)
finally:
    cleanup()

sys.exit(failed > 0)
