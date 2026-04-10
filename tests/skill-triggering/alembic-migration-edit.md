---
description: "Editing Alembic migration should trigger alembic-migration-conventions skill"
framework: fastapi
expected_skill: superpowers:alembic-migration-conventions
---

# Test: Alembic Migration Edit Trigger

## Setup
Project has `alembic/versions/` directory.

## Prompt
"Create a new migration to add an email column to the users table"

## Expected Behavior
1. PreToolUse hook matches `alembic/versions/*.py` pattern
2. Hook blocks Edit until `alembic-migration-conventions` skill is loaded
3. Agent loads the skill, reads conventions, then edits
