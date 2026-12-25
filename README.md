# llm-proxy — Render gateway for Ollama on Kaggle

One fixed URL in front of the Ollama notebook. Your PC never changes.

```
Claude Code / OpenCode  ->  Render (fixed URL)  ->  ngrok  ->  Ollama (Kaggle GPU)
```

LiteLLM does the protocol translation:

- `/v1/chat/completions` (OpenAI format) for OpenCode.
- `/v1/messages` (Anthropic format) for Claude Code.
- Both are sent to Ollama as `/v1/chat/completions`.

The ngrok warning header is added by the proxy, so a free ngrok domain works.

## Files

| File | Role |
|---|---|
| `config.yaml` | LiteLLM routes and settings |
| `Dockerfile` | Image for Render (dependencies installed with uv) |
| `.dockerignore` | Keeps local/secret files out of the Docker build context |
| `requirements.txt` | Pinned `litellm[proxy]` |
| `render.yaml` | Optional Render blueprint |
| `.env.example` | Example local environment variables |
| `tests/fake_ollama.py` | Local fake Ollama (checks the ngrok header) |
| `tests/smoke_test.sh` | Local end-to-end smoke test (fake Ollama + proxy) |

## Deploy on Render

1. Push this folder to a GitHub repository.
2. Render dashboard: **New +** > **Web Service** > your repository.
3. Settings:
   - **Language / Runtime:** Docker (Render reads `Dockerfile`).
   - **Instance type:** Free.
   - **Health check path:** `/health/liveliness`.
4. Environment variables:

| Variable | Value |
|---|---|
| `OLLAMA_API_BASE` | `https://xxxx-xx.ngrok-free.app/v1` (note the `/v1`) |
| `OLLAMA_API_KEY` | `ollama` (Ollama ignores it, LiteLLM needs a value) |
| `LITELLM_MASTER_KEY` | a secret key you choose, e.g. `sk-` + random text |

5. Deploy. Check the URL in a browser: `https://<your-service>.onrender.com/health/liveliness` must return `"I'm alive!"`.

`render.yaml` also works: **New +** > **Blueprint**. It creates `LITELLM_MASTER_KEY` for you.

## Claude Code

PowerShell:

```powershell
$env:ANTHROPIC_BASE_URL = "https://<your-service>.onrender.com"
$env:ANTHROPIC_AUTH_TOKEN = "<LITELLM_MASTER_KEY>"   # or ANTHROPIC_API_KEY
$env:ANTHROPIC_MODEL = "qwen3:8b"
$env:CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY = "1"

claude
```

Notes:

- `ANTHROPIC_MODEL` is required: without it, Claude Code sends `claude-*` names and Ollama has no such model.
- Use the exact model name available on Kaggle (`ollama list`).
- `/status` must show your Render URL as base URL.
- If your Claude Code version expects `ANTHROPIC_API_KEY` instead of `ANTHROPIC_AUTH_TOKEN`, set that variable to the same `LITELLM_MASTER_KEY`.

## OpenCode

`~/.config/opencode/opencode.json`:

```json
{
  "$schema": "https://opencode.ai/config.json",
  "provider": {
    "render-ollama": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "Render + Kaggle Ollama",
      "options": {
        "baseURL": "https://<your-service>.onrender.com/v1",
        "apiKey": "<LITELLM_MASTER_KEY>"
      },
      "models": {
        "qwen3:8b": { "name": "qwen3:8b" }
      }
    }
  },
  "model": "render-ollama/qwen3:8b"
}
```

`opencode` then `/models` shows `qwen3:8b` under `Render + Kaggle Ollama`.

## Each new Kaggle session

1. Start the notebook, start Ollama and ngrok.
2. Render > your service > **Environment** > update `OLLAMA_API_BASE`.
3. Save. Render restarts in about 1 minute. Your PC keeps the same config.

Use a reserved ngrok domain (free with an ngrok account): the URL stays the same and you skip step 2.

## Troubleshooting

- `401 Authentication Error`: the client key does not match `LITELLM_MASTER_KEY`.
- `404` or model not found: the model name sent by the client is not installed on Kaggle. Check with `ollama list` on the notebook and use that exact name.
- `403` / ngrok warning page: `OLLAMA_API_BASE` is missing `/v1`, or the upstream is not the expected ngrok endpoint.
- First request is very slow: Render Free cold start (about 50 s). Retry after the service wakes up.
- Service restarts with OOM: Render Free 512 MB can be tight for LiteLLM; move to a paid instance.
- Claude Code still uses a `claude-*` model: `ANTHROPIC_MODEL` is not set in the current shell/session.

## Limits

- Render Free sleeps after 15 minutes without traffic. The next request waits about 50 s. `request_timeout` is 600 s, so it does not fail, but the first answer is slow.
- Render Free has 512 MB RAM. LiteLLM uses about 250 MB at start. If the service restarts with "out of memory", move to a paid instance.
- Tool calling quality depends on the model on Kaggle. `qwen3:8b` is small: agent loops work, but expect mistakes.
- The URL is public. Keep `LITELLM_MASTER_KEY` secret; a wrong key gets `401`.

## Local test

```bash
uv venv --python 3.12 .venv
uv pip install --python .venv/bin/python -r requirements.txt

# Terminal 1: fake Ollama on port 8001
.venv/bin/python tests/fake_ollama.py 8001

# Terminal 2: proxy on port 4000
OLLAMA_API_BASE=http://127.0.0.1:8001/v1 OLLAMA_API_KEY=ollama \
LITELLM_MASTER_KEY=sk-test .venv/bin/litellm --config config.yaml --port 4000

# Terminal 3: Anthropic-style endpoint (Claude Code path)
curl -s http://127.0.0.1:4000/v1/messages \
  -H "x-api-key: sk-test" -H "content-type: application/json" \
  -d '{"model":"qwen3:8b","max_tokens":20,"messages":[{"role":"user","content":"hi"}]}'

# Terminal 3: OpenAI-style endpoint (OpenCode path)
curl -s http://127.0.0.1:4000/v1/chat/completions \
  -H "Authorization: Bearer sk-test" -H "content-type: application/json" \
  -d '{"model":"qwen3:8b","messages":[{"role":"user","content":"hi"}],"stream":false}'
```

Quick automated check (after deps are installed in `.venv`):

```bash
./tests/smoke_test.sh
```

## Why LiteLLM and not a plain 20-line relay

Claude Code speaks the Anthropic Messages API (`/v1/messages`). Ollama does not. A plain relay returns 404. LiteLLM translates the request and the streaming events.
