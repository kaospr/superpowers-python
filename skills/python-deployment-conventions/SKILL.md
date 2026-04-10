---
name: python-deployment-conventions
description: Use when configuring Docker builds, production servers, health checks, logging, or deployment pipelines for Python applications
---

# Python Deployment Conventions

Using **python-deployment-conventions** to guide production deployment.

Multi-stage builds, non-root user, health endpoints, structured logging. Production is not development.

## Core Principles

1. **Multi-stage Docker builds** - Separate build and runtime stages for minimal images
2. **uv in Docker** - Fast installs, reproducible builds from lock file
3. **Non-root user** - Never run application processes as root
4. **Health endpoint** - `/health` that checks dependencies (DB, cache, queues)
5. **Right server for the job** - Gunicorn for sync (Flask/Django), Uvicorn for async (FastAPI)
6. **Env-based config** - All configuration from environment variables, never baked into images
7. **Structured JSON logging** - Machine-parseable logs in production, human-readable in dev
8. **Graceful shutdown** - Handle SIGTERM for clean connection draining
9. **.env.example committed** - Document every required variable, never commit actual secrets

## Multi-Stage Docker Build

```dockerfile
# WRONG - single stage, bloated image, root user
FROM python:3.12
WORKDIR /app
COPY requirements.txt .
RUN pip install -r requirements.txt
COPY . .
CMD ["python", "app.py"]
# Problems: build tools in prod, root user, no lock file, dev server
```

```dockerfile
# RIGHT - multi-stage with uv, non-root user
# --- Build stage ---
FROM python:3.12-slim AS builder

COPY --from=ghcr.io/astral-sh/uv:latest /uv /usr/local/bin/uv

WORKDIR /app

# Install dependencies first (cache layer)
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev --no-editable

# Copy application code
COPY src/ src/

# --- Runtime stage ---
FROM python:3.12-slim AS runtime

# Non-root user
RUN groupadd --gid 1000 appuser && \
    useradd --uid 1000 --gid 1000 --create-home appuser

WORKDIR /app

# Copy only the virtual environment and app code from builder
COPY --from=builder /app/.venv /app/.venv
COPY --from=builder /app/src /app/src

ENV PATH="/app/.venv/bin:$PATH"
ENV PYTHONUNBUFFERED=1
ENV PYTHONDONTWRITEBYTECODE=1

USER appuser

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --retries=3 \
    CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://localhost:8000/health')"]

CMD ["gunicorn", "myapp:create_app()", \
     "--bind", "0.0.0.0:8000", \
     "--workers", "4", \
     "--timeout", "120", \
     "--access-logfile", "-"]
```

## Server Selection

```bash
# Flask / Django (synchronous) - Gunicorn with sync workers
gunicorn "myapp:create_app()" \
    --bind 0.0.0.0:8000 \
    --workers 4 \
    --timeout 120 \
    --access-logfile - \
    --error-logfile -

# FastAPI (asynchronous) - Uvicorn directly for simple deployments
uvicorn myapp.main:app \
    --host 0.0.0.0 \
    --port 8000 \
    --workers 4

# FastAPI in production - Gunicorn managing Uvicorn workers
gunicorn "myapp.main:app" \
    --bind 0.0.0.0:8000 \
    --workers 4 \
    --worker-class uvicorn.workers.UvicornWorker \
    --timeout 120 \
    --access-logfile -
```

```python
# WRONG - using development server in production
if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8000)  # Flask dev server, single-threaded

# WRONG - debug mode in production
app.run(debug=True)  # Enables debugger, reloader, exposes stack traces
```

## Health Endpoint

```python
# WRONG - health check that always returns 200
@app.get("/health")
def health():
    return {"status": "ok"}  # Lies when database is down


# RIGHT - health check that verifies dependencies
# myapp/blueprints/health.py
from flask import Blueprint, current_app
from myapp.extensions import db

bp = Blueprint("health", __name__)


@bp.get("/health")
def health():
    checks = {}
    healthy = True

    # Database
    try:
        db.session.execute(db.text("SELECT 1"))
        checks["database"] = "ok"
    except Exception as exc:
        checks["database"] = str(exc)
        healthy = False

    # Redis (if used)
    try:
        current_app.extensions.get("redis", _NullRedis()).ping()
        checks["redis"] = "ok"
    except Exception as exc:
        checks["redis"] = str(exc)
        healthy = False

    status_code = 200 if healthy else 503
    return {"status": "healthy" if healthy else "unhealthy", "checks": checks}, status_code
```

## Structured JSON Logging

```python
# WRONG - print statements and unstructured logging
print(f"Processing order {order_id}")
logger.info(f"User {user_id} logged in from {ip}")
# Unparseable, no consistent format, lost in aggregation


# RIGHT - structured JSON logging with structlog
# myapp/logging.py
import logging
import structlog

def configure_logging(app):
    log_level = app.config.get("LOG_LEVEL", "INFO")

    if app.config.get("ENV") == "production":
        # JSON for production (machine-parseable)
        structlog.configure(
            processors=[
                structlog.contextvars.merge_contextvars,
                structlog.processors.add_log_level,
                structlog.processors.TimeStamper(fmt="iso"),
                structlog.processors.JSONRenderer(),
            ],
            logger_factory=structlog.stdlib.LoggerFactory(),
        )
    else:
        # Human-readable for development
        structlog.configure(
            processors=[
                structlog.contextvars.merge_contextvars,
                structlog.processors.add_log_level,
                structlog.dev.ConsoleRenderer(),
            ],
            logger_factory=structlog.stdlib.LoggerFactory(),
        )

    logging.basicConfig(level=getattr(logging, log_level))


# Usage in application code
import structlog

logger = structlog.get_logger()

def process_order(order_id: int) -> None:
    logger.info("processing_order", order_id=order_id)
    # Production output: {"event": "processing_order", "order_id": 42, "level": "info", "timestamp": "2026-04-10T..."}
```

