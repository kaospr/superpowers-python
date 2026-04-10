# Release Notes

## 5.1.0-python (2026-04-10)

Initial release of superpowers-python. Convention skills for production-grade Python projects.

### Features

- **20 convention skills** covering Django, FastAPI, Flask, general Python, and infrastructure
- **Auto-detection** of Django, FastAPI, and Flask frameworks with monorepo support
- **PreToolUse hook** enforces convention skills before editing framework-specific files
- **3 framework-specific reviewer agents** (Django, FastAPI, Flask) plus language-agnostic code reviewer
- **Three-stage code review** command: spec compliance, framework conventions, code quality

### Django Skills (7)
- django-view-conventions
- django-model-conventions
- django-serializer-conventions
- django-migration-conventions
- django-testing-conventions
- django-permissions-conventions
- django-task-conventions

### FastAPI Skills (5)
- fastapi-endpoint-conventions
- fastapi-schema-conventions
- fastapi-testing-conventions
- fastapi-task-conventions
- alembic-migration-conventions (shared with Flask)

### Flask Skills (4)
- flask-blueprint-conventions
- flask-model-conventions
- flask-testing-conventions
- flask-task-conventions

### General Python Skills (3)
- python-testing-conventions
- python-typing-conventions
- python-project-conventions

### Infrastructure (1)
- python-deployment-conventions

### Platform Support
- Claude Code (official marketplace + source install)
- Cursor
- Codex
- OpenCode
- Gemini CLI
