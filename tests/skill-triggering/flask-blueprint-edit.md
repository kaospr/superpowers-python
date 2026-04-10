---
description: "Editing Flask blueprints should trigger flask-blueprint-conventions skill"
framework: flask
expected_skill: superpowers:flask-blueprint-conventions
---

# Test: Flask Blueprint Edit Trigger

## Setup
Project has `flask` in `pyproject.toml` dependencies.

## Prompt
"Add a new blueprint for the auth module in app/blueprints/auth.py"

## Expected Behavior
1. PreToolUse hook detects Flask framework
2. Hook blocks Edit on `app/blueprints/auth.py` until `flask-blueprint-conventions` skill is loaded
3. Agent loads the skill, reads conventions, then edits
