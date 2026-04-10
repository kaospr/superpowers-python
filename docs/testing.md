# Testing Superpowers Python

## Test Structure

```
tests/
├── claude-code/              # Claude Code integration tests
├── explicit-skill-requests/  # Tests for user-triggered skill loading
├── skill-triggering/         # Tests for auto-trigger on file patterns
└── subagent-driven-dev/      # Subagent workflow tests
```

## Running Tests

Tests verify that:
1. Skills trigger correctly when editing specific file types
2. Framework detection identifies Django, FastAPI, and Flask
3. Multi-framework detection works for monorepos
4. The deny-until-skill-loaded pattern blocks and unblocks correctly
5. Reviewer agents load the correct convention skills

## Test Scenarios

### Skill Triggering

Each test provides a prompt that should trigger automatic skill loading:

- Edit `app/views.py` in a Django project → triggers `django-view-conventions`
- Edit `app/routes/users.py` in a FastAPI project → triggers `fastapi-endpoint-conventions`
- Edit `app/blueprints/auth.py` in a Flask project → triggers `flask-blueprint-conventions`
- Edit `Dockerfile` in any Python project → triggers `python-deployment-conventions`

### Framework Detection

- Single-framework projects: detect Django, FastAPI, or Flask correctly
- Multi-framework projects: detect the right framework per subdirectory
- No-framework projects: only apply general Python skills

### Explicit Skill Requests

Users can always load a skill explicitly:
```
Skill(skill: "superpowers:django-model-conventions")
```

This should work regardless of framework detection.
