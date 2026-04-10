# Django Conventions Reviewer Prompt Template

Use this template when dispatching a Django conventions reviewer subagent.

**Purpose:** Verify implementation follows project's Django conventions

**Only dispatch for Django projects, after spec compliance review passes.**

```
Task tool (superpowers:django-reviewer):
  Use agent at agents/django-reviewer.md

  FILES_CHANGED: [list of files from this task]
  BASE_SHA: [commit before task]
  HEAD_SHA: [current commit]
```

**Django reviewer returns:** Severity-classified results:
- Conventions followed well (specific good patterns observed)
- Critical/Important/Suggestion issues with `file:line` references and idiomatic fixes
- Summary: ✅ conventions followed, or ❌ N critical, N important, N suggestions
