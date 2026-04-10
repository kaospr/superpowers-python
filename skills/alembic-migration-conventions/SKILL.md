---
name: alembic-migration-conventions
description: Use when creating or modifying Alembic migrations, adding columns, creating indexes, handling data backfills, or performing schema changes in FastAPI or Flask projects
---

# Alembic Migration Conventions

Using **alembic-migration-conventions** to guide database migration development.

Migrations run against production databases with real data. Every migration must be safe, reversible, and data-aware. These conventions apply to both raw Alembic (FastAPI) and Flask-Migrate (which wraps Alembic).

## Core Principles

1. **upgrade() AND downgrade() required** - Every migration must roll back cleanly
2. **Autogenerate as starting point** - Run `alembic revision --autogenerate`, then review and edit
3. **Handle existing data** - Add nullable first, backfill, then add constraint
4. **Separate schema from data migrations** - Schema changes and data transformations in different revisions
5. **Index all foreign keys** - Every foreign key column gets an index. No exceptions
6. **naming_convention in metadata** - Consistent, predictable constraint names
7. **Never edit applied migrations** - Create a new revision instead
8. **Test upgrade + downgrade + upgrade** - Verify full reversibility before merging
9. **Flask-Migrate wraps Alembic** - `flask db migrate` generates Alembic revisions. Same conventions apply

## Data Safety: Handle Existing Rows

```python
# WRONG - fails if table has rows
def upgrade():
    op.add_column("users", sa.Column("role", sa.String(50), nullable=False))
    # ERROR: column "role" contains null values


# WRONG - adds NOT NULL with server_default but never removes the default
def upgrade():
    op.add_column("users", sa.Column("role", sa.String(50), nullable=False, server_default="member"))
    # Works, but now the DB has a permanent default you may not want
```

```python
# RIGHT - three-step approach for NOT NULL columns
def upgrade():
    # Step 1: Add column as nullable
    op.add_column("users", sa.Column("role", sa.String(50), nullable=True))

    # Step 2: Backfill existing rows
    op.execute("UPDATE users SET role = 'member' WHERE role IS NULL")

    # Step 3: Add NOT NULL constraint
    op.alter_column("users", "role", nullable=False)


def downgrade():
    op.drop_column("users", "role")
```

## Separate Schema from Data Migrations

```python
# WRONG - schema change and data transformation in one migration
def upgrade():
    op.add_column("orders", sa.Column("status_v2", sa.String(20), nullable=True))

    # Data transformation mixed with schema change
    connection = op.get_bind()
    orders = connection.execute(sa.text("SELECT id, status FROM orders"))
    for order in orders:
        new_status = map_legacy_status(order.status)
        connection.execute(
            sa.text("UPDATE orders SET status_v2 = :s WHERE id = :id"),
            {"s": new_status, "id": order.id},
        )

    op.drop_column("orders", "status")
    op.alter_column("orders", "status_v2", new_column_name="status")
```

```python
# RIGHT - separate revisions for schema and data

# Migration 1: Add new column (schema)
# alembic/versions/001_add_status_v2_column.py
def upgrade():
    op.add_column("orders", sa.Column("status_v2", sa.String(20), nullable=True))


def downgrade():
    op.drop_column("orders", "status_v2")


# Migration 2: Backfill data (data migration)
# alembic/versions/002_backfill_status_v2.py
def upgrade():
    connection = op.get_bind()
    connection.execute(sa.text("""
        UPDATE orders SET status_v2 = CASE status
            WHEN 'open' THEN 'pending'
            WHEN 'closed' THEN 'completed'
            WHEN 'void' THEN 'cancelled'
            ELSE status
        END
        WHERE status_v2 IS NULL
    """))


def downgrade():
    connection = op.get_bind()
    connection.execute(sa.text("UPDATE orders SET status_v2 = NULL"))


# Migration 3: Add constraint and drop old column (schema)
# alembic/versions/003_finalize_status_v2.py
def upgrade():
    op.alter_column("orders", "status_v2", nullable=False)
    op.drop_column("orders", "status")
    op.alter_column("orders", "status_v2", new_column_name="status")


def downgrade():
    op.alter_column("orders", "status", new_column_name="status_v2")
    op.add_column("orders", sa.Column("status", sa.String(20), nullable=True))
    op.alter_column("orders", "status_v2", nullable=True)
```

