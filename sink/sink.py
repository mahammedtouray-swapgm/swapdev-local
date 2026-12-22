"""Catch-all HTTP stand-in for outside services (SMS gateway, ANQA, CMS notifications).

Answers every request with a generic success and logs one line per call, so you can
see what the services *would* have sent:  docker compose logs -f sink
Request bodies are not logged (they can hold personal data); only method, path, size.
"""

import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

OK = json.dumps({"status": "success", "statusCode": 200, "message": "local sink"}).encode()


class Handler(BaseHTTPRequestHandler):
    def _handle(self):
        size = int(self.headers.get("Content-Length", 0) or 0)
        body = b""
        if size:
            body = self.rfile.read(size)
        print(f"{self.command} {self.path} ({size} bytes)", flush=True)
        if size:
            try:
                content = body.decode(errors="replace")
            except Exception:
                content = str(body)
            print(f"Body: {content}", flush=True)
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(OK)))
        self.end_headers()
        self.wfile.write(OK)

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = _handle

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    print("sink listening on :8080", flush=True)
    ThreadingHTTPServer(("0.0.0.0", 8080), Handler).serve_forever()
