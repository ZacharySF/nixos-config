"""omp-mode: lets omp work without slowing down the desktop.

  omp-mode         show the mode and who waits
  omp-mode work    you are at the computer: tests yield to everything else and start one by one
  omp-mode sleep   you are away: tests get the whole machine
  omp-mode serve   the service behind it (home/omp.nix)

Everything a chat starts (tests, builds, browsers) is moved out of the chat into
omp-jobs.slice, so it can be held back without holding back the chat. The limits of
work mode are the normal ones, in home/omp.nix; sleep mode lays drop-ins over them in
the runtime directory, so a reboot always ends it.
"""
import argparse
import json
import os
import selectors
import shutil
import socket
import subprocess
import sys
import time
from collections import deque
from pathlib import Path

RUNTIME = Path(os.environ["XDG_RUNTIME_DIR"])
HERE = Path(os.environ.get("OMP_MODE_DIR", RUNTIME / "omp-mode"))
CHATS = os.environ.get("OMP_MODE_SLICE", "omp.slice")
JOBS = CHATS.removesuffix(".slice") + "-jobs.slice"
MANAGER = Path(f"/sys/fs/cgroup/user.slice/user-{os.getuid()}.slice/user@{os.getuid()}.service")

TICK = 0.25  # how long a new test may run on the desktop's cores
WINDOW = 2.0  # seconds over which CPU use is measured
# The next test waits while the running ones use this much of the cores they may use, or
# of the RAM they may keep, or stall this much of the time (%) because RAM is short.
BUSY = {"work": 0.5, "sleep": 0.75}
BUSY_RAM = 0.6
BUSY_STALLS = 15.0


def cpus(path):
    ranges = (part.partition("-") for part in Path(path).read_text().strip().split(","))
    return {cpu for first, _, last in ranges for cpu in range(int(first), int(last or first) + 1)}


CORES = {"work": cpus("/sys/devices/cpu_atom/cpus"), "sleep": cpus("/sys/devices/system/cpu/online")}


def pids(group):
    try:
        return [int(pid) for pid in (group / "cgroup.procs").read_text().split()]
    except OSError:  # it ended
        return []


def number(path, key=None):
    """The number in a cgroup file, or behind a key in it; 0 if the group is gone."""
    try:
        words = path.read_text().split()
        return float(words[words.index(key) + 1] if key else words[0])
    except (OSError, ValueError):
        return 0.0


