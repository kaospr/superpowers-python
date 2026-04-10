---
name: django-task-conventions
description: Use when creating or modifying Celery tasks, implementing async processing, or designing background job patterns in Django
---

# Django Task Conventions (Celery)

Using **django-task-conventions** to guide Celery task development.

Tasks are thin dispatchers. They fetch a record and call a method on it — nothing more.

## Core Principles

1. **Thin tasks** - Tasks orchestrate, they do not implement. Delegate to models or services
2. **Idempotent** - Tasks MUST be safe to run multiple times. Celery retries
3. **Pass IDs, not objects** - Serialize primitive values, never model instances
4. **@shared_task** - Always use `@shared_task`, not `@app.task`
5. **Retry with exponential backoff** - Use `autoretry_for` with `retry_backoff`
6. **Let errors raise** - Do not silently swallow exceptions. Fix root causes
7. **acks_late for critical tasks** - Acknowledge after completion, not before
8. **Batch processing with iterator** - Use `iterator()` or chunked queries for large datasets
9. **Time limits** - Set `soft_time_limit` and `time_limit` on every long-running task
10. **Logging with task ID** - Include task ID in all log messages for traceability

## Thin Tasks

```python
# WRONG - fat task with business logic
@shared_task
def process_order(order_id):
    order = Order.objects.get(id=order_id)

    # Inventory logic jammed into the task
    for item in order.items.all():
        product = item.product
        if product.stock < item.quantity:
            order.status = "failed"
            order.save()
            return
        product.stock -= item.quantity
        product.save()

    # Payment logic jammed into the task
    charge = stripe.Charge.create(
        amount=int(order.total * 100),
        currency="usd",
        source=order.payment_token,
    )

    if charge["status"] == "succeeded":
        order.status = "paid"
        order.payment_id = charge["id"]
    else:
        order.status = "payment_failed"
    order.save()

    # Notification logic jammed into the task
    send_mail(
        "Order Confirmed",
        f"Your order #{order.id} has been confirmed.",
        "noreply@shop.com",
        [order.customer.email],
    )


# RIGHT - thin task delegates to model
@shared_task
def process_order(order_id):
    order = Order.objects.get(id=order_id)
    order.process()
```

The model owns the business logic. The task is a dispatcher.

## Idempotency

```python
# WRONG - not idempotent, doubles credits on retry
@shared_task
def grant_signup_bonus(user_id):
    user = User.objects.get(id=user_id)
    user.credits += 100
    user.save()


# RIGHT - idempotent with guard
@shared_task
def grant_signup_bonus(user_id):
    user = User.objects.get(id=user_id)
    user.grant_signup_bonus()


# Model handles idempotency
class User(models.Model):
    def grant_signup_bonus(self):
        if self.signup_bonus_granted:
            return  # Already processed — safe to re-run
        self.credits = F("credits") + 100
        self.signup_bonus_granted = True
        self.save(update_fields=["credits", "signup_bonus_granted"])


# RIGHT - idempotent with unique processing record
@shared_task
def process_payout(payout_id):
    payout = Payout.objects.get(id=payout_id)
    payout.execute()  # Model checks if already executed
```

## Pass IDs, Not Objects

```python
# WRONG - passing model instances
@shared_task
def send_welcome_email(user):
    # user is serialized/deserialized — stale data, serialization errors
    send_mail("Welcome", "...", "noreply@app.com", [user.email])


# WRONG - passing complex objects
@shared_task
def generate_report(queryset):
    # QuerySets cannot be serialized
    for item in queryset:
        ...


# RIGHT - pass IDs, fetch fresh data in the task
@shared_task
def send_welcome_email(user_id):
    user = User.objects.get(id=user_id)
    user.send_welcome_email()


# RIGHT - pass filter criteria, rebuild queryset in task
@shared_task
def generate_report(team_id, start_date, end_date):
    team = Team.objects.get(id=team_id)
    team.generate_report(start_date=start_date, end_date=end_date)
```

## Retry with Exponential Backoff

```python
# WRONG - no retry strategy
@shared_task
def sync_to_crm(contact_id):
    contact = Contact.objects.get(id=contact_id)
    crm_client.push(contact.to_crm_payload())  # If CRM is down, data is lost


# WRONG - retry without backoff (hammers failing service)
@shared_task(autoretry_for=(Exception,), max_retries=5)
def sync_to_crm(contact_id):
    contact = Contact.objects.get(id=contact_id)
    crm_client.push(contact.to_crm_payload())


# RIGHT - retry with exponential backoff
@shared_task(
    autoretry_for=(ConnectionError, TimeoutError),
    retry_backoff=60,        # First retry after ~60s, then ~120s, ~240s...
    retry_backoff_max=3600,  # Cap at 1 hour
    max_retries=8,
    retry_jitter=True,       # Add randomness to prevent thundering herd
)
def sync_to_crm(contact_id):
    contact = Contact.objects.get(id=contact_id)
    contact.sync_to_crm()
```

## Let Errors Raise

```python
# WRONG - silently swallowing errors
@shared_task
def process_webhook(payload_id):
    try:
        payload = WebhookPayload.objects.get(id=payload_id)
        payload.process()
    except Exception as e:
        logger.error(f"Webhook failed: {e}")
        return  # Silently lost — no retry, no alert, no trace


# WRONG - catching too broadly
@shared_task
def process_webhook(payload_id):
    try:
        payload = WebhookPayload.objects.get(id=payload_id)
        payload.process()
    except Exception:
        pass  # The worst pattern


# RIGHT - let errors propagate, Celery handles retry
@shared_task(
    autoretry_for=(ExternalServiceError,),
    retry_backoff=30,
    max_retries=5,
)
def process_webhook(payload_id):
    payload = WebhookPayload.objects.get(id=payload_id)
    payload.process()  # Raises on failure — Celery retries or sends to dead letter
```