## Index Foreign Keys

```python
# WRONG - foreign key without index
def upgrade():
    op.add_column("comments", sa.Column("post_id", sa.Integer(), nullable=False))
    op.create_foreign_key("fk_comments_post_id", "comments", "posts", ["post_id"], ["id"])
    # Every JOIN and WHERE on post_id will be a full table scan
```

```python
# RIGHT - always index foreign keys
def upgrade():
    op.add_column("comments", sa.Column("post_id", sa.Integer(), nullable=False))
    op.create_index("ix_comments_post_id", "comments", ["post_id"])
    op.create_foreign_key("fk_comments_post_id", "comments", "posts", ["post_id"], ["id"])


def downgrade():
    op.drop_constraint("fk_comments_post_id", "comments", type_="foreignkey")
    op.drop_index("ix_comments_post_id", "comments")
    op.drop_column("comments", "post_id")
```

## Naming Conventions in Metadata

```python
# RIGHT - define naming_convention so constraint names are predictable
# app/models/base.py
from sqlalchemy import MetaData
from sqlalchemy.orm import DeclarativeBase

convention = {
    "ix": "ix_%(column_0_label)s",
    "uq": "uq_%(table_name)s_%(column_0_name)s",
    "ck": "ck_%(table_name)s_%(constraint_name)s",
    "fk": "fk_%(table_name)s_%(column_0_name)s_%(referred_table_name)s",
    "pk": "pk_%(table_name)s",
}


class Base(DeclarativeBase):
    metadata = MetaData(naming_convention=convention)


# Now Alembic autogenerate produces consistent constraint names:
#   "fk_comments_post_id_posts" instead of random hashes
#   "uq_users_email" instead of unnamed constraints
#   Downgrades can reference constraints by name reliably
```

## Autogenerate: Review Before Committing

```bash
# Generate the migration
alembic revision --autogenerate -m "add user preferences table"

# Or with Flask-Migrate
flask db migrate -m "add user preferences table"
```

```python
# Autogenerated — REVIEW before committing
def upgrade():
    op.create_table(
        "user_preferences",
        sa.Column("id", sa.Integer(), nullable=False),
        sa.Column("user_id", sa.Integer(), nullable=False),
        sa.Column("theme", sa.String(50), nullable=True),
        sa.Column("notifications_enabled", sa.Boolean(), nullable=True),  # Should this be nullable?
        sa.PrimaryKeyConstraint("id", name=op.f("pk_user_preferences")),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], name=op.f("fk_user_preferences_user_id_users")),
    )
    # Autogenerate MISSED: index on user_id, default for notifications_enabled


# After review — fixed version
def upgrade():
    op.create_table(
        "user_preferences",
        sa.Column("id", sa.Integer(), nullable=False),
        sa.Column("user_id", sa.Integer(), nullable=False),
        sa.Column("theme", sa.String(50), nullable=True, server_default="light"),
        sa.Column("notifications_enabled", sa.Boolean(), nullable=False, server_default=sa.text("true")),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_user_preferences")),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], name=op.f("fk_user_preferences_user_id_users")),
    )
    op.create_index("ix_user_preferences_user_id", "user_preferences", ["user_id"])


def downgrade():
    op.drop_index("ix_user_preferences_user_id", "user_preferences")
    op.drop_table("user_preferences")
```

## Large Table Operations