class Jobs:
    """What the chats started."""

    def __init__(self, sleep_limits):
        self.sleep_limits = sleep_limits
        self.group = MANAGER / CHATS / JOBS
        self.fresh = set()  # seen in a chat's group once; moved when seen again
        self.unsettled = {}  # job group -> ticks left to pin what it forked meanwhile
        self.samples = deque()
        self.pin_all()

    @property
    def mode(self):
        return "sleep" if self.override(JOBS).exists() else "work"

    @staticmethod
    def override(unit):
        return RUNTIME / "systemd/user" / f"{unit}.d" / "90-sleep.conf"

    def switch(self, mode):
        for limits in self.sleep_limits.glob("*.conf"):
            override = self.override(limits.stem)
            if mode == "sleep":
                override.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(limits, override)
            else:
                override.unlink(missing_ok=True)
        subprocess.run(["systemctl", "--user", "daemon-reload"], check=True)
        self.pin_all()

    def pin(self, processes):
        for pid in processes:
            try:
                for thread in os.listdir(f"/proc/{pid}/task"):
                    os.sched_setaffinity(int(thread), CORES[self.mode])
            except OSError:  # it ended
                pass

    def pin_all(self):
        # Again for what was forked by a process the first pass had not reached yet.
        for _ in range(2):
            for group, _, _ in os.walk(self.group):
                self.pin(pids(Path(group)))

    def sweep(self):
        """Moves what the chats started since the last sweep."""
        for group in list(self.unsettled):
            self.pin(pids(group))
            self.unsettled[group] -= 1
            if not self.unsettled[group]:
                del self.unsettled[group]

        seen = set()
        for chat in (MANAGER / CHATS).glob("omp-*.scope"):
            launcher = chat.name.split("-")[1]  # systemd-run, until it becomes omp
            parents = {}
            for pid in pids(chat):
                if str(pid) == launcher:
                    continue
                try:
                    if os.path.basename(os.readlink(f"/proc/{pid}/exe")) in ("omp", ".omp-wrapped"):
                        continue
                except PermissionError:  # a browser's sandbox
                    pass
                except OSError:  # it ended
                    continue
                parents[pid] = number(Path(f"/proc/{pid}/status"), "PPid:")
            self.pin(parents.keys() - self.fresh)
            seen |= parents.keys()

            # Most commands are over by the next sweep and not worth a group.
            families = {}
            for pid in parents.keys() & self.fresh:
                root = pid
                while parents[root] in parents:
                    root = int(parents[root])
                families.setdefault(root, []).append(pid)
            for root, family in families.items():
                self.move(root, family)
        self.fresh = seen

    def move(self, root, family):
        unit = f"{JOBS.removesuffix('s.slice')}-{root}-{time.time_ns()}.scope"
        # The description ends up in the journal, so it does not name the command.
        moved = subprocess.run(
            ["busctl", "--user", "--quiet", "call", "org.freedesktop.systemd1", "/org/freedesktop/systemd1",
             "org.freedesktop.systemd1.Manager", "StartTransientUnit", "ssa(sv)a(sa(sv))", unit, "fail",
             "4", "Slice", "s", JOBS, "Description", "s", "omp job",
             "CollectMode", "s", "inactive-or-failed", "PIDs", "au", str(len(family)), *map(str, family), "0"],
            capture_output=True)
        if moved.returncode == 0:  # otherwise one of them just ended; the next sweep retries
            self.unsettled[self.group / unit] = 4

    def measure(self):
        """CPU cores in use over the last WINDOW, Nix builds for a chat included."""
        used = number(self.group / "cpu.stat", "usage_usec")
        if CHATS == "omp.slice":
            used += sum(number(stat, "usage_usec") for stat in Path("/sys/fs/cgroup").glob("*.slice/nix-daemon.service/cpu.stat"))
        now = time.monotonic()
        self.samples.append((now, used))
        while len(self.samples) > 2 and now - self.samples[1][0] >= WINDOW:
            self.samples.popleft()
        since, before = self.samples[0]
        return max(0.0, (used - before) / 1e6 / (now - since)) if now > since else 0.0

    def ram(self):
        return sum(number(self.group / "memory.stat", kind) for kind in ("anon", "shmem"))

    def busy(self, share):
        limit = number(self.group / "memory.high")  # 0 also when there is none
        stalls = 0.0
        try:
            stalls = float((self.group / "memory.pressure").read_text().split()[1].removeprefix("avg10="))
        except OSError:
            pass
        return (
            self.measure() >= (share or BUSY[self.mode]) * len(CORES[self.mode])
            or (limit and self.ram() >= BUSY_RAM * limit)
            or stalls >= BUSY_STALLS
        )


class Client:
    def __init__(self, connection):
        self.connection = connection
        self.received = b""
        self.asked = None  # {"what", "where"} once it wants to run something
        self.since = time.monotonic()

    def send(self, message):
        try:
            self.connection.sendall(json.dumps(message).encode() + b"\n")
        except OSError:  # it left; the selector reports that too
            pass


