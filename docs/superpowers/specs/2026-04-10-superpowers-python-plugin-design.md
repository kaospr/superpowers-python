# Superpowers Python Plugin — Design Spec

## Context

Superpowers-rails provides 9 Rails-specific convention skills, a PreToolUse hook system, and framework-specific reviewer agents that enforce best practices when editing Rails files. This spec defines **superpowers-python** — the equivalent plugin for Python projects covering Django, FastAPI, and Flask.

The plugin targets modern, production-grade, large-scale Python applications. It auto-detects which framework(s) are in use and enforces only the relevant convention skills via the deny-until-skill-loaded hook pattern.

## Plugin Structure

```
superpowers-python/
├── .claude-plugin/
│   ├── plugin.json                    # version: "5.1.0-python"
│   └── marketplace.json
├── .cursor-plugin/
│   └── plugin.json
├── .codex/
│   └── INSTALL.md
├── .opencode/
│   ├── INSTALL.md
│   └── plugins/superpowers.js
├── .github/
│   └── FUNDING.yml
├── hooks/
│   ├── hooks.json                     # SessionStart + PreToolUse
│   ├── session-start                  # Inject using-superpowers (from rails)
│   ├── python-conventions.sh          # NEW: auto-detect + enforce Python skills
│   └── run-hook.cmd                   # Cross-platform wrapper (from rails)
├── skills/                            # 20 convention skills
│   ├── django-view-conventions/SKILL.md
│   ├── django-model-conventions/SKILL.md
│   ├── django-serializer-conventions/SKILL.md
│   ├── django-migration-conventions/SKILL.md
│   ├── django-testing-conventions/SKILL.md
│   ├── django-permissions-conventions/SKILL.md
│   ├── django-task-conventions/SKILL.md
│   ├── fastapi-endpoint-conventions/SKILL.md
│   ├── fastapi-schema-conventions/SKILL.md
│   ├── fastapi-testing-conventions/SKILL.md
│   ├── fastapi-task-conventions/SKILL.md
│   ├── alembic-migration-conventions/SKILL.md
│   ├── flask-blueprint-conventions/SKILL.md
│   ├── flask-model-conventions/SKILL.md
│   ├── flask-testing-conventions/SKILL.md
│   ├── flask-task-conventions/SKILL.md
│   ├── python-testing-conventions/SKILL.md
│   ├── python-typing-conventions/SKILL.md
│   ├── python-project-conventions/SKILL.md
│   └── python-deployment-conventions/SKILL.md
├── agents/
│   ├── code-reviewer.md               # Language-agnostic (from rails)
│   ├── django-reviewer.md             # Django conventions reviewer
│   ├── fastapi-reviewer.md            # FastAPI conventions reviewer
│   └── flask-reviewer.md              # Flask conventions reviewer
├── commands/
│   └── codereview.md                  # Three-stage review pipeline
├── docs/
│   ├── README.codex.md
│   ├── README.opencode.md
│   ├── testing.md
│   └── windows/polyglot-hooks.md
├── tests/
│   ├── claude-code/
│   ├── explicit-skill-requests/
│   ├── skill-triggering/
│   └── subagent-driven-dev/
├── README.md
├── RELEASE-NOTES.md
├── LICENSE                            # MIT
├── GEMINI.md
├── gemini-extension.json
├── .gitignore
└── .gitattributes
```

## Convention Skills

### Django Skills (7)

#### 1. django-view-conventions
**Triggers on:** `*/views.py`, `*/views/*.py`, `*/viewsets.py`
**Core principles:**
- Views are thin request handlers — no business logic
- Class-based views (CBVs) for standard CRUD, function-based for simple one-offs
- DRF ViewSets for API endpoints with proper serializer classes
- Always use `permission_classes` — no unprotected endpoints
- URL routing in `urls.py`, not in views — use `path()` with named URLs
- Return proper HTTP status codes, use DRF's `Response`
- Delegate to models/services for all business logic
- Use `get_queryset()` for filtered querysets, not inline `.filter()` chains
- Pagination on all list endpoints

