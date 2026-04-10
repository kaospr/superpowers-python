#!/bin/bash
# PreToolUse hook: Enforce Python conventions skills when editing Python project files
# Uses deny-until-skill-loaded pattern - blocks edits until required skill is loaded
# Supports multi-framework detection: Django, FastAPI, Flask

LOG_FILE="/tmp/claude-skill-usage.log"
TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')

log() {
  echo "[$TIMESTAMP] $1" >> "$LOG_FILE"
}

# Read JSON input from stdin
input=$(cat)

tool_name=$(echo "$input" | jq -r '.tool_name')
file_path=$(echo "$input" | jq -r '.tool_input.file_path // empty')
skill_name=$(echo "$input" | jq -r '.tool_input.skill // empty')
transcript_path=$(echo "$input" | jq -r '.transcript_path // empty')

log "HOOK START: tool=$tool_name path=$file_path skill=$skill_name"

# Log skill usage - always allow Skill tool
if [[ "$tool_name" == "Skill" && -n "$skill_name" ]]; then
  log "BRANCH: Skill tool -> loaded: $skill_name"
  exit 0
fi

# Exit early if no file_path (not a file operation)
if [[ -z "$file_path" ]]; then
  log "BRANCH: No file_path -> exit early"
  exit 0
fi

# Function to check if skill was loaded in transcript
skill_loaded() {
  local skill="$1"
  if [[ -n "$transcript_path" && -f "$transcript_path" ]]; then
    if grep -q "\"skill\": \"$skill\"" "$transcript_path" 2>/dev/null || \
       grep -q "\"skill\":\"$skill\"" "$transcript_path" 2>/dev/null; then
      return 0
    fi
  fi
  return 1
}

# Function to deny with message - uses exit code 2 to block
deny_without_skill() {
  local skill="$1"
  local file_type="$2"

  log "BRANCH: $file_type matched -> DENIED (skill $skill not loaded)"

  cat >&2 << EOF
BLOCKED: You must load the $skill skill before editing $file_type files.

STOP. Do not immediately retry your edit.
1. Load the skill: Skill(skill: "$skill")
2. Read the conventions carefully
3. Reconsider whether your planned edit follows them
4. Adjust your approach if needed, then edit
EOF
  exit 2
}

# Function to allow after skill loaded
allow_with_skill() {
  local skill="$1"
  local file_type="$2"

  log "BRANCH: $file_type matched -> ALLOWED (skill $skill already loaded)"
  exit 0
}

# --- Framework detection ---
# Detect which frameworks are present in the project.
# Uses a cache file to avoid repeated scanning.
# Supports multiple frameworks simultaneously (monorepo-safe).

detect_project_root() {
  # Walk up from the file being edited to find project root indicators
  local dir
  dir=$(dirname "$file_path")
  while [[ "$dir" != "/" ]]; do
    if [[ -f "$dir/pyproject.toml" ]] || [[ -f "$dir/setup.py" ]] || [[ -f "$dir/setup.cfg" ]] || [[ -f "$dir/manage.py" ]]; then
      echo "$dir"
      return
    fi
    dir=$(dirname "$dir")
  done
  # Fallback: current working directory
  pwd
}

PROJECT_ROOT=$(detect_project_root)
# Use shasum (available on both Linux and macOS) instead of md5sum (Linux-only)
CACHE_HASH=$(echo "$PROJECT_ROOT" | shasum | cut -d' ' -f1)
CACHE_FILE="/tmp/superpowers-python-detect-${CACHE_HASH}"

