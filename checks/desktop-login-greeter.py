"""A login screen for the VM test. It speaks greetd's protocol and logs in when the test says so.

/run/ctl/login holds "<password> <hold>"; hold is none, accepted or scheduled.
/run/ctl/state says how far it is: waiting, refused, accepted or scheduled.
"""

import json
import os
import socket
import struct
import sys
import time

owner, session = sys.argv[1:3]
greetd = socket.socket(socket.AF_UNIX)
greetd.connect(os.environ["GREETD_SOCK"])


def ask(**request):
    body = json.dumps(request).encode()
    greetd.sendall(struct.pack("=I", len(body)) + body)
    size = struct.unpack("=I", greetd.recv(4, socket.MSG_WAITALL))[0]
    return json.loads(greetd.recv(size, socket.MSG_WAITALL))


def state(name):
    with open("/run/ctl/state.new", "w") as out:
        out.write(f"{name} {os.getpid()}\n")
    os.rename("/run/ctl/state.new", "/run/ctl/state")


def hold(here, wanted):
    state(here)
    while here == wanted and not os.path.exists("/run/ctl/go"):
        time.sleep(0.05)


state("waiting")
while True:
    try:
        with open("/run/ctl/login") as order:
            password, wanted = order.read().split()
        os.unlink("/run/ctl/login")
    except (FileNotFoundError, ValueError):
        time.sleep(0.05)
        continue
    answer = ask(type="create_session", username=owner)
    while answer["type"] == "auth_message":
        secret = answer["auth_message_type"] == "secret"
        answer = ask(
            type="post_auth_message_response", response=password if secret else None
        )
    if answer["type"] != "success":
        ask(type="cancel_session")
        state("refused")
        continue
    hold("accepted", wanted)
    ask(type="start_session", cmd=[f"{session} desk"], env=[])
    hold("scheduled", wanted)
    sys.exit(0)
