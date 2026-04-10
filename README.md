# Superpowers Python

Convention skills for production-grade Python projects. Auto-detects Django, FastAPI, and Flask — enforces framework-specific best practices before code is written.

## What This Does

When you edit a Python file, a PreToolUse hook checks what kind of file it is and ensures you've loaded the right convention skill first. Edit a Django model? The hook blocks until you've loaded `django-model-conventions`. Edit a FastAPI endpoint? It requires `fastapi-endpoint-conventions`.

This is the Python variant of [superpowers-rails](https://github.com/kaospr/superpowers). It shares the same core workflow skills (TDD, debugging, planning, brainstorming) and adds Python-specific convention skills.

## Installation

### Claude Code (Official Marketplace)

```bash
claude plugins install superpowers-python
```

### Claude Code (From Source)

```bash
git clone https://github.com/kaospr/superpowers-python.git ~/.claude/plugins/superpowers-python
claude plugins link ~/.claude/plugins/superpowers-python
```

### Cursor

See `.cursor-plugin/plugin.json` for configuration.

### Codex

See `.codex/INSTALL.md`.

### OpenCode

See `.opencode/INSTALL.md`.

### Gemini CLI

See `GEMINI.md` and `gemini-extension.json`.

## Convention Skills

### Django (7 skills)

| Skill | Enforced on | What it covers |
|-------|------------|----------------|
| `django-view-conventions` | `views.py`, `viewsets.py` | Thin views, DRF ViewSets, permissions, routing |
| `django-model-conventions` | `models.py`, `managers.py` | ORM models, managers, querysets, clean interfaces |
| `django-serializer-conventions` | `serializers.py` | DRF serializers, validation, nested writes |
| `django-migration-conventions` | `migrations/0*.py` | Safe reversible migrations, data migrations |
| `django-testing-conventions` | `tests/*.py`, `test_*.py` | pytest-django, Factory Boy, request tests |
| `django-permissions-conventions` | `permissions.py` | DRF permissions, role-based access |
| `django-task-conventions` | `tasks.py` | Celery tasks, idempotency, retries |

### FastAPI (5 skills)

| Skill | Enforced on | What it covers |
|-------|------------|----------------|
| `fastapi-endpoint-conventions` | `routes/`, `api/`, `routers/` | Dependency injection, response models, type safety |
| `fastapi-schema-conventions` | `schemas/`, `schemas.py` | Pydantic models, SQLAlchemy 2.0, validation |
| `fastapi-testing-conventions` | `tests/*.py`, `test_*.py` | httpx AsyncClient, dependency overrides |
| `fastapi-task-conventions` | `tasks.py`, `workers/` | BackgroundTasks, Celery/ARQ, async patterns |
| `alembic-migration-conventions` | `alembic/versions/` | Alembic migrations (shared with Flask) |

### Flask (4 skills)

| Skill | Enforced on | What it covers |
|-------|------------|----------------|
| `flask-blueprint-conventions` | `blueprints/` | App factory, blueprints, route handlers |
| `flask-model-conventions` | `models.py` | Flask-SQLAlchemy, relationships, sessions |
| `flask-testing-conventions` | `tests/*.py`, `test_*.py` | pytest-flask, test client, fixtures |
| `flask-task-conventions` | `tasks.py` | Celery with Flask context, idempotency |

### General Python (3 skills)

| Skill | Enforced on | What it covers |
|-------|------------|----------------|
| `python-testing-conventions` | `test_*.py` (no framework) | pytest fundamentals, fixtures, parametrize |
| `python-typing-conventions` | Advisory | Type annotations, mypy/pyright, protocols |
| `python-project-conventions` | `pyproject.toml`, `setup.cfg` | Project structure, uv/poetry, ruff |

### Infrastructure (1 skill)

| Skill | Enforced on | What it covers |
|-------|------------|----------------|
| `python-deployment-conventions` | `Dockerfile`, `docker-compose*` | Multi-stage builds, Gunicorn/Uvicorn, env config |

## Framework Auto-Detection

The plugin automatically detects which framework(s) your project uses:

- **Django**: `manage.py` exists, or `django` in `pyproject.toml`/`requirements.txt`
- **FastAPI**: `fastapi` in dependencies or imports
- **Flask**: `flask` in dependencies or imports

**Monorepo support**: Detection works per-directory, so a monorepo with Django in `admin/` and FastAPI in `api/` will enforce the correct skills for each.

## Agents

| Agent | Purpose |
|-------|---------|
| `code-reviewer` | Language-agnostic senior code review |
| `django-reviewer` | Django conventions review (loads all 7 Django skills) |
| `fastapi-reviewer` | FastAPI conventions review (loads all 5 FastAPI skills) |
| `flask-reviewer` | Flask conventions review (loads all 4 Flask skills + Alembic) |

## Commands

| Command | Purpose |
|---------|---------|
| `/codereview` | Three-stage review: spec compliance, framework conventions, code quality |

## Acknowledgments

This plugin is derived from [superpowers-rails](https://github.com/kaospr/superpowers) by [Jesse Vincent](https://github.com/obra). The core workflow skills (brainstorming, TDD, debugging, planning, code review, etc.), hook infrastructure, and multi-platform plugin architecture are his work. The Python convention skills, framework auto-detection, and framework-specific reviewer agents are original additions.

## License

MIT - See [LICENSE](LICENSE).
