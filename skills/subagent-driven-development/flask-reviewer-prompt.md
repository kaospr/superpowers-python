# Flask Conventions Reviewer Prompt Template

Use this template when dispatching a Flask conventions reviewer subagent.

**Purpose:** Verify implementation follows project's Flask conventions

**Only dispatch for Flask projects, after spec compliance review passes.**

```
Task tool (superpowers:flask-reviewer):
  Use agent at agents/flask-reviewer.md

  FILES_CHANGED: [list of files from this task]
  BASE_SHA: [commit before task]
  HEAD_SHA: [current commit]
```

**Flask reviewer returns:** Severity-classified results:
- Conventions followed well (specific good patterns observed)
- Critical/Important/Suggestion issues with `file:line` references and idiomatic fixes
- Summary: ✅ conventions followed, or ❌ N critical, N important, N suggestions