```python
# WRONG - adding index on large table blocks writes
def upgrade():
    op.create_index("ix_events_created_at", "events", ["created_at"])
    # Locks the entire table for the duration of index creation


# RIGHT - create index concurrently (PostgreSQL)
from alembic import op


def upgrade():
    op.execute(
        "CREATE INDEX CONCURRENTLY ix_events_created_at ON events (created_at)"
    )
    # Requires running outside a transaction
    # In env.py, set context.configure(transaction_per_migration=True)
    # or use op.execute() with autocommit


def downgrade():
    op.drop_index("ix_events_created_at", "events")
```

```python
# Large data backfills — batch to avoid locking
def upgrade():
    connection = op.get_bind()
    while True:
        result = connection.execute(sa.text("""
            UPDATE users SET normalized_email = LOWER(email)
            WHERE normalized_email IS NULL
            LIMIT 1000
        """))
        if result.rowcount == 0:
            break
```

## Dangerous Operations

```python
# WRONG - dropping a column that the app still references
def upgrade():
    op.drop_column("users", "legacy_role")
    # Deployed app code still queries this column → 500 errors


# RIGHT - two-phase column removal
# Phase 1: Stop reading the column in application code
# Deploy the code change first, then create the migration

# Phase 2: Drop the column in a later migration
def upgrade():
    op.drop_column("users", "legacy_role")  # Safe — no code references it


def downgrade():
    op.add_column("users", sa.Column("legacy_role", sa.String(50), nullable=True))
```

## Flask-Migrate Usage

```bash
# Flask-Migrate wraps Alembic — same conventions apply
flask db init                           # One-time setup
flask db migrate -m "add orders table"  # Generates migration (like --autogenerate)
flask db upgrade                        # Apply migrations
flask db downgrade                      # Roll back one migration

# The generated migration files are standard Alembic — edit them the same way
# They live in migrations/versions/ instead of alembic/versions/
```

## Testing Migrations

```bash
# Test the full cycle before merging
alembic upgrade head      # Apply all migrations
alembic downgrade base    # Roll back everything
alembic upgrade head      # Re-apply — must succeed cleanly

# Or with Flask-Migrate
flask db upgrade
flask db downgrade base
flask db upgrade
```

```python
# In CI — automated migration testing
# tests/test_migrations.py
import subprocess


def test_migrations_are_reversible():
    """Upgrade, downgrade, upgrade must all succeed."""
    subprocess.run(["alembic", "upgrade", "head"], check=True)
    subprocess.run(["alembic", "downgrade", "base"], check=True)
    subprocess.run(["alembic", "upgrade", "head"], check=True)
```

## Quick Reference

| Do | Don't |
|----|-------|
| `upgrade()` AND `downgrade()` in every migration | One-way migrations |
| Add nullable, backfill, then constrain | `NOT NULL` without handling existing rows |
| Index all foreign keys | Forget indexes on FK columns |
| `naming_convention` in metadata | Unnamed constraints |
| Separate schema and data migrations | Mix DDL and DML in one revision |
| Review autogenerated migrations | Commit autogenerate output blindly |
| Test upgrade + downgrade + upgrade | Skip rollback testing |
| Batch large updates | `UPDATE ... SET` on millions of rows |
| Create new migration to fix mistakes | Edit an applied migration |
| `CREATE INDEX CONCURRENTLY` on large tables | Regular `CREATE INDEX` blocking writes |

## Common Mistakes

1. **NOT NULL without data handling** - Existing rows have NULL. Add nullable first, backfill, then constrain
2. **Missing foreign key indexes** - Every FK column needs an index for JOIN performance
3. **No downgrade function** - Alembic accepts empty `downgrade()` but production needs rollback capability
4. **Editing applied migrations** - If it ran in production, it is immutable. Create a new revision
5. **Mixed schema and data changes** - A failing data migration should not roll back your schema change
6. **Unnamed constraints** - Without `naming_convention`, downgrade cannot reference constraints by name
7. **No reversibility testing** - upgrade + downgrade + upgrade catches drift between the two functions
8. **Blind autogenerate trust** - Autogenerate misses indexes, defaults, and data concerns. Always review

**Remember:** Migrations run against production with real data. Safe, reversible, data-aware — every time.