## Graceful Shutdown

```python
# WRONG - no cleanup on shutdown
# Process killed, database connections leak, in-flight requests dropped


# RIGHT - graceful SIGTERM handling
# myapp/__init__.py
import signal
import sys
import structlog

logger = structlog.get_logger()

def create_app(config_class="myapp.config.ProductionConfig"):
    app = Flask(__name__)
    app.config.from_object(config_class)

    # ... extension and blueprint registration ...

    register_shutdown_handlers(app)
    return app


def register_shutdown_handlers(app):
    def handle_sigterm(signum, frame):
        logger.info("sigterm_received", signal=signum)
        # Gunicorn handles worker shutdown, but for direct execution:
        sys.exit(0)

    signal.signal(signal.SIGTERM, handle_sigterm)

    @app.teardown_appcontext
    def shutdown_session(exception=None):
        from myapp.extensions import db
        db.session.remove()
```

```ini
# Gunicorn config for graceful shutdown
# gunicorn.conf.py
bind = "0.0.0.0:8000"
workers = 4
timeout = 120
graceful_timeout = 30       # Time to finish in-flight requests after SIGTERM
max_requests = 1000         # Restart workers after N requests (prevents memory leaks)
max_requests_jitter = 50    # Randomize restarts across workers
accesslog = "-"
errorlog = "-"
loglevel = "info"
```

## Environment Configuration

```bash
# .env.example - COMMITTED to git, documents all required vars
DATABASE_URL=postgresql://localhost/myapp_dev
SECRET_KEY=change-me-for-each-environment
REDIS_URL=redis://localhost:6379/0
CELERY_BROKER_URL=redis://localhost:6379/1
LOG_LEVEL=INFO
SENTRY_DSN=
STRIPE_API_KEY=sk_test_placeholder
ALLOWED_HOSTS=localhost

# .env - NEVER committed, in .gitignore
# .env.production - NEVER committed, managed by deployment platform
```

## Docker Compose for Development

```yaml
# docker-compose.yml
services:
  web:
    build: .
    ports:
      - "8000:8000"
    env_file: .env
    depends_on:
      db:
        condition: service_healthy
      redis:
        condition: service_healthy
    volumes:
      - ./src:/app/src  # Hot reload in dev only

  db:
    image: postgres:16
    environment:
      POSTGRES_DB: myapp_dev
      POSTGRES_USER: myapp
      POSTGRES_PASSWORD: devpassword
    ports:
      - "5432:5432"
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U myapp"]
      interval: 5s
      timeout: 5s
      retries: 5

  redis:
    image: redis:7-alpine
    ports:
      - "6379:6379"
    healthcheck:
      test: ["CMD", "redis-cli", "ping"]
      interval: 5s
      timeout: 5s
      retries: 5

  worker:
    build: .
    command: celery -A myapp.celery_worker worker --loglevel=info
    env_file: .env
    depends_on:
      db:
        condition: service_healthy
      redis:
        condition: service_healthy
```

## Quick Reference

| Do | Don't |
|----|-------|
| Multi-stage Docker builds | Single stage with build tools |
| `uv sync --frozen` in Docker | `pip install -r requirements.txt` |
| Non-root `USER appuser` | Run as root |
| `/health` checking DB, Redis | `/health` returning static 200 |
| Gunicorn for Flask/Django | `flask run` or `app.run()` |
| `gunicorn -k uvicorn.workers.UvicornWorker` for FastAPI | Uvicorn alone in production |
| Structured JSON logging | `print()` or unstructured logs |
| Handle SIGTERM gracefully | Ignore shutdown signals |
| `.env.example` committed | `.env` with real secrets committed |
| `PYTHONUNBUFFERED=1` in Docker | Buffered output hiding logs |

## Common Mistakes

1. **Dev server in production** - `flask run` and `app.run()` are single-threaded dev servers. Use Gunicorn or Uvicorn
2. **Root user in container** - Security risk. Always create and switch to a non-root user
3. **No health check** - Orchestrators (Kubernetes, ECS) need health endpoints to route traffic correctly
4. **Unstructured logging** - `print()` and f-string logs are impossible to search in production. Use structlog with JSON output
5. **Secrets in Docker image** - Never `COPY .env` or `ENV SECRET_KEY=...` in Dockerfile. Pass at runtime
6. **Single-stage builds** - Build tools, dev dependencies, and source add hundreds of MB. Multi-stage builds cut image size dramatically
7. **Missing PYTHONUNBUFFERED** - Without it, Python buffers stdout and logs appear delayed or lost in containers

**Remember:** Production is not development. Multi-stage builds, non-root user, real server, structured logs, health checks.
