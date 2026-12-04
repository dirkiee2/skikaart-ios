"""Loopback-only family fixture for an isolated simulator."""
import json
import time
from http.server import BaseHTTPRequestHandler, HTTPServer

CODE = "QA1-234"
state = {}
shares = []


def seed(name):
    shares.clear()
    ts = int(time.time() * 1000)
    spot = dict(lat=47.013, lon=10.291)
    user = dict(id="self", name=name, color="#4477AA")
    guest = dict(id="guest", name="Testgenoot", color="#882244", pos=dict(**spot, ts=ts))
    state.update(group=dict(code=CODE, name="Testfamilie"), you="self", members=[user, guest],
                 meet=dict(name="Testhut", time="13:00", by="guest", ts=ts, **spot),
                 plan=[dict(id="stop", label="Testlunch", kind="hut", by="guest", ts=ts, done=False, **spot)])
    return dict(code=CODE, member=user, token="fixture")


class Mock(BaseHTTPRequestHandler):
    def respond(self, obj, status=200):
        data = json.dumps(obj).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def serve(self):
        path = self.path
        method = self.command
        length = int(self.headers.get("Content-Length", 0))
        body = json.loads(self.rfile.read(length)) if length else {}
        if method == "GET" and path == "/audit/share-count":
            return self.respond({"count": len(shares)})
        if method == "POST" and path in ("/api/groups", f"/api/groups/{CODE}/members"):
            return self.respond(seed(body["memberName"]))
        prefix = f"/api/groups/{CODE}/"
        if not path.startswith(prefix):
            return self.respond({"error": "Onbekende groep"}, 404)
        op = path[len(prefix):]
        if method == "GET" and op == "state" and state:
            return self.respond(state)
        if method == "POST" and op == "leave":
            state.clear()
        elif method == "DELETE" and op == "meet":
            state["meet"] = None
        elif method == "PATCH" and op == "plan/stop":
            state["plan"][0]["done"] = body["done"]
        elif method == "DELETE" and op == "plan/stop":
            state["plan"] = []
        elif method == "GET" and op == "notifications":
            return self.respond({"events": []})
        elif method == "POST" and op == "share":
            shares.append(True)
        elif method == "POST" and op == "position":
            pass
        else:
            return self.respond({"error": "Onbekende fixtureactie"}, 404)
        self.respond({})

    do_GET = do_POST = do_DELETE = do_PATCH = serve


if __name__ == "__main__":
    HTTPServer(("127.0.0.1", 8765), Mock).serve_forever()
