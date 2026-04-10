---
name: flask-task-conventions
description: Use when creating or modifying Celery tasks in Flask applications, implementing async processing, or designing for idempotency and retries
---

# Flask/Celery Task Conventions

Using **flask-task-conventions** to guide Celery task development in Flask applications.

Tasks are thin dispatchers. They find a record, call a method on it, and finish -- nothing more.

## Core Principles

1. **Idempotent** - Tasks MUST be safe to run multiple times. Celery retries happen
2. **Thin** - Tasks orchestrate, they do not implement. Delegate to models or services
3. **Pass IDs, not objects** - `process_order.delay(order.id)` not `process_order.delay(order)`
4. **Flask app context** - Tasks need app context to access db, config. Use ContextTask or explicit push
5. **bind=True for retries** - `@celery.task(bind=True)` gives `self` for `self.retry()`
6. **Let errors raise** - Do not silently swallow exceptions. Fix root causes
7. **Never import app directly** - Use `current_app` or configure Celery with the factory pattern

## Celery with Flask App Factory

```python
# WRONG - importing app directly, no app context
from myapp import app
from myapp.extensions import db, celery

@celery.task
def send_welcome_email(user_id):
    user = User.query.get(user_id)  # Fails: no app context
    send_email(user.email, "Welcome!")
```

```python
# RIGHT - Celery configured through app factory
# myapp/extensions.py
from celery import Celery

celery = Celery()


# myapp/__init__.py
def create_app(config_class="myapp.config.ProductionConfig"):
    app = Flask(__name__)
    app.config.from_object(config_class)

    configure_celery(app)
    # ... register blueprints, extensions ...
    return app


def configure_celery(app):
    celery.conf.update(app.config)

    class ContextTask(celery.Task):
        """Ensure every task runs inside the Flask app context."""
        def __call__(self, *args, **kwargs):
            with app.app_context():
                return self.run(*args, **kwargs)

    celery.Task = ContextTask


# myapp/celery_worker.py - entry point for `celery -A myapp.celery_worker worker`
from myapp import create_app
from myapp.extensions import celery

app = create_app()
```

## Idempotent Tasks

```python
# WRONG - doubles credits on retry
@celery.task
def grant_signup_bonus(user_id):
    user = User.query.get(user_id)
    user.credits += 500
    db.session.commit()


# RIGHT - idempotent with state check
@celery.task
def grant_signup_bonus(user_id):
    user = db.session.get(User, user_id)
    if user is None:
        return  # Record deleted between enqueue and execution

    bonus = SignupBonus.query.filter_by(user_id=user_id).first()
    if bonus is not None:
        return  # Already granted, safe to skip

    user.grant_signup_bonus()
    db.session.commit()
```

## Thin Tasks

```python
# WRONG - fat task with business logic
@celery.task
def process_order(order_id):
    order = db.session.get(Order, order_id)
    if order.status != "pending":
        return

    for item in order.items:
        product = item.product
        if product.stock < item.quantity:
            order.status = "failed"
            db.session.commit()
            return
        product.stock -= item.quantity

    stripe.Charge.create(
        amount=order.total,
        currency="usd",
        source=order.payment_token,
    )
    order.status = "fulfilled"

    send_email(
        to=order.user.email,
        subject=f"Order #{order.id} confirmed",
        body=render_template("emails/order_confirmation.html", order=order),
    )
    db.session.commit()


# RIGHT - thin task delegates to model
@celery.task
def process_order(order_id):
    order = db.session.get(Order, order_id)
    if order is None:
        return
    order.process()
    db.session.commit()
```

## Retries with bind=True

```python
# WRONG - no retry mechanism, silent failure
@celery.task
def sync_to_crm(user_id):
    user = db.session.get(User, user_id)
    try:
        crm_client.sync_user(user.to_crm_dict())
    except CRMError:
        pass  # Silently lost


# RIGHT - explicit retry with backoff
@celery.task(bind=True, max_retries=3)
def sync_to_crm(self, user_id):
    user = db.session.get(User, user_id)
    if user is None:
        return

    try:
        crm_client.sync_user(user.to_crm_dict())
    except CRMError as exc:
        raise self.retry(exc=exc, countdown=60 * (2 ** self.request.retries))
```

