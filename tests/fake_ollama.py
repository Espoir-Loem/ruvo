"""Fake Ollama OpenAI endpoint for a local test of the proxy.

It returns 403 without the `ngrok-skip-browser-warning` header, like a free
ngrok domain. Run: python3 tests/fake_ollama.py 8001
"""

from __future__ import annotations

import json
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class Handler(BaseHTTPRequestHandler):
    server_version = "FakeOllama/1.0"

    def log_message(self, *args):
        # Keep test output quiet.
        return

    def _send_json(self, status: int, payload: dict) -> None:
        data = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):  # noqa: N802 (stdlib naming)
        if self.path in {"/health", "/v1/models"}:
            self._send_json(
                200,
                {
                    "object": "list",
                    "data": [{"id": "qwen3:8b", "object": "model"}],
                },
            )
            return
        self._send_json(404, {"error": "not found", "path": self.path})

    def do_POST(self):  # noqa: N802 (stdlib naming)
        if self.path != "/v1/chat/completions":
            self._send_json(404, {"error": "not found", "path": self.path})
            return

        if self.headers.get("ngrok-skip-browser-warning") is None:
            self.send_response(403)
            self.send_header("content-type", "text/plain; charset=utf-8")
            body = b"ngrok: add the ngrok-skip-browser-warning header"
            self.send_header("content-length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return

        length = int(self.headers.get("content-length", "0"))
        try:
            raw = self.rfile.read(length) if length else b"{}"
            body = json.loads(raw.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError) as exc:
            self._send_json(400, {"error": "invalid json", "detail": str(exc)})
            return

        model = body.get("model") or "unknown"
        messages = body.get("messages")
        if not isinstance(messages, list):
            self._send_json(400, {"error": "messages must be a list"})
            return

        last_user = ""
        for message in reversed(messages):
            if isinstance(message, dict) and message.get("role") == "user":
                content = message.get("content", "")
                last_user = content if isinstance(content, str) else str(content)
                break
        text = f"hello from {model}: {last_user}".strip()

        if body.get("stream"):
            self.send_response(200)
            self.send_header("content-type", "text/event-stream")
            self.send_header("cache-control", "no-cache")
            self.end_headers()
            for word in text.split(" "):
                chunk = {
                    "id": "chatcmpl-fake-1",
                    "object": "chat.completion.chunk",
                    "created": 0,
                    "model": model,
                    "choices": [
                        {
                            "index": 0,
                            "delta": {"content": word + " "},
                            "finish_reason": None,
                        }
                    ],
                }
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode("utf-8"))
                self.wfile.flush()
            done = {
                "id": "chatcmpl-fake-1",
                "object": "chat.completion.chunk",
                "created": 0,
                "model": model,
                "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}],
            }
            self.wfile.write(f"data: {json.dumps(done)}\n\n".encode("utf-8"))
            self.wfile.write(b"data: [DONE]\n\n")
            self.wfile.flush()
            return

        payload = {
            "id": "chatcmpl-fake-1",
            "object": "chat.completion",
            "created": 0,
            "model": model,
            "choices": [
                {
                    "index": 0,
                    "message": {"role": "assistant", "content": text},
                    "finish_reason": "stop",
                }
            ],
            "usage": {"prompt_tokens": 5, "completion_tokens": 4, "total_tokens": 9},
        }
        self._send_json(200, payload)


def main(argv: list[str]) -> int:
    port = int(argv[1]) if len(argv) > 1 else 8001
    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    print(f"fake ollama listening on http://127.0.0.1:{port}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