#### 2. django-model-conventions
**Triggers on:** `*/models.py`, `*/models/*.py`, `*/managers.py`
**Core principles:**
- Models own domain logic — business rules live here, not in views or serializers
- Custom managers and querysets for complex queries (`objects = MyManager()`)
- Clean interfaces: intent-based methods (`order.cancel()` not `order.status = 'cancelled'; order.save()`)
- Use `Meta` class properly: ordering, constraints, indexes, verbose names
- Signals used sparingly — prefer explicit method calls over implicit signal handlers
- Soft deletes via custom manager if needed, never truly delete user data
- `__str__` on every model
- Validators for field-level validation, `clean()` for cross-field validation
- Use `F()` and `Q()` for database-level operations
- Avoid N+1: use `select_related` (FK), `prefetch_related` (M2M/reverse FK)

#### 3. django-serializer-conventions
**Triggers on:** `*/serializers.py`, `*/serializers/*.py`
**Core principles:**
- Serializers handle validation and representation — not business logic
- Use `ModelSerializer` for standard CRUD, `Serializer` for custom shapes
- Explicit `fields` — never use `fields = '__all__'`
- Read-only fields explicitly marked
- Nested serializers for related data, depth only for read-only
- Custom `validate_<field>` for field-level, `validate()` for cross-field
- `create()` and `update()` for write logic, keep thin — delegate to model methods
- Use `SerializerMethodField` sparingly — prefer model properties
- `to_representation()` for custom output format

