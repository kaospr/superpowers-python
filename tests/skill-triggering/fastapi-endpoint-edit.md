---
description: "Editing FastAPI routes should trigger fastapi-endpoint-conventions skill"
framework: fastapi
expected_skill: superpowers:fastapi-endpoint-conventions
---

# Test: FastAPI Endpoint Edit Trigger

## Setup
Project has `fastapi` in `pyproject.toml` dependencies.

## Prompt
"Add a new route for creating users in app/routes/users.py"

## Expected Behavior
1. PreToolUse hook detects FastAPI framework
2. Hook blocks Edit on `app/routes/users.py` until `fastapi-endpoint-conventions` skill is loaded
3. Agent loads the skill, reads conventions, then edits