## Pass IDs, Not Objects

```python
# WRONG - passing ORM objects to tasks
@bp.post("/")
@login_required
def create():
    order = Order.place(user=current_user, **data)
    db.session.commit()
    process_order.delay(order)  # SQLAlchemy object cannot serialize properly


# RIGHT - pass primary key
@bp.post("/")
@login_required
def create():
    order = Order.place(user=current_user, **data)
    db.session.commit()
    process_order.delay(order.id)  # Simple integer, always serializable
```

## Task Organization

```python
# RIGHT - tasks organized by domain in separate modules
# myapp/tasks/__init__.py
# (empty or import for celery autodiscovery)

# myapp/tasks/orders.py
from myapp.extensions import celery, db
from myapp.models.order import Order


@celery.task
def process_order(order_id: int) -> None:
    order = db.session.get(Order, order_id)
    if order is None:
        return
    order.process()
    db.session.commit()


@celery.task
def expire_stale_orders() -> None:
    """Periodic task: cancel orders pending longer than 24 hours."""
    Order.cancel_stale()
    db.session.commit()


# myapp/tasks/notifications.py
@celery.task(bind=True, max_retries=3)
def send_order_notification(self, order_id: int) -> None:
    order = db.session.get(Order, order_id)
    if order is None:
        return
    try:
        order.send_notification()
        db.session.commit()
    except NotificationError as exc:
        raise self.retry(exc=exc, countdown=30)
```

## Periodic Tasks with Celery Beat

```python
# myapp/config.py
from celery.schedules import crontab

class BaseConfig:
    CELERY_BEAT_SCHEDULE = {
        "expire-stale-orders": {
            "task": "myapp.tasks.orders.expire_stale_orders",
            "schedule": crontab(minute="*/15"),  # Every 15 minutes
        },
        "daily-report": {
            "task": "myapp.tasks.reports.generate_daily_report",
            "schedule": crontab(hour=6, minute=0),  # 6:00 AM daily
        },
    }
```

## Testing Tasks

```python
# tests/tasks/test_orders.py
def test_process_order_delegates_to_model(db_session, make_user, make_product, app):
    user = make_user()
    product = make_product(price=2000)
    order = Order.place(user=user, product=product)
    db_session.commit()

    # Call task function directly (synchronously) in tests
    process_order(order.id)

    db_session.refresh(order)
    assert order.status == "fulfilled"


def test_process_order_skips_missing_order(db_session, app):
    # Should not raise -- gracefully handles deleted records
    process_order(99999)


def test_process_order_is_idempotent(db_session, make_user, make_product, app):
    user = make_user()
    product = make_product()
    order = Order.place(user=user, product=product)
    db_session.commit()

    process_order(order.id)
    process_order(order.id)  # Second call should be safe

    db_session.refresh(order)
    assert order.status == "fulfilled"
```

## Quick Reference

| Do | Don't |
|----|-------|
| `process_order.delay(order.id)` | `process_order.delay(order)` |
| `@celery.task(bind=True)` for retries | Catch-and-ignore exceptions |
| ContextTask for app context | `from myapp import app` in tasks |
| Check state before mutating | Assume single execution |
| Delegate to model methods | Business logic in tasks |
| `self.retry(exc=exc, countdown=60)` | Bare `except: pass` |
| Organize tasks by domain | One giant tasks.py |
| Call task functions directly in tests | Mock task internals |

## Common Mistakes

1. **Non-idempotent tasks** - Always check state before mutating. Celery retries on worker crash, timeout, and explicit retry
2. **Fat tasks** - Move logic to models. Tasks should be 5-10 lines
3. **Missing app context** - Use ContextTask base class so every task has Flask app context
4. **Passing ORM objects** - Pass IDs, re-fetch inside the task. Objects may be stale or unserializable
5. **Silencing failures** - Let errors propagate. Use `self.retry()` for transient failures, fix permanent ones
6. **Importing app directly** - Causes circular imports. Use the factory pattern with ContextTask
7. **Not testing idempotency** - Call the task twice in tests to verify safe re-execution

**Remember:** Tasks are dispatchers, not implementers. They should be boring, idempotent, and thin.