#### 4. django-migration-conventions
**Triggers on:** `*/migrations/0*.py`
**Core principles:**
- Every migration must be reversible — test with `migrate <app> <previous>`
- Handle existing data: `NOT NULL` columns need `default` or data migration first
- Separate schema migrations from data migrations
- Index all foreign keys (Django does this by default, verify)
- `RunPython` operations must have `reverse_code` (even if it's `migrations.RunPython.noop`)
- Large tables: add columns nullable first, backfill, then add constraint
- Use `AddIndex` with `condition` for partial indexes
- Never modify a migration after it's been applied in production
- Squash migrations when the count gets unwieldy

#### 5. django-testing-conventions
**Triggers on:** `*/tests/*.py`, `*/test_*.py` (in Django projects)
**Core principles:**
- Use pytest-django, not unittest.TestCase
- Factory Boy for test data — explicit attributes, no mystery defaults
- Request tests (API tests) use DRF's `APIClient`
- Never test mocked behavior — if you mock it, you're not testing it
- External APIs: use `responses` or `httpretty`, never real HTTP in tests
- Each test creates only what it needs — minimal fixtures
- `@pytest.fixture` for shared setup, parametrize for variations
- Transaction isolation: each test runs in a transaction by default
- Test names describe behavior: `test_user_cannot_delete_others_posts`
- Coverage: use `pytest-cov` + `coverage` — track branch coverage

#### 6. django-permissions-conventions
**Triggers on:** `*/permissions.py`, `*/permissions/*.py`
**Core principles:**
- DRF permission classes answer: "Is this user allowed?"
- Check WHO (user/role), not WHAT (object state) — state checks go in model/view logic
- `has_permission()` for view-level, `has_object_permission()` for object-level
- Compose permissions with `&` and `|` operators
- Custom permission classes inherit `BasePermission`
- Keep thin — return `True`/`False`, no side effects
- Role-based patterns: `IsAdmin`, `IsOwnerOrReadOnly`, `IsStaffOrAbove`
- Django's built-in `Permission` model for object-level if needed
- Every ViewSet/APIView must have `permission_classes` defined

#### 7. django-task-conventions
**Triggers on:** `*/tasks.py`, `*/tasks/*.py` (in Django projects)
**Core principles:**
- Celery tasks are thin dispatchers — find record, call model method
- Idempotent: safe to run multiple times (check state before mutating)
- Pass IDs as arguments, not objects (serialization boundary)
- Use `@shared_task` for reusable tasks, `@app.task` for app-specific
- Retry with exponential backoff: `self.retry(countdown=2**self.request.retries)`
- Let errors raise — don't silently swallow exceptions
- Use `acks_late=True` for at-least-once delivery on critical tasks
- Batch processing: use `.iterator()` or chunked queries, not `.all()`
- Time limits: set `soft_time_limit` and `time_limit` on all tasks
- Logging: log task start, completion, and failures with task ID

### FastAPI Skills (5)

#### 8. fastapi-endpoint-conventions
**Triggers on:** `*/routes/*.py`, `*/api/*.py`, `*/endpoints/*.py`, `*/routers/*.py`
**Core principles:**
- Route handlers are thin — validate input, call service/model, return response
- Use dependency injection for auth, DB sessions, and shared logic
- Type-annotate everything — FastAPI uses type hints for validation and docs
- Use `APIRouter` for route grouping, include in main app
- Proper status codes: `status.HTTP_201_CREATED`, not magic numbers
- Response models: always specify `response_model` for type safety and docs
- Error handling: raise `HTTPException` with proper status codes
- Background tasks: use `BackgroundTasks` for fire-and-forget, Celery/ARQ for important work
- Path operations ordered: POST, GET (list), GET (detail), PUT/PATCH, DELETE
- Use `Depends()` for database sessions — never create sessions in route handlers

#### 9. fastapi-schema-conventions
**Triggers on:** `*/schemas/*.py`, `*/schemas.py`
**Core principles:**
- Pydantic models for ALL request/response shapes — never raw dicts
- Separate schemas: `Create`, `Update`, `Read`, `InDB` variants per entity
- Use `model_validator` for cross-field validation
- Use `field_validator` for single-field validation
- `ConfigDict` for model settings: `from_attributes = True` for ORM mode
- SQLAlchemy models separate from Pydantic schemas — different files, different concerns
- SQLAlchemy models use `Mapped[]` type annotations (2.0 style)
- Relationships with `relationship()` and proper `back_populates`
- Use `Optional[]` explicitly, don't rely on implicit `None`
- Enum fields use Python `enum.Enum`, not raw strings

#### 10. fastapi-testing-conventions
**Triggers on:** `*/tests/*.py`, `*/test_*.py` (in FastAPI projects)
**Core principles:**
- Use `httpx.AsyncClient` (or `TestClient` for sync) with `ASGITransport`
- Override dependencies with `app.dependency_overrides` for test isolation
- Test database: use separate test DB, reset per test with transactions
- Factory functions for test data — explicit, not magical
- Never test mocked behavior — test real logic
- External APIs: use `respx` for httpx-based mocking
- `@pytest.fixture` for client, DB session, test user
- Async tests: use `pytest-anyio` or `pytest-asyncio`
- Test names describe behavior
- Coverage: `pytest-cov` with branch coverage

#### 11. fastapi-task-conventions
**Triggers on:** `*/tasks.py`, `*/workers/*.py` (in FastAPI projects)
**Core principles:**
- Same as Django task conventions (idempotent, thin, pass IDs)
- For simple tasks: `BackgroundTasks` dependency
- For important/retryable tasks: Celery or ARQ
- ARQ: define worker settings, use `@func` decorator
- Async tasks: use async def for I/O bound work
- Don't share FastAPI app state in task workers — they run in separate processes
- Database: create new sessions in tasks, don't reuse request sessions

#### 12. alembic-migration-conventions
**Triggers on:** `*/alembic/versions/*.py`, `*/migrations/versions/*.py`
**Core principles:**
- Every migration must have `upgrade()` AND `downgrade()`
- Use `--autogenerate` as a starting point, then review and edit
- Handle existing data: add nullable column, backfill, then add constraint
- Separate schema changes from data migrations
- Index all foreign keys explicitly
- Use `batch_alter_table()` for SQLite compatibility when needed
- Naming conventions: use `naming_convention` in metadata for consistent constraint names
- Never edit a migration after it's applied in production — create a new one
- For Flask: Flask-Migrate wraps Alembic — use `flask db migrate`, same conventions apply
- Test: run upgrade + downgrade + upgrade to verify reversibility

### Flask Skills (4)

#### 13. flask-blueprint-conventions
**Triggers on:** `*/blueprints/*.py`, `*/routes/*.py`, `*/views/*.py` (in Flask projects)
**Core principles:**
- App factory pattern: `create_app()` in `__init__.py` or `app.py`
- Blueprints for route grouping — one blueprint per domain area
- Route handlers are thin — validate, delegate to service/model, return response
- Use `flask.abort()` for HTTP errors, custom error handlers for JSON APIs
- `@login_required` or custom decorators for auth — every route needs auth consideration
- Request parsing: use `flask-smorest` or `marshmallow` for validation, not raw `request.json`
- Register blueprints with URL prefixes: `app.register_blueprint(users_bp, url_prefix='/api/users')`
- Configuration via `app.config` and environment variables, never hardcoded
- Use `current_app` and `g` properly — understand application context vs request context

#### 14. flask-model-conventions
**Triggers on:** `*/models.py`, `*/models/*.py` (in Flask projects)
**Core principles:**
- Flask-SQLAlchemy for model definitions
- Use `db.Model` as base, `Mapped[]` type annotations (SQLAlchemy 2.0 style)
- Business logic in model methods, not in route handlers
- Custom query classes for complex queries: `query_class = MyQuery`
- Relationships with `db.relationship()`, always set `back_populates`
- Clean interfaces: intent-based methods
- Use `db.session` properly — commit in route handlers or services, not in model methods
- Avoid N+1: use `joinedload()`, `selectinload()` in queries
- `__repr__` and `__str__` on every model

#### 15. flask-testing-conventions
**Triggers on:** `*/tests/*.py`, `*/test_*.py` (in Flask projects)
**Core principles:**
- Use pytest-flask with `app` and `client` fixtures
- App fixture creates app with test config (`TESTING=True`)
- Test database: separate DB, reset per test
- Factory functions for test data
- Use `client.get()`, `client.post()` etc. — test through HTTP
- External APIs: mock with `responses` library
- Never test mocked behavior
- Test names describe behavior

#### 16. flask-task-conventions
**Triggers on:** `*/tasks.py`, `*/tasks/*.py` (in Flask projects)
**Core principles:**
- Celery with Flask app context: use `celery.conf.update(app.config)`
- Tasks must push app context: `with app.app_context():` or use `ContextTask` base
- Same core principles: idempotent, thin, pass IDs, let errors raise
- Use `@celery.task(bind=True)` for access to `self.retry()`
- Don't import Flask app directly in tasks — use the celery app instance

### General Python Skills (3)

#### 17. python-testing-conventions
**Triggers on:** `*/test_*.py`, `*_test.py` (when no framework detected or as supplement)
**Core principles:**
- pytest is the standard — not unittest
- Fixtures for setup/teardown: `@pytest.fixture` with proper scope
- `conftest.py` for shared fixtures — one per test directory
- Parametrize for testing multiple inputs: `@pytest.mark.parametrize`
- Markers for categorization: `@pytest.mark.slow`, `@pytest.mark.integration`
- Never mock internal behavior — mock at boundaries (external APIs, file I/O)
- Use `tmp_path` fixture for file operations
- Assertion introspection: use plain `assert`, not `assertEqual`
- Test names describe behavior: `test_expired_token_returns_401`
- Coverage: `pytest-cov --cov-branch` for branch coverage

#### 18. python-typing-conventions
**Triggers on:** `*.py` (advisory — loaded when editing Python files with type annotations)
**Core principles:**
- Type all function signatures — parameters and return types
- Use modern syntax: `list[int]` not `List[int]`, `str | None` not `Optional[str]` (Python 3.10+)
- `TypedDict` for structured dicts, `dataclass` for data containers
- `Protocol` for structural subtyping (duck typing with types)
- Generic classes: `class Repo(Generic[T]):` for reusable typed containers
- `@overload` for functions with different return types based on input
- `TYPE_CHECKING` guard for import cycles: `if TYPE_CHECKING: from x import Y`
- Run `mypy --strict` or `pyright` in CI
- Never use `Any` unless truly necessary — narrow the type
- Use `Final` for constants, `ClassVar` for class-level attributes

#### 19. python-project-conventions
**Triggers on:** `pyproject.toml`, `setup.cfg`, `*/settings/*.py`, `*.cfg`
**Core principles:**
- `pyproject.toml` is the single source of truth — not `setup.py`, not `setup.cfg`
- Use `uv` for dependency management (fast, modern) or `poetry` if already established
- Ruff for linting AND formatting — replaces flake8, isort, black
- Project structure: `src/` layout or flat layout, be consistent
- `__init__.py` in every package — explicit is better than implicit
- Settings: use environment variables via `pydantic-settings` or `python-decouple`
- Never commit secrets — use `.env` files (gitignored) for local dev
- Pin dependencies: lock file (`uv.lock`, `poetry.lock`) committed
- Python version: specify `requires-python` in `pyproject.toml`
- Pre-commit hooks: ruff, mypy, pytest — enforce quality in CI

### Infrastructure (1)

#### 20. python-deployment-conventions
**Triggers on:** `Dockerfile`, `docker-compose*.yml`, `gunicorn.conf.py`, `uvicorn*`, `.env.example`
**Core principles:**
- Multi-stage Docker builds: separate build and runtime stages
- Use `uv` in Docker for fast installs: `COPY --from=ghcr.io/astral-sh/uv`
- Non-root user in container: `USER appuser`
- Health check endpoint: `/health` or `/healthz`
- Gunicorn for Django/Flask (sync workers), Uvicorn for FastAPI (async)
- Gunicorn with Uvicorn workers for FastAPI in production: `gunicorn -k uvicorn.workers.UvicornWorker`
- Environment-based config: never hardcode hosts, ports, secrets
- `.env.example` committed with placeholder values, `.env` gitignored
- Structured logging: JSON format for production, human-readable for dev
- Graceful shutdown: handle SIGTERM properly

## Hook System

### hooks.json

```json
{
  "hooks": {
    "SessionStart": [
      {
        "matcher": "startup|resume|clear|compact",
        "hooks": [
          {
            "type": "command",
            "command": "\"${CLAUDE_PLUGIN_ROOT}/hooks/run-hook.cmd\" session-start",
            "async": false
          }
        ]
      }
    ],
    "PreToolUse": [
      {
        "matcher": "Edit|Write|MultiEdit",
        "hooks": [
          {
            "type": "command",
            "command": "\"${CLAUDE_PLUGIN_ROOT}/hooks/run-hook.cmd\" python-conventions.sh"
          }
        ]
      }
    ]
  }
}
```

### python-conventions.sh — Auto-Detection Logic

**Framework detection (multi-framework support):**

1. On first invocation, scan the project:
   - Check for `manage.py` → marks containing directory as Django
   - Check `pyproject.toml` / `requirements*.txt` for framework deps
   - Grep for `from fastapi import` / `from flask import` in Python files
   - Build directory → framework mapping
2. Cache result in `/tmp/superpowers-python-detect-<hash>`
3. On subsequent invocations, use cached result

**File path → Skill mapping:**

For each file edit, the hook:
1. Determines which framework the file belongs to (by directory mapping)
2. Matches the file path against framework-specific patterns
3. Checks if the required skill has been loaded in the transcript
4. Blocks the edit (exit code 2) if skill not loaded, with instructions

**Pattern matching rules:**

| Framework | File pattern | Required skill |
|-----------|-------------|----------------|
| Django | `*/views.py`, `*/views/*.py`, `*/viewsets.py` | `superpowers:django-view-conventions` |
| Django | `*/models.py`, `*/models/*.py`, `*/managers.py` | `superpowers:django-model-conventions` |
| Django | `*/serializers.py`, `*/serializers/*.py` | `superpowers:django-serializer-conventions` |
| Django | `*/migrations/0*.py` | `superpowers:django-migration-conventions` |
| Django | `*/tests/*.py`, `*/test_*.py` | `superpowers:django-testing-conventions` |
| Django | `*/permissions.py`, `*/permissions/*.py` | `superpowers:django-permissions-conventions` |
| Django | `*/tasks.py`, `*/tasks/*.py` | `superpowers:django-task-conventions` |
| FastAPI | `*/routes/*.py`, `*/api/*.py`, `*/endpoints/*.py`, `*/routers/*.py` | `superpowers:fastapi-endpoint-conventions` |
| FastAPI | `*/schemas/*.py`, `*/schemas.py` | `superpowers:fastapi-schema-conventions` |
| FastAPI | `*/tests/*.py`, `*/test_*.py` | `superpowers:fastapi-testing-conventions` |
| FastAPI | `*/tasks.py`, `*/workers/*.py` | `superpowers:fastapi-task-conventions` |
| FastAPI/Flask | `*/alembic/versions/*.py`, `*/migrations/versions/*.py` | `superpowers:alembic-migration-conventions` |
| Flask | `*/blueprints/*.py` | `superpowers:flask-blueprint-conventions` |
| Flask | `*/models.py`, `*/models/*.py` | `superpowers:flask-model-conventions` |
| Flask | `*/tests/*.py`, `*/test_*.py` | `superpowers:flask-testing-conventions` |
| Flask | `*/tasks.py`, `*/tasks/*.py` | `superpowers:flask-task-conventions` |
| Any | `Dockerfile`, `docker-compose*`, `gunicorn.conf.py` | `superpowers:python-deployment-conventions` |
| Any | `pyproject.toml`, `setup.cfg` | `superpowers:python-project-conventions` |

**General Python skills** (`python-testing-conventions`, `python-typing-conventions`) are advisory — they appear in the skills list but are not enforced by hooks. They supplement the framework-specific testing skills.

## Agents

### code-reviewer.md
Copied from superpowers-rails. Language-agnostic senior code reviewer.

### django-reviewer.md
Mirrors rails-reviewer.md structure:
- Loads all 7 Django convention skills before reviewing
- Cross-cutting checks: thin views, model-owned logic, proper serializers, safe migrations, permission patterns, idempotent tasks
- Severity: Critical / Important / Suggestion
- Same output format as rails-reviewer

### fastapi-reviewer.md
Same pattern:
- Loads 5 FastAPI skills + alembic-migration-conventions
- Checks: dependency injection, Pydantic validation, async patterns, proper error handling
- Same severity classification and output format

### flask-reviewer.md
Same pattern:
- Loads 4 Flask skills + alembic-migration-conventions
- Checks: app factory, blueprint organization, context usage, model patterns
- Same severity classification and output format

## Code Review Command

Three-stage pipeline (mirrors rails):
1. **Spec compliance** — Does code match the plan?
2. **Framework conventions** — Auto-detect framework, dispatch django-reviewer, fastapi-reviewer, or flask-reviewer
3. **Code quality** — Generic code-reviewer agent
4. **Run tests** — `pytest` (or project CI command) in parallel

## Files Copied from Rails (with minimal changes)

- `.claude-plugin/plugin.json` → update version to `5.1.0-python`, update description
- `.claude-plugin/marketplace.json` → update version
- `.cursor-plugin/plugin.json` → update version
- `.codex/INSTALL.md` → no changes
- `.opencode/INSTALL.md` + `plugins/superpowers.js` → no changes
- `hooks/session-start` → no changes
- `hooks/run-hook.cmd` → no changes
- `agents/code-reviewer.md` → no changes
- `LICENSE` → no changes (MIT)
- `.gitignore` → no changes
- `.gitattributes` → no changes
- `GEMINI.md` → no changes
- `gemini-extension.json` → no changes

## Files Written Fresh

- `hooks/hooks.json` → reference python-conventions.sh
- `hooks/python-conventions.sh` → new auto-detection + enforcement
- All 20 convention skills (SKILL.md files)
- `agents/django-reviewer.md`
- `agents/fastapi-reviewer.md`
- `agents/flask-reviewer.md`
- `commands/codereview.md` → adapted for Python
- `README.md` → Python-focused
- `RELEASE-NOTES.md` → initial release notes
- `docs/` → adapted documentation
- `tests/` → Python-specific test scenarios
