---
name: python-project-conventions
description: Use when setting up Python projects, configuring tooling, managing dependencies, structuring packages, or establishing development workflows
---

# Python Project Conventions

Using **python-project-conventions** to guide Python project structure and tooling.

pyproject.toml is the single source of truth. One file for metadata, dependencies, and tool configuration.

## Core Principles

1. **pyproject.toml as single source** - No setup.py, no setup.cfg, no requirements.txt for app deps
2. **uv for dependency management** - Fast, reliable, deterministic (or poetry as alternative)
3. **ruff for linting AND formatting** - Replaces flake8, isort, black, pyflakes, and more
4. **Consistent layout** - src/ layout or flat layout, pick one and commit
5. **__init__.py in every package** - Explicit packages, no implicit namespace packages for app code
6. **Environment config** - pydantic-settings or python-decouple, never hardcoded secrets
7. **Lock file committed** - `uv.lock` or `poetry.lock` for reproducible installs
8. **requires-python specified** - Minimum Python version in pyproject.toml
9. **Pre-commit hooks** - Automated quality checks before every commit

## pyproject.toml as Single Source

```toml
# WRONG - scattered config across multiple files
# setup.py + setup.cfg + requirements.txt + requirements-dev.txt
# + .flake8 + .isort.cfg + .black.toml + mypy.ini + pytest.ini
```

```toml
# RIGHT - everything in pyproject.toml
[project]
name = "myapp"
version = "1.0.0"
description = "My application"
requires-python = ">=3.12"
dependencies = [
    "flask>=3.0",
    "flask-sqlalchemy>=3.1",
    "flask-migrate>=4.0",
    "marshmallow>=3.20",
    "celery>=5.3",
    "gunicorn>=22.0",
]

[project.optional-dependencies]
dev = [
    "pytest>=8.0",
    "pytest-cov>=5.0",
    "pytest-flask>=1.3",
    "responses>=0.25",
    "ruff>=0.5",
    "mypy>=1.10",
    "pre-commit>=3.7",
]

[build-system]
requires = ["hatchling"]
build-backend = "hatchling.build"
```

## Dependency Management with uv

```bash
# WRONG - pip with requirements.txt
pip install -r requirements.txt
pip freeze > requirements.txt  # Pins everything, including transitive deps

# RIGHT - uv for fast, deterministic dependency management
uv init myapp
uv add flask flask-sqlalchemy celery
uv add --dev pytest ruff mypy
uv sync       # Install from lock file
uv lock       # Update lock file
uv run pytest  # Run in project virtualenv
```

```toml
# uv.lock is auto-generated and committed to git
# It pins exact versions of all dependencies (direct and transitive)
# Never edit uv.lock manually
```

## Project Layout

```
# WRONG - flat with mixed concerns
myapp/
    app.py
    models.py          # 2000 lines, every model
    routes.py           # 3000 lines, every route
    utils.py            # Dumping ground
    tests.py            # All tests in one file
    requirements.txt
    setup.py
```

```
# RIGHT - organized src layout
myapp/
    pyproject.toml
    uv.lock
    .pre-commit-config.yaml
    .env.example
    src/
        myapp/
            __init__.py          # create_app() factory
            config.py
            extensions.py
            models/
                __init__.py
                user.py
                order.py
                product.py
            blueprints/
                __init__.py
                auth.py
                users.py
                orders.py
            schemas/
                __init__.py
                user.py
                order.py
            services/
                __init__.py
                email.py
                payments.py
            tasks/
                __init__.py
                orders.py
                notifications.py
    tests/
        __init__.py
        conftest.py
        models/
            __init__.py
            test_user.py
            test_order.py
        routes/
            __init__.py
            test_users.py
            test_orders.py
        tasks/
            __init__.py
            test_orders.py
```

```
# RIGHT - flat layout (simpler projects)
myapp/
    pyproject.toml
    uv.lock
    myapp/
        __init__.py
        config.py
        models.py
        routes.py
    tests/
        conftest.py
        test_models.py
        test_routes.py
```

## Ruff for Linting and Formatting

```toml
# WRONG - multiple tools
# .flake8
# .isort.cfg
# pyproject.toml [tool.black]

# RIGHT - ruff does it all
# pyproject.toml
[tool.ruff]
target-version = "py312"
line-length = 100

[tool.ruff.lint]
select = [
    "E",    # pycodestyle errors
    "W",    # pycodestyle warnings
    "F",    # pyflakes
    "I",    # isort
    "N",    # pep8-naming
    "UP",   # pyupgrade
    "B",    # flake8-bugbear
    "SIM",  # flake8-simplify
    "TCH",  # flake8-type-checking
    "RUF",  # ruff-specific
]
ignore = ["E501"]  # Line length handled by formatter

[tool.ruff.lint.isort]
known-first-party = ["myapp"]

[tool.ruff.format]
quote-style = "double"
```

