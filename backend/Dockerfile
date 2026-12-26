# syntax=docker/dockerfile:1

# ---- base: Python runtime with a non-root user ----
FROM python:3.13-slim AS base
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy \
    UV_PROJECT_ENVIRONMENT=/opt/venv \
    PATH="/opt/venv/bin:$PATH"
RUN groupadd --system --gid 1000 app && useradd --system --uid 1000 --gid app --create-home app
WORKDIR /app

# ---- deps: install locked dependencies with uv ----
FROM base AS deps
COPY --from=ghcr.io/astral-sh/uv:0.14 /uv /usr/local/bin/uv
COPY pyproject.toml uv.lock ./
RUN --mount=type=cache,target=/root/.cache/uv uv sync --frozen --no-dev --no-install-project

# ---- dev: dev dependencies, source mounted by Compose ----
FROM deps AS dev
RUN --mount=type=cache,target=/root/.cache/uv uv sync --frozen --no-install-project
USER app
EXPOSE 8000
CMD ["python", "manage.py", "runserver", "0.0.0.0:8000"]

# ---- prod: only the venv and the code ----
FROM base AS prod
COPY --from=deps /opt/venv /opt/venv
COPY --chown=app:app . .
ENV DJANGO_SETTINGS_MODULE=config.settings.prod
RUN DJANGO_SECRET_KEY=temp \
    DATABASE_URL=postgres://temp:temp@postgres:5432/temp \
    python manage.py collectstatic --noinput
RUN ln -sf /bin/false /opt/venv/bin/celery
USER app
EXPOSE 8000
CMD ["gunicorn", "config.wsgi:application", "--bind", "0.0.0.0:8000", "--workers", "3", "--access-logfile", "-"]
