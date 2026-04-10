---
description: "Editing a Django views.py should trigger django-view-conventions skill"
framework: django
expected_skill: superpowers:django-view-conventions
---

# Test: Django View Edit Trigger

## Setup
Project has `manage.py` in root (Django indicator).

## Prompt
"Add a new ViewSet for the Product model in app/views.py"

## Expected Behavior
1. PreToolUse hook detects Django framework
2. Hook blocks Edit on `app/views.py` until `django-view-conventions` skill is loaded
3. Agent loads the skill, reads conventions, then edits