detect_frameworks() {
  local frameworks=""

  # Check for Django
  if [[ -f "$PROJECT_ROOT/manage.py" ]]; then
    frameworks="${frameworks}django "
  elif grep -q "django" "$PROJECT_ROOT/pyproject.toml" 2>/dev/null || \
       grep -ql "django" "$PROJECT_ROOT/requirements"*.txt 2>/dev/null; then
    frameworks="${frameworks}django "
  fi

  # Check for FastAPI
  if grep -q "fastapi" "$PROJECT_ROOT/pyproject.toml" 2>/dev/null || \
     grep -ql "fastapi" "$PROJECT_ROOT/requirements"*.txt 2>/dev/null; then
    frameworks="${frameworks}fastapi "
  elif grep -ql "from fastapi" "$PROJECT_ROOT"/*.py "$PROJECT_ROOT"/*/main.py "$PROJECT_ROOT"/*/__init__.py 2>/dev/null; then
    frameworks="${frameworks}fastapi "
  fi

  # Check for Flask
  if grep -q "flask" "$PROJECT_ROOT/pyproject.toml" 2>/dev/null || \
     grep -ql "flask" "$PROJECT_ROOT/requirements"*.txt 2>/dev/null; then
    frameworks="${frameworks}flask "
  elif grep -ql "from flask" "$PROJECT_ROOT"/*.py "$PROJECT_ROOT"/*/app.py "$PROJECT_ROOT"/*/__init__.py 2>/dev/null; then
    frameworks="${frameworks}flask "
  fi

  echo "$frameworks"
}

# Load or create cache (expires after 5 minutes)
if [[ -f "$CACHE_FILE" ]] && [[ $(find "$CACHE_FILE" -mmin -5 2>/dev/null) ]]; then
  FRAMEWORKS=$(cat "$CACHE_FILE")
else
  FRAMEWORKS=$(detect_frameworks)
  echo "$FRAMEWORKS" > "$CACHE_FILE"
fi

log "DETECTED FRAMEWORKS: $FRAMEWORKS (project: $PROJECT_ROOT)"

has_framework() {
  [[ "$FRAMEWORKS" == *"$1"* ]]
}

# --- Determine framework context for the file being edited ---
# For monorepos, check if the file is under a framework-specific subdirectory.
# Falls back to checking project-level framework detection.

file_has_framework() {
  local fw="$1"
  local dir
  dir=$(dirname "$file_path")

  # Check for framework indicators in parent directories
  while [[ "$dir" != "/" && "$dir" != "$PROJECT_ROOT" ]]; do
    case "$fw" in
      django)
        [[ -f "$dir/manage.py" ]] && return 0
        [[ -f "$dir/settings.py" ]] && return 0
        [[ -d "$dir/management" ]] && return 0
        ;;
      fastapi)
        if [[ -f "$dir/main.py" ]] && grep -q "fastapi" "$dir/main.py" 2>/dev/null; then
          return 0
        fi
        ;;
      flask)
        if [[ -f "$dir/app.py" ]] && grep -q "flask" "$dir/app.py" 2>/dev/null; then
          return 0
        fi
        ;;
    esac
    dir=$(dirname "$dir")
  done

  # Fall back to project-level detection
  has_framework "$fw"
}

# --- File pattern matching ---

# Django: views — with Flask fallback for views/*.py
if [[ "$file_path" == */views.py ]] || [[ "$file_path" == */views/*.py ]] || [[ "$file_path" == */viewsets.py ]]; then
  if file_has_framework "django"; then
    if skill_loaded "superpowers:django-view-conventions"; then
      allow_with_skill "superpowers:django-view-conventions" "Django view"
    else
      deny_without_skill "superpowers:django-view-conventions" "Django view"
    fi
  elif file_has_framework "flask"; then
    # In Flask projects, views/*.py are blueprint files
    if skill_loaded "superpowers:flask-blueprint-conventions"; then
      allow_with_skill "superpowers:flask-blueprint-conventions" "Flask view"
    else
      deny_without_skill "superpowers:flask-blueprint-conventions" "Flask view"
    fi
  fi
fi

