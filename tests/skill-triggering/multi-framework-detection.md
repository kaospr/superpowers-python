---
description: "Monorepo with Django and FastAPI should detect correct framework per directory"
framework: multi
expected_skills:
  - superpowers:django-model-conventions
  - superpowers:fastapi-endpoint-conventions
---

# Test: Multi-Framework Detection

## Setup
Monorepo structure:
```
project/
├── admin/          # Django (has manage.py)
│   ├── manage.py
│   └── app/
│       └── models.py
├── api/            # FastAPI (main.py imports fastapi)
│   ├── main.py
│   └── routes/
│       └── users.py
└── pyproject.toml
```

## Prompt
"Add a field to admin/app/models.py and a new route to api/routes/users.py"

## Expected Behavior
1. Editing `admin/app/models.py` → hook requires `django-model-conventions`
2. Editing `api/routes/users.py` → hook requires `fastapi-endpoint-conventions`
3. Each file triggers the correct framework's skill
