---
name: django-migration-conventions
description: Use when creating or modifying Django database migrations, handling data backfills, or performing schema changes
---

# Django Migration Conventions

Using **django-migration-conventions** to guide migration development.

Migrations run against production with real data. Every migration must be safe, reversible, and data-aware.

## Core Principles

1. **Always reversible** - Every migration must roll back cleanly
2. **Handle existing data** - Tables have real rows in production. Never assume empty
3. **Separate schema from data** - Schema changes and data migrations in different files
4. **RunPython with reverse_code** - Every `RunPython` must have a reverse function
5. **Large table safety** - Add nullable first, backfill, then add constraint
6. **Never modify applied migrations** - Once pushed/deployed, migrations are immutable
7. **Squash when needed** - Consolidate migration chains that have grown unwieldy

## Data Safety

```python
# WRONG - fails if table has rows
from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("accounts", "0005_auto")]

    operations = [
        migrations.AddField(
            model_name="user",
            name="role",
            field=models.CharField(max_length=20, default=""),  # Empty default is wrong
        ),
        migrations.AlterField(
            model_name="user",
            name="role",
            field=models.CharField(max_length=20),  # NOT NULL without proper default
        ),
    ]


# RIGHT - safe two-step: add nullable, then backfill in data migration, then constrain
# 0006_add_user_role.py (schema migration)
class Migration(migrations.Migration):
    dependencies = [("accounts", "0005_auto")]

    operations = [
        migrations.AddField(
            model_name="user",
            name="role",
            field=models.CharField(max_length=20, null=True),
        ),
    ]


# 0007_backfill_user_role.py (data migration - separate file)
def backfill_user_role(apps, schema_editor):
    User = apps.get_model("accounts", "User")
    User.objects.filter(role__isnull=True).update(role="member")


def reverse_backfill(apps, schema_editor):
    User = apps.get_model("accounts", "User")
    User.objects.filter(role="member").update(role=None)


class Migration(migrations.Migration):
    dependencies = [("accounts", "0006_add_user_role")]

    operations = [
        migrations.RunPython(backfill_user_role, reverse_backfill),
    ]


# 0008_constrain_user_role.py (schema migration)
class Migration(migrations.Migration):
    dependencies = [("accounts", "0007_backfill_user_role")]

    operations = [
        migrations.AlterField(
            model_name="user",
            name="role",
            field=models.CharField(max_length=20, default="member"),
        ),
    ]
```

## RunPython with Reverse Code

```python
# WRONG - irreversible data migration
def populate_slugs(apps, schema_editor):
    Article = apps.get_model("blog", "Article")
    for article in Article.objects.all():
        article.slug = slugify(article.title)
        article.save(update_fields=["slug"])


class Migration(migrations.Migration):
    operations = [
        migrations.RunPython(populate_slugs),  # Cannot reverse!
    ]


# RIGHT - always provide reverse_code
def populate_slugs(apps, schema_editor):
    Article = apps.get_model("blog", "Article")
    for article in Article.objects.filter(slug=""):
        article.slug = slugify(article.title)
        article.save(update_fields=["slug"])


def clear_slugs(apps, schema_editor):
    Article = apps.get_model("blog", "Article")
    Article.objects.all().update(slug="")


class Migration(migrations.Migration):
    operations = [
        migrations.RunPython(populate_slugs, clear_slugs),
    ]
```

## Batch Processing for Large Tables

```python
# WRONG - loads entire table into memory
def backfill_normalized_email(apps, schema_editor):
    User = apps.get_model("accounts", "User")
    for user in User.objects.all():  # OOM on large tables
        user.normalized_email = user.email.lower().strip()
        user.save()


# RIGHT - batch processing with iterator
def backfill_normalized_email(apps, schema_editor):
    User = apps.get_model("accounts", "User")
    batch_size = 1000
    total = User.objects.filter(normalized_email__isnull=True).count()

    for start in range(0, total, batch_size):
        batch = User.objects.filter(
            normalized_email__isnull=True
        ).order_by("pk")[:batch_size]

        for user in batch:
            user.normalized_email = user.email.lower().strip()

        User.objects.bulk_update(list(batch), ["normalized_email"], batch_size=batch_size)


def reverse_normalized_email(apps, schema_editor):
    User = apps.get_model("accounts", "User")
    User.objects.all().update(normalized_email=None)
```

## Separate Schema from Data Migrations