## acks_late for Critical Tasks

```python
# Default: task is acknowledged when received (acks_early)
# If worker crashes mid-execution, the task is lost

# RIGHT - acknowledge after completion for critical work
@shared_task(acks_late=True, reject_on_worker_lost=True)
def process_payment(payment_id):
    payment = Payment.objects.get(id=payment_id)
    payment.process()  # If worker dies, task returns to queue


# Combine with idempotency — acks_late means the task may run twice
@shared_task(acks_late=True, reject_on_worker_lost=True)
def send_invoice(invoice_id):
    invoice = Invoice.objects.get(id=invoice_id)
    invoice.send()  # Model must handle "already sent" gracefully
```

## Batch Processing

```python
# WRONG - loading entire table
@shared_task
def recalculate_all_balances():
    for account in Account.objects.all():  # OOM on large datasets
        account.recalculate_balance()
        account.save()


# RIGHT - chunked processing with iterator
@shared_task(soft_time_limit=300, time_limit=360)
def recalculate_all_balances():
    account_ids = list(
        Account.objects.filter(
            balance_stale=True
        ).values_list("id", flat=True)[:5000]
    )
    for account_id in account_ids:
        recalculate_single_balance.delay(account_id)


@shared_task
def recalculate_single_balance(account_id):
    account = Account.objects.get(id=account_id)
    account.recalculate_balance()


# RIGHT - fan-out pattern for large datasets
@shared_task
def nightly_balance_check():
    """Coordinator task: fans out to individual tasks."""
    stale_ids = Account.objects.filter(
        balance_stale=True
    ).values_list("id", flat=True).iterator(chunk_size=1000)

    for account_id in stale_ids:
        recalculate_single_balance.delay(account_id)
```

## Time Limits

```python
# WRONG - no time limit, task can run forever
@shared_task
def generate_analytics_report(org_id):
    org = Organization.objects.get(id=org_id)
    org.generate_full_report()  # Could take hours, blocking the worker


# RIGHT - soft and hard time limits
from celery.exceptions import SoftTimeLimitExceeded

@shared_task(soft_time_limit=120, time_limit=150)
def generate_analytics_report(org_id):
    try:
        org = Organization.objects.get(id=org_id)
        org.generate_full_report()
    except SoftTimeLimitExceeded:
        logger.warning("Report generation timed out for org %s", org_id)
        # Save partial results or mark as incomplete
        org.mark_report_incomplete()
```

## Logging with Task ID

```python
import logging
from celery import shared_task
from celery.utils.log import get_task_logger

logger = get_task_logger(__name__)


# WRONG - no context in logs
@shared_task
def import_csv(file_id):
    print(f"Processing file {file_id}")  # Lost in stdout, no task ID


# RIGHT - structured logging with task context
@shared_task(bind=True)
def import_csv(self, file_id):
    logger.info(
        "Starting CSV import",
        extra={"task_id": self.request.id, "file_id": file_id},
    )

    upload = FileUpload.objects.get(id=file_id)
    result = upload.process_csv()

    logger.info(
        "CSV import complete: %d rows processed, %d errors",
        result.rows_processed,
        result.error_count,
        extra={"task_id": self.request.id, "file_id": file_id},
    )
```

## Task Registration

```python
# WRONG - app-specific task decorator ties to a single Celery app
from myproject.celery import app

@app.task
def send_notification(user_id):
    ...


# RIGHT - shared_task works with any Celery app
from celery import shared_task

@shared_task
def send_notification(user_id):
    user = User.objects.get(id=user_id)
    user.send_pending_notifications()
```

## Quick Reference

| Do | Don't |
|----|-------|
| `@shared_task` | `@app.task` |
| Pass IDs as arguments | Pass model instances or querysets |
| Delegate to model methods | Business logic in tasks |
| `autoretry_for` with `retry_backoff` | Bare retry or no retry |
| Let errors raise | `except Exception: pass` |
| `acks_late` for critical tasks | Assume tasks always complete |
| Fan out to per-record tasks | `for obj in Model.objects.all()` |
| `soft_time_limit` + `time_limit` | Tasks that can run forever |
| `get_task_logger` with task ID | `print()` statements |
| Idempotent operations | Assume single execution |
| `bind=True` for task context | No access to task metadata |
| `retry_jitter=True` | All retries hitting at the same instant |

## Common Mistakes

1. **Fat tasks** - Move logic to models. Tasks are dispatchers
2. **Non-idempotent operations** - Check state before mutating. Celery retries
3. **Passing model instances** - Serialize IDs, fetch fresh data in the task
4. **Swallowing exceptions** - Let errors propagate so Celery can retry or alert
5. **No time limits** - A runaway task blocks the entire worker
6. **Loading full tables** - Fan out to individual tasks or use `iterator()`
7. **No retry backoff** - Exponential backoff prevents hammering failing services
8. **Using `@app.task`** - Use `@shared_task` for portability across Celery apps

**Remember:** Tasks are dispatchers, not implementers. They should be boring, idempotent, and recoverable.
