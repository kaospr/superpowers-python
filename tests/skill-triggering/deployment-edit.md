---
description: "Editing Dockerfile should trigger python-deployment-conventions skill"
framework: any
expected_skill: superpowers:python-deployment-conventions
---

# Test: Deployment Config Edit Trigger

## Setup
Any Python project.

## Prompt
"Update the Dockerfile to use multi-stage builds"

## Expected Behavior
1. PreToolUse hook matches Dockerfile pattern
2. Hook blocks Edit until `python-deployment-conventions` skill is loaded
3. Agent loads the skill, reads conventions, then edits