class Service:
    def __init__(self, arguments):
        self.settle, self.max_wait, self.share = arguments.settle, arguments.max_wait, arguments.busy
        self.jobs = Jobs(arguments.sleep_limits)
        self.waiting = deque()
        self.latest, self.latest_since = None, 0.0  # the test started last, while it runs
        self.shown = None

        HERE.mkdir(mode=0o700, exist_ok=True)
        (HERE / "sock").unlink(missing_ok=True)
        self.selector = selectors.DefaultSelector()
        listener = socket.socket(socket.AF_UNIX)
        listener.bind(str(HERE / "sock"))
        listener.listen(64)
        self.selector.register(listener, selectors.EVENT_READ)

    def run(self):
        tick = 0.0
        while True:
            for key, _ in self.selector.select(max(0.0, tick - time.monotonic())):
                if key.data is None:
                    connection, _ = key.fileobj.accept()
                    connection.settimeout(1)
                    self.selector.register(connection, selectors.EVENT_READ, Client(connection))
                else:
                    self.receive(key.data)
            if time.monotonic() >= tick:
                self.jobs.sweep()
                self.jobs.measure()
                tick = time.monotonic() + TICK
            self.start_next()
            self.show()

    def receive(self, client):
        try:
            data = client.connection.recv(65536)
        except OSError:
            data = b""
        if not data:
            self.leave(client)
            return
        client.received += data
        while b"\n" in client.received:
            line, client.received = client.received.split(b"\n", 1)
            request = json.loads(line)
            if request["do"] == "run":
                client.asked = {"what": request["what"], "where": request["where"]}
                client.since = time.monotonic()
                self.waiting.append(client)
                self.start_next()
                if client in self.waiting:
                    client.send({"ahead": len(self.waiting) - 1})
            else:
                if request["do"] == "mode":
                    self.jobs.switch(request["mode"])
                client.send(self.status())

    def leave(self, client):
        self.selector.unregister(client.connection)
        client.connection.close()
        if client in self.waiting:
            self.waiting.remove(client)
        if client is self.latest:
            self.latest = None

    def start_next(self):
        while self.waiting:
            now = time.monotonic()
            # What a test needs only shows after a moment.
            if self.latest and now - self.latest_since < self.settle:
                return
            client = self.waiting[0]
            if now - client.since < self.max_wait and self.jobs.busy(self.share):
                return
            self.waiting.popleft()
            self.latest, self.latest_since = client, now
            client.send({"go": True})
            for ahead, other in enumerate(self.waiting):
                other.send({"ahead": ahead})

    def status(self):
        now = time.monotonic()
        return {
            "mode": self.jobs.mode,
            "cores": round(self.jobs.measure(), 1),
            "ram": round(self.jobs.ram() / 2**30, 1),
            "waiting": [client.asked | {"seconds": round(now - client.since)} for client in self.waiting],
        }

    def show(self):
        """Tells the bar, which watches the file."""
        shown = {"mode": self.jobs.mode, "waiting": [client.asked for client in self.waiting]}
        if shown != self.shown:
            self.shown = shown
            draft = HERE / "status.json.new"
            draft.write_text(json.dumps(shown))
            draft.replace(HERE / "status.json")


def ask(request):
    with socket.socket(socket.AF_UNIX) as connection:
        try:
            connection.connect(str(HERE / "sock"))
        except OSError:
            sys.exit("omp-mode is not running. Start it with: systemctl --user start omp-mode")
        connection.sendall(json.dumps(request).encode() + b"\n")
        return json.loads(connection.makefile().readline())


def main():
    parser = argparse.ArgumentParser(prog="omp-mode", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("do", nargs="?", choices=["work", "sleep", "serve"], help=argparse.SUPPRESS)
    parser.add_argument("--sleep-limits", type=Path, help="directory with a UNIT.conf for each unit sleep mode changes")
    parser.add_argument("--settle", type=float, default=5, help="seconds before a test beside a new one")
    parser.add_argument("--max-wait", type=float, default=600, help="seconds after which a test starts anyway")
    parser.add_argument("--busy", type=float, help="share of their cores in use from which the next test waits")
    arguments = parser.parse_args()
    if arguments.do == "serve":
        Service(arguments).run()

    status = ask({"do": "mode", "mode": arguments.do} if arguments.do else {"do": "status"})
    print({
        "work": "work mode: the desktop goes first, tests get the small cores",
        "sleep": "sleep mode: tests get the whole machine",
    }[status["mode"]])
    print(f"tests use {status['cores']} cores and {status['ram']} GB of RAM")
    for job in status["waiting"]:
        print(f"waiting {job['seconds'] // 60}:{job['seconds'] % 60:02}  {job['what']} in {job['where']}")


if __name__ == "__main__":
    main()