```bash
# Usage
ruff check .              # Lint
ruff check --fix .        # Lint and auto-fix
ruff format .             # Format (replaces black)
```

## Environment Configuration

```python
# WRONG - hardcoded secrets and config
DATABASE_URL = "postgresql://user:password@localhost/mydb"
SECRET_KEY = "super-secret-key-12345"
STRIPE_API_KEY = "sk_live_abc123"
```

```python
# RIGHT - pydantic-settings for typed, validated config
# myapp/settings.py
from pydantic_settings import BaseSettings

class Settings(BaseSettings):
    database_url: str
    secret_key: str
    stripe_api_key: str
    debug: bool = False
    log_level: str = "INFO"

    model_config = {"env_file": ".env", "env_file_encoding": "utf-8"}

settings = Settings()  # Reads from environment / .env file
```

```python
# RIGHT - python-decouple as lighter alternative
# myapp/config.py
from decouple import config

DATABASE_URL = config("DATABASE_URL")
SECRET_KEY = config("SECRET_KEY")
DEBUG = config("DEBUG", default=False, cast=bool)
CACHE_TTL = config("CACHE_TTL", default=300, cast=int)
```

```bash
# .env.example - committed to git, documents required vars
DATABASE_URL=postgresql://localhost/myapp_dev
SECRET_KEY=change-me-in-production
STRIPE_API_KEY=sk_test_placeholder
DEBUG=true

# .env - NEVER committed, in .gitignore
```

## Pre-commit Configuration

```yaml
# .pre-commit-config.yaml
repos:
  - repo: https://github.com/astral-sh/ruff-pre-commit
    rev: v0.5.0
    hooks:
      - id: ruff
        args: [--fix]
      - id: ruff-format

  - repo: https://github.com/pre-commit/mirrors-mypy
    rev: v1.10.0
    hooks:
      - id: mypy
        additional_dependencies: [types-requests]

  - repo: https://github.com/pre-commit/pre-commit-hooks
    rev: v4.6.0
    hooks:
      - id: check-added-large-files
      - id: check-toml
      - id: check-yaml
      - id: end-of-file-fixer
      - id: trailing-whitespace
      - id: detect-private-key
```

```bash
pre-commit install            # Set up hooks
pre-commit run --all-files    # Run on everything once
```

## .gitignore Essentials

```gitignore
# Python
__pycache__/
*.py[cod]
*.egg-info/
dist/
build/

# Virtual environments
.venv/
venv/

# Environment
.env
.env.local

# IDE
.vscode/
.idea/

# Testing
.coverage
htmlcov/
.pytest_cache/

# mypy
.mypy_cache/
```

## Quick Reference

| Do | Don't |
|----|-------|
| `pyproject.toml` for everything | setup.py + setup.cfg + ini files |
| `uv add flask` | `pip install flask` in production |
| `ruff check` + `ruff format` | flake8 + isort + black separately |
| `uv.lock` committed to git | `pip freeze > requirements.txt` |
| `.env.example` committed | `.env` committed with secrets |
| `pydantic-settings` for config | `os.environ["KEY"]` everywhere |
| `requires-python = ">=3.12"` | No Python version constraint |
| `pre-commit install` | Manual lint checks |
| `__init__.py` in packages | Implicit namespace packages |
| src/ layout for libraries | Mixed layout within a project |

## Common Mistakes

1. **No lock file** - Without `uv.lock` or `poetry.lock`, builds are not reproducible. Always commit the lock file
2. **Secrets in code** - Use environment variables via pydantic-settings or decouple. Never hardcode secrets
3. **Multiple config files** - ruff replaces flake8 + isort + black. pyproject.toml replaces setup.py + setup.cfg + ini files
4. **Missing requires-python** - Downstream users and CI need to know the minimum Python version
5. **No pre-commit hooks** - Linting and formatting must be automated. Do not rely on memory
6. **Using pip directly** - pip does not have a lock file, does not resolve conflicts well. Use uv or poetry
7. **Giant __init__.py files** - Keep them minimal. Import only what constitutes the public API

**Remember:** pyproject.toml is the single source of truth. One tool for deps, one tool for lint, lock file committed.
