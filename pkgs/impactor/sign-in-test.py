# Signs in with the packaged `plumesign` against a stand-in for Apple that refuses what
# Apple refuses, so a broken sign-in shows up without an account or the network.
#
#   python sign-in-test.py path/to/plumesign    (needs trustme)
import json
import os
import plistlib
import re
import ssl
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import trustme

# The answers of mac-ani.jkcoxson.com, the server that lends Impactor a Mac to sign in as.
REPORTED_MAC = {
    "client_info": "<Mac15,7> <macOS;27.0;26A5378j> <com.apple.AuthKit/1 (com.apple.akd/1.0)>",
    "user_agent": "akd/1.0 CFNetwork/808.1.4",
}
ONE_TIME_HEADERS = {
    "result": "Headers",
    "X-Apple-I-MD-M": "machine",
    "X-Apple-I-MD": "password",
    "X-Apple-I-MD-RINFO": "routing",
}
UNKNOWN_ACCOUNT = -20970  # Apple had no objection until it looked the account up.
MACHINE_REFUSED = -29004  # "possible environment mismatch"


class Internet(BaseHTTPRequestHandler):
    """An HTTPS proxy that answers for every host itself."""

    protocol_version = "HTTP/1.1"

    def do_CONNECT(self):
        self.send_response(200)
        self.end_headers()
        self.connection = tls.wrap_socket(self.connection, server_side=True)
        self.rfile = self.connection.makefile("rb")
        self.wfile = self.connection.makefile("wb", buffering=0)

    def do_GET(self):
        self.server.requested.append(self.path)
        if self.path == "/v3/client_info":
            self.reply(200, json.dumps(REPORTED_MAC).encode())
        else:
            self.reply(404, b"")

    def do_POST(self):
        self.server.requested.append(self.path)
        self.rfile.read(int(self.headers["Content-Length"]))
        if self.path == "/v3/get_headers":
            self.reply(200, json.dumps(ONE_TIME_HEADERS).encode())
        else:
            self.sign_in(self.headers["X-MMe-Client-Info"])

    def sign_in(self, claimed_mac):
        model, system = re.match(r"<(.+?)> <(.+?);", claimed_mac).groups()
        if system != "Mac OS X":
            return self.reply(503, b"<html>")
        # Apple refuses some machines whatever they claim, but more of those that
        # claim another model than the server's.
        accepted = self.server.accepts_machine and model == "Mac15,7"
        code = UNKNOWN_ACCOUNT if accepted else MACHINE_REFUSED
        status = {"Response": {"Status": {"ec": code, "em": "refused"}}}
        self.reply(200, plistlib.dumps(status))

    def reply(self, status, body):
        self.send_response(status)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


tls = ssl.create_default_context(ssl.Purpose.CLIENT_AUTH)
authority = trustme.CA()
authority.issue_cert("gsa.apple.com", "mac-ani.jkcoxson.com").configure_cert(tls)


def sign_in(accepts_machine):
    """Returns what plumesign said and the paths it requested."""
    internet = ThreadingHTTPServer(("127.0.0.1", 0), Internet)
    internet.accepts_machine = accepts_machine
    internet.requested = []
    threading.Thread(target=internet.serve_forever, daemon=True).start()
    with tempfile.TemporaryDirectory() as home:
        # A machine that is registered already.
        state = Path(home, "PlumeImpactor", "state.plist")
        state.parent.mkdir()
        state.write_bytes(plistlib.dumps({"keychain_identifier": bytes(16), "adi_pb": b"0"}))
        roots = Path(home, "roots.pem")
        authority.cert_pem.write_to_path(roots)
        login = subprocess.run(
            [sys.argv[1], "account", "login", "-u", "nobody@example.invalid", "-p", "wrong"],
            env=os.environ
            | {
                "XDG_CONFIG_HOME": home,
                "SSL_CERT_FILE": str(roots),
                "HTTPS_PROXY": f"http://127.0.0.1:{internet.server_port}",
                "RUST_LOG": "error",
            },
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=60,
        )
    internet.shutdown()
    return login.stderr.strip(), internet.requested


failed = False


def check(passed, what, detail):
    global failed
    print("PASS:" if passed else "FAIL:", what, "" if passed else f"({detail})")
    failed |= not passed


said, _ = sign_in(accepts_machine=True)
check(str(UNKNOWN_ACCOUNT) in said, "Apple accepts the Mac it claims to be", said)

# Registering a machine starts with this lookup. The rest needs a websocket to the
# real server, so the stand-in ends it there.
_, requested = sign_in(accepts_machine=False)
check(
    "/grandslam/GsService2/lookup" in requested,
    "a machine Apple refuses is replaced by a new one",
    f"requested only {requested}",
)
sys.exit(failed)
