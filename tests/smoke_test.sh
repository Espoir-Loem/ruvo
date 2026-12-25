#!/usr/bin/env bash
set -euo pipefail

# Local smoke test for llm-proxy.
# Usage: ./tests/smoke_test.sh
# Requires: python3, curl, uv (or an existing .venv with litellm installed).

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PORT_FAKE="${PORT_FAKE:-18001}"
PORT_PROXY="${PORT_PROXY:-14000}"
MASTER_KEY="${LITELLM_MASTER_KEY:-sk-test-local}"
VENV_DIR="$ROOT_DIR/.venv"

cleanup() {
  local status=$?
  if [[ -n "${PROXY_PID:-}" ]] && kill -0 "$PROXY_PID" 2>/dev/null; then
    kill "$PROXY_PID" 2>/dev/null || true
    wait "$PROXY_PID" 2>/dev/null || true
  fi
  if [[ -n "${FAKE_PID:-}" ]] && kill -0 "$FAKE_PID" 2>/dev/null; then
    kill "$FAKE_PID" 2>/dev/null || true
    wait "$FAKE_PID" 2>/dev/null || true
  fi
  exit "$status"
}
trap cleanup EXIT INT TERM

cd "$ROOT_DIR"

if [[ ! -x "$VENV_DIR/bin/litellm" ]]; then
  echo "Missing $VENV_DIR/bin/litellm. Install deps first (see README)." >&2
  exit 1
fi

"$VENV_DIR/bin/python" tests/fake_ollama.py "$PORT_FAKE" >/dev/null 2>&1 &
FAKE_PID=$!

OLLAMA_API_BASE="http://127.0.0.1:${PORT_FAKE}/v1" \
OLLAMA_API_KEY="ollama" \
LITELLM_MASTER_KEY="$MASTER_KEY" \
"$VENV_DIR/bin/litellm" --config config.yaml --host 127.0.0.1 --port "$PORT_PROXY" >/dev/null 2>&1 &
PROXY_PID=$!

# Wait for proxy readiness.
ready=0
for _ in $(seq 1 40); do
  if curl -fsS "http://127.0.0.1:${PORT_PROXY}/health/liveliness" >/dev/null 2>&1; then
    ready=1
    break
  fi
  sleep 1
done
if [[ "$ready" -ne 1 ]]; then
  echo "Proxy did not become ready" >&2
  exit 1
fi

echo "== health =="
curl -fsS "http://127.0.0.1:${PORT_PROXY}/health/liveliness"
echo

echo "== chat completions =="
curl -fsS "http://127.0.0.1:${PORT_PROXY}/v1/chat/completions" \
  -H "Authorization: Bearer ${MASTER_KEY}" \
  -H "content-type: application/json" \
  -d '{"model":"qwen3:8b","messages":[{"role":"user","content":"ping"}],"stream":false}' \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["choices"][0]["message"]["content"])'

echo "== anthropic messages =="
curl -fsS "http://127.0.0.1:${PORT_PROXY}/v1/messages" \
  -H "x-api-key: ${MASTER_KEY}" \
  -H "content-type: application/json" \
  -d '{"model":"qwen3:8b","max_tokens":32,"messages":[{"role":"user","content":"ping"}]}' \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["content"][0]["text"])'

echo "SMOKE_OK"
