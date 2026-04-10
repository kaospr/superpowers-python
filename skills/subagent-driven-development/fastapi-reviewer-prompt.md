# FastAPI Conventions Reviewer Prompt Template

Use this template when dispatching a FastAPI conventions reviewer subagent.

**Purpose:** Verify implementation follows project's FastAPI conventions

**Only dispatch for FastAPI projects, after spec compliance review passes.**

```
Task tool (superpowers:fastapi-reviewer):
  Use agent at agents/fastapi-reviewer.md

  FILES_CHANGED: [list of files from this task]
  BASE_SHA: [commit before task]
  HEAD_SHA: [current commit]
```

**FastAPI reviewer returns:** Severity-classified results:
- Conventions followed well (specific good patterns observed)
- Critical/Important/Suggestion issues with `file:line` references and idiomatic fixes
- Summary: ✅ conventions followed, or ❌ N critical, N important, N suggestions
