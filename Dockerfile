FROM python:3.12-slim

# uv handles the install; it is much faster than pip on Render.
COPY --from=ghcr.io/astral-sh/uv:latest /uv /usr/local/bin/uv

ENV UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy \
    UV_NO_DEV=true \
    UV_NO_INSTALL_PROJECT=true \
    VIRTUAL_ENV=/app/.venv \
    PATH="/app/.venv/bin:${PATH}"

WORKDIR /app

COPY pyproject.toml uv.lock ./
RUN uv sync --locked --no-dev --no-install-project

COPY config.yaml .

ENV PORT=4000
EXPOSE 4000

# exec gives PID 1 to litellm so Render shutdown signals are handled cleanly.
CMD ["sh", "-c", "exec litellm --config /app/config.yaml --host 0.0.0.0 --port ${PORT}"]