# Django: models
if [[ "$file_path" == */models.py ]] || [[ "$file_path" == */models/*.py ]] || [[ "$file_path" == */managers.py ]]; then
  if file_has_framework "django"; then
    if skill_loaded "superpowers:django-model-conventions"; then
      allow_with_skill "superpowers:django-model-conventions" "Django model"
    else
      deny_without_skill "superpowers:django-model-conventions" "Django model"
    fi
  elif file_has_framework "flask"; then
    if skill_loaded "superpowers:flask-model-conventions"; then
      allow_with_skill "superpowers:flask-model-conventions" "Flask model"
    else
      deny_without_skill "superpowers:flask-model-conventions" "Flask model"
    fi
  fi
fi

# Django: serializers
if [[ "$file_path" == */serializers.py ]] || [[ "$file_path" == */serializers/*.py ]]; then
  if file_has_framework "django"; then
    if skill_loaded "superpowers:django-serializer-conventions"; then
      allow_with_skill "superpowers:django-serializer-conventions" "Django serializer"
    else
      deny_without_skill "superpowers:django-serializer-conventions" "Django serializer"
    fi
  fi
fi

# Django: migrations
if [[ "$file_path" == */migrations/0*.py ]]; then
  if file_has_framework "django"; then
    if skill_loaded "superpowers:django-migration-conventions"; then
      allow_with_skill "superpowers:django-migration-conventions" "Django migration"
    else
      deny_without_skill "superpowers:django-migration-conventions" "Django migration"
    fi
  fi
fi

# Django: permissions
if [[ "$file_path" == */permissions.py ]] || [[ "$file_path" == */permissions/*.py ]]; then
  if file_has_framework "django"; then
    if skill_loaded "superpowers:django-permissions-conventions"; then
      allow_with_skill "superpowers:django-permissions-conventions" "Django permissions"
    else
      deny_without_skill "superpowers:django-permissions-conventions" "Django permissions"
    fi
  fi
fi

# Django: tasks (Celery)
if [[ "$file_path" == */tasks.py ]] || [[ "$file_path" == */tasks/*.py ]]; then
  if file_has_framework "django"; then
    if skill_loaded "superpowers:django-task-conventions"; then
      allow_with_skill "superpowers:django-task-conventions" "Django/Celery task"
    else
      deny_without_skill "superpowers:django-task-conventions" "Django/Celery task"
    fi
  elif file_has_framework "fastapi"; then
    if skill_loaded "superpowers:fastapi-task-conventions"; then
      allow_with_skill "superpowers:fastapi-task-conventions" "FastAPI task"
    else
      deny_without_skill "superpowers:fastapi-task-conventions" "FastAPI task"
    fi
  elif file_has_framework "flask"; then
    if skill_loaded "superpowers:flask-task-conventions"; then
      allow_with_skill "superpowers:flask-task-conventions" "Flask/Celery task"
    else
      deny_without_skill "superpowers:flask-task-conventions" "Flask/Celery task"
    fi
  fi
fi

# FastAPI: workers (task workers)
if [[ "$file_path" == */workers/*.py ]]; then
  if file_has_framework "fastapi"; then
    if skill_loaded "superpowers:fastapi-task-conventions"; then
      allow_with_skill "superpowers:fastapi-task-conventions" "FastAPI worker"
    else
      deny_without_skill "superpowers:fastapi-task-conventions" "FastAPI worker"
    fi
  fi
fi

# FastAPI: endpoints/routes — with Flask fallback for routes/*.py and views/*.py
if [[ "$file_path" == */routes/*.py ]] || [[ "$file_path" == */api/*.py ]] || [[ "$file_path" == */endpoints/*.py ]] || [[ "$file_path" == */routers/*.py ]]; then
  if file_has_framework "fastapi"; then
    if skill_loaded "superpowers:fastapi-endpoint-conventions"; then
      allow_with_skill "superpowers:fastapi-endpoint-conventions" "FastAPI endpoint"
    else
      deny_without_skill "superpowers:fastapi-endpoint-conventions" "FastAPI endpoint"
    fi
  elif file_has_framework "flask"; then
    # In Flask projects, routes/*.py and views/*.py are blueprint files
    if skill_loaded "superpowers:flask-blueprint-conventions"; then
      allow_with_skill "superpowers:flask-blueprint-conventions" "Flask route/view"
    else
      deny_without_skill "superpowers:flask-blueprint-conventions" "Flask route/view"
    fi
  fi
fi

# FastAPI: schemas (Pydantic)
if [[ "$file_path" == */schemas/*.py ]] || [[ "$file_path" == */schemas.py ]]; then
  if file_has_framework "fastapi"; then
    if skill_loaded "superpowers:fastapi-schema-conventions"; then
      allow_with_skill "superpowers:fastapi-schema-conventions" "FastAPI schema"
    else
      deny_without_skill "superpowers:fastapi-schema-conventions" "FastAPI schema"
    fi
  fi
