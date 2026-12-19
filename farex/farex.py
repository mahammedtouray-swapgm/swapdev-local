"""Local stand-in for the Farex (RecogX) face API, for development only.

The real host in config (farex.recogx.ai) no longer resolves, so this mock lets
dfs-kyc-management be exercised end to end. It keeps faces in memory.

Response shape matches AddFaceAttributeResponse:
    {"status": ..., "response_code": int, "response_message": {"id": str, "filename": number}}

Codes the service handles (taken from KycService):
    1013  face added            (POST /face/add)
    1008  no face found         (POST /face/add)
    1015  face matched          (POST /face/verify)
Codes invented by this mock (the service has no special handling for them):
    1001  missing or empty client key
    1014  face deleted          (POST /face/delete)
    1016  no match              (POST /face/verify)

Test triggers, sent as the "image" value:
    "noface"   -> /face/add returns 1008
    anything else is treated as a face; /face/verify matches on an identical image string.
"""

import itertools
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

FACES = {}  # reference_id -> image
_filenames = itertools.count(1)


def reply(code, status, ref_id=None, filename=None):
    return {
        "status": status,
        "response_code": code,
        "response_message": {"id": ref_id, "filename": filename},
    }


class Handler(BaseHTTPRequestHandler):
    def _send(self, body, http_status=200):
        data = json.dumps(body).encode()
        self.send_response(http_status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path.split("?")[0] == "/health":
            return self._send({"status": "UP", "faces": len(FACES)})
        self._send({"error": "not found"}, 404)

    def do_POST(self):
        path = self.path.split("?")[0]  # ApiClient appends ?language=...
        try:
            body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
        except json.JSONDecodeError:
            return self._send({"error": "invalid JSON"}, 400)

        msg = body.get("message") or {}
        key = ((msg.get("attributes") or {}).get("authentication") or {}).get("key")
        details = msg.get("details") or {}
        ref_id = details.get("reference_id")
        image = details.get("image")

        if not key:
            return self._send(reply(1001, "failed"))

        if path == "/face/add":
            if not image or image == "noface":
                return self._send(reply(1008, "failed", ref_id))
            FACES[str(ref_id)] = image
            return self._send(reply(1013, "success", str(ref_id), float(next(_filenames))))

        if path == "/face/verify":
            for stored_id, stored_image in FACES.items():
                if image and stored_image == image:
                    return self._send(reply(1015, "success", stored_id))
            return self._send(reply(1016, "failed"))

        if path == "/face/delete":
            FACES.pop(str(ref_id), None)
            return self._send(reply(1014, "success", ref_id))

        self._send({"error": "not found"}, 404)

    def log_message(self, fmt, *args):  # one short line per call, never the image
        print(f"{self.command} {self.path} -> {args[1] if len(args) > 1 else ''}", flush=True)


if __name__ == "__main__":
    print("farex-mock listening on :8080", flush=True)
    ThreadingHTTPServer(("0.0.0.0", 8080), Handler).serve_forever()
