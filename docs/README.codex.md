# Superpowers Python for Codex

See [.codex/INSTALL.md](../.codex/INSTALL.md) for installation instructions.

## Overview

Superpowers Python provides convention skills for Django, FastAPI, and Flask projects. When used with Codex, skills are discovered via the native skill tool through symlinked directories.

## Available Skills

### Django (7)
- `django-view-conventions` — Thin views, DRF ViewSets
- `django-model-conventions` — ORM models, managers, querysets
- `django-serializer-conventions` — DRF serializers, validation
- `django-migration-conventions` — Safe reversible migrations
- `django-testing-conventions` — pytest-django, Factory Boy
- `django-permissions-conventions` — DRF permissions
- `django-task-conventions` — Celery tasks

### FastAPI (5)
- `fastapi-endpoint-conventions` — Routes, dependency injection
- `fastapi-schema-conventions` — Pydantic + SQLAlchemy models
- `fastapi-testing-conventions` — httpx, dependency overrides
- `fastapi-task-conventions` — BackgroundTasks, Celery/ARQ
- `alembic-migration-conventions` — Alembic migrations (shared with Flask)

### Flask (4)
- `flask-blueprint-conventions` — App factory, blueprints
- `flask-model-conventions` — Flask-SQLAlchemy models
- `flask-testing-conventions` — pytest-flask
- `flask-task-conventions` — Celery with Flask context

### General Python (3) + Infrastructure (1)
- `python-testing-conventions` — pytest fundamentals
- `python-typing-conventions` — Type annotations, mypy
- `python-project-conventions` — pyproject.toml, uv, ruff
- `python-deployment-conventions` — Docker, Gunicorn/Uvicorn

## Usage with Codex

Load a skill:
```
use skill tool to load superpowers/django-model-conventions
```

List all skills:
```
use skill tool to list skills
```
