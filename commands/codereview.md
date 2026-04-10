---
description: "Run three-stage code review: spec compliance, Python conventions (if Django/FastAPI/Flask), code quality"
---

# Three-Stage Code Review

Run the full review pipeline on recent changes.

## Step 1: Gather Context

Determine what to review:
- If user specified files/commits: use those
- Otherwise: review changes since last review or last commit

Get git SHAs:
```bash
git log --oneline -5  # Find BASE_SHA and HEAD_SHA
git diff --name-only BASE_SHA HEAD_SHA  # Files changed
```

## Step 2: Spec Compliance Review

Dispatch spec reviewer using prompt template from `skills/subagent-driven-development/spec-reviewer-prompt.md`:

```
Task tool (general-purpose):
  description: "Review spec compliance"
  prompt: [Use template, fill in requirements and changes]
```

**If issues found:** Report and stop. User must fix before continuing.

## Step 3: Python Conventions Review (Framework-specific)

Detect which Python framework is in use:
- **Django**: look for `manage.py`, `settings.py`, or `django` in dependencies
- **FastAPI**: look for `fastapi` in dependencies or imports
- **Flask**: look for `flask` in dependencies or imports

Dispatch the appropriate reviewer:

**Django project:**
```
Task tool (superpowers:django-reviewer):
  Use agent at agents/django-reviewer.md
  FILES_CHANGED: [list]
  BASE_SHA: [sha]
  HEAD_SHA: [sha]
```

**FastAPI project:**
```
Task tool (superpowers:fastapi-reviewer):
  Use agent at agents/fastapi-reviewer.md
  FILES_CHANGED: [list]
  BASE_SHA: [sha]
  HEAD_SHA: [sha]
```

**Flask project:**
```
Task tool (superpowers:flask-reviewer):
  Use agent at agents/flask-reviewer.md
  FILES_CHANGED: [list]
  BASE_SHA: [sha]
  HEAD_SHA: [sha]
```

**If violations found:** Report and stop. User must fix before continuing.

## Step 4: Code Quality Review

Dispatch code quality reviewer using agent at `agents/code-reviewer.md`:

```
Task tool (superpowers:code-reviewer):
  Use agent at agents/code-reviewer.md
  FILES_CHANGED: [list]
  BASE_SHA: [sha]
  HEAD_SHA: [sha]
```

## Step 5: Run Tests (if available)

Run the project's test suite. Can run in parallel with review agents.

Check for test runner in order:
1. `pytest` (preferred)
2. `python -m pytest`
3. `python manage.py test` (Django fallback)
4. Custom CI script if documented

If tests fail, stop and report.

## Step 6: Report

Summarize all review results:
- ✅ Spec compliance: [passed/issues]
- ✅ Python conventions: [passed/skipped/issues] (framework: Django/FastAPI/Flask)
- ✅ Code quality: [passed/issues]
- ✅ Tests: [passed/skipped/failed]

If all passed: "Ready for merge/PR"
If any failed: List issues with file:line references