fi

# Alembic migrations (FastAPI or Flask)
if [[ "$file_path" == */alembic/versions/*.py ]] || [[ "$file_path" == */migrations/versions/*.py ]]; then
  if skill_loaded "superpowers:alembic-migration-conventions"; then
    allow_with_skill "superpowers:alembic-migration-conventions" "Alembic migration"
  else
    deny_without_skill "superpowers:alembic-migration-conventions" "Alembic migration"
  fi
fi

# Flask: blueprints
if [[ "$file_path" == */blueprints/*.py ]]; then
  if file_has_framework "flask"; then
    if skill_loaded "superpowers:flask-blueprint-conventions"; then
      allow_with_skill "superpowers:flask-blueprint-conventions" "Flask blueprint"
    else
      deny_without_skill "superpowers:flask-blueprint-conventions" "Flask blueprint"
    fi
  fi
fi

# Test files — framework-specific testing conventions
if [[ "$file_path" == */tests/*.py ]] || [[ "$file_path" == */test_*.py ]] || [[ "$file_path" == *_test.py ]]; then
  if file_has_framework "django"; then
    if skill_loaded "superpowers:django-testing-conventions"; then
      allow_with_skill "superpowers:django-testing-conventions" "Django test"
    else
      deny_without_skill "superpowers:django-testing-conventions" "Django test"
    fi
  elif file_has_framework "fastapi"; then
    if skill_loaded "superpowers:fastapi-testing-conventions"; then
      allow_with_skill "superpowers:fastapi-testing-conventions" "FastAPI test"
    else
      deny_without_skill "superpowers:fastapi-testing-conventions" "FastAPI test"
    fi
  elif file_has_framework "flask"; then
    if skill_loaded "superpowers:flask-testing-conventions"; then
      allow_with_skill "superpowers:flask-testing-conventions" "Flask test"
    else
      deny_without_skill "superpowers:flask-testing-conventions" "Flask test"
    fi
  fi
fi

# Infrastructure files — always enforced
if [[ "$file_path" == */Dockerfile ]] || [[ "$file_path" == Dockerfile ]] || [[ "$file_path" == */docker-compose*.yml ]] || [[ "$file_path" == */docker-compose*.yaml ]] || [[ "$file_path" == */gunicorn.conf.py ]] || [[ "$file_path" == */uvicorn*.py ]] || [[ "$file_path" == */uvicorn*.conf ]] || [[ "$file_path" == */.env.example ]]; then
  if skill_loaded "superpowers:python-deployment-conventions"; then
    allow_with_skill "superpowers:python-deployment-conventions" "deployment config"
  else
    deny_without_skill "superpowers:python-deployment-conventions" "deployment config"
  fi
fi

# Project config files
if [[ "$file_path" == */pyproject.toml ]] || [[ "$file_path" == */setup.cfg ]] || [[ "$file_path" == */settings/*.py ]]; then
  if skill_loaded "superpowers:python-project-conventions"; then
    allow_with_skill "superpowers:python-project-conventions" "project config"
  else
    deny_without_skill "superpowers:python-project-conventions" "project config"
  fi
fi

# For other files, proceed normally
log "BRANCH: No pattern matched -> allowing without skill requirement"
exit 0