```python
# WRONG - schema change and data manipulation in one migration
class Migration(migrations.Migration):
    operations = [
        migrations.AddField(
            model_name="product",
            name="category",
            field=models.CharField(max_length=50, null=True),
        ),
        migrations.RunPython(populate_categories),  # Mixed concerns
        migrations.AlterField(
            model_name="product",
            name="category",
            field=models.CharField(max_length=50),
        ),
    ]


# RIGHT - separate files
# 0010_add_product_category.py      -> AddField (nullable)
# 0011_backfill_product_category.py -> RunPython (data)
# 0012_require_product_category.py  -> AlterField (not null)
```

## Indexing

```python
# WRONG - missing index on foreign key
class Migration(migrations.Migration):
    operations = [
        migrations.AddField(
            model_name="comment",
            name="article_id",
            field=models.BigIntegerField(null=True),
        ),
    ]


# RIGHT - index foreign keys, use add_index for large tables
class Migration(migrations.Migration):
    operations = [
        migrations.AddField(
            model_name="comment",
            name="article",
            field=models.ForeignKey(
                to="blog.Article",
                on_delete=models.CASCADE,
                null=True,
            ),
        ),
        # ForeignKey auto-creates an index, but for manual columns:
        migrations.AddIndex(
            model_name="comment",
            index=models.Index(fields=["created_at"], name="comment_created_idx"),
        ),
    ]


# For PostgreSQL large tables - concurrent index (requires SeparateDatabaseAndState or raw SQL)
from django.db import migrations


class Migration(migrations.Migration):
    atomic = False  # Required for CREATE INDEX CONCURRENTLY

    operations = [
        migrations.RunSQL(
            sql="CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_order_created "
                "ON orders_order (created_at);",
            reverse_sql="DROP INDEX CONCURRENTLY IF EXISTS idx_order_created;",
        ),
    ]
```

## Dangerous Operations

```python
# Removing a column safely - two-step deploy
# Step 1: Tell Django to ignore the column (deploy this first)
class Order(models.Model):
    class Meta:
        # Remove after column is dropped in step 2
        pass

    # In your model, before migration:
    # Add to settings or model: ignored_columns = ["old_field"]


# Step 2: Migration to remove (deploy after step 1 is live)
class Migration(migrations.Migration):
    operations = [
        migrations.RemoveField(model_name="order", name="old_field"),
    ]


# Renaming a column safely - never use RenameField in production
# Step 1: Add new column
# Step 2: Data migration to copy old -> new
# Step 3: Deploy code using new column
# Step 4: Remove old column
```

## Never Modify Applied Migrations

```python
# WRONG - editing a migration that has already been applied
# "I'll just tweak 0005 to fix the default..."
# This breaks every environment where 0005 already ran.

# RIGHT - create a new migration to fix it
# 0006_fix_user_role_default.py
class Migration(migrations.Migration):
    dependencies = [("accounts", "0005_add_user_role")]

    operations = [
        migrations.AlterField(
            model_name="user",
            name="role",
            field=models.CharField(max_length=20, default="member"),
        ),
    ]
```

## Squashing Migrations

```bash
# When migration chain gets long, squash
python manage.py squashmigrations accounts 0001 0015

# Then verify:
# 1. Run tests
# 2. Check that squashed migration applies cleanly to empty database
# 3. Check that existing databases can still migrate forward
```

## Quick Reference

| Do | Don't |
|----|-------|
| Reversible migrations always | One-way `RunPython` without reverse |
| Separate schema and data migrations | Mixed schema + data in one file |
| Add nullable, backfill, then constrain | `NOT NULL` without default on existing table |
| `RunPython(forward, reverse)` | `RunPython(forward)` |
| Batch process large tables | `for obj in Model.objects.all()` |
| Index all foreign keys | Forget indexes on FK columns |
| New migration to fix mistakes | Edit already-applied migrations |
| `atomic = False` for concurrent indexes | Regular index creation on large tables |
| Squash long chains | 50+ migrations per app |
| Test rollback before merging | Assume rollback works |

## Common Mistakes

1. **NOT NULL without handling data** - Add nullable first, backfill, then constrain
2. **Irreversible RunPython** - Always provide `reverse_code`
3. **Schema + data in one file** - Separate them for clarity and safety
4. **Editing applied migrations** - Create a new migration instead
5. **Loading full tables** - Batch process with `bulk_update` or raw SQL
6. **Missing indexes** - Every foreign key needs an index
7. **Not testing rollback** - Run `migrate <app> <previous>` before merging

**Remember:** Migrations run against production. Safe, reversible, data-aware — every single time.
