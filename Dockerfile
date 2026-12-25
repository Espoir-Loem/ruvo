FROM python:3.12-slim

# uv handles the install; it is much faster than pip on Render.
COPY --from=ghcr.io/astral-sh/uv:latest /uv /usr/local/bin/uv

WORKDIR /app

COPY requirements.txt .
RUN uv pip install --system --no-cache -r requirements.txt

COPY config.yaml .

ENV PORT=4000
EXPOSE 4000

# exec gives PID 1 to litellm so Render shutdown signals are handled cleanly.
CMD ["sh", "-c", "exec litellm --config /app/config.yaml --host 0.0.0.0 --port ${PORT}"]
