# Superpowers Python for OpenCode

See [.opencode/INSTALL.md](../.opencode/INSTALL.md) for installation instructions.

## Overview

Superpowers Python provides convention skills for Django, FastAPI, and Flask projects. When used with OpenCode, the plugin injects bootstrap context via system prompt transform, and skills are discovered via OpenCode's native skill tool.

## Available Skills

### Django (7)
- `superpowers/django-view-conventions` — Thin views, DRF ViewSets
- `superpowers/django-model-conventions` — ORM models, managers, querysets
- `superpowers/django-serializer-conventions` — DRF serializers, validation
- `superpowers/django-migration-conventions` — Safe reversible migrations
- `superpowers/django-testing-conventions` — pytest-django, Factory Boy
- `superpowers/django-permissions-conventions` — DRF permissions
- `superpowers/django-task-conventions` — Celery tasks

### FastAPI (5)
- `superpowers/fastapi-endpoint-conventions` — Routes, dependency injection
- `superpowers/fastapi-schema-conventions` — Pydantic + SQLAlchemy models
- `superpowers/fastapi-testing-conventions` — httpx, dependency overrides
- `superpowers/fastapi-task-conventions` — BackgroundTasks, Celery/ARQ
- `superpowers/alembic-migration-conventions` — Alembic migrations (shared with Flask)

### Flask (4)
- `superpowers/flask-blueprint-conventions` — App factory, blueprints
- `superpowers/flask-model-conventions` — Flask-SQLAlchemy models
- `superpowers/flask-testing-conventions` — pytest-flask
- `superpowers/flask-task-conventions` — Celery with Flask context

### General Python (3) + Infrastructure (1)
- `superpowers/python-testing-conventions` — pytest fundamentals
- `superpowers/python-typing-conventions` — Type annotations, mypy
- `superpowers/python-project-conventions` — pyproject.toml, uv, ruff
- `superpowers/python-deployment-conventions` — Docker, Gunicorn/Uvicorn

## Usage with OpenCode

Load a skill:
```
use skill tool to load superpowers/django-model-conventions
```

List all skills:
```
use skill tool to list skills
```

## Tool Mapping

When skills reference Claude Code tools, substitute OpenCode equivalents:
- `TodoWrite` -> `todowrite`
- `Task` with subagents -> `@mention` syntax
- `Skill` tool -> OpenCode's native `skill` tool
- `Read`, `Write`, `Edit`, `Bash` -> Your native tools
