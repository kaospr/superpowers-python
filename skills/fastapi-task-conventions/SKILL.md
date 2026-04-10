---
name: fastapi-task-conventions
description: Use when creating or modifying background tasks, Celery/ARQ workers, or async processing in FastAPI applications
---

# FastAPI Task Conventions

Using **fastapi-task-conventions** to guide background task development.

Tasks are thin dispatchers. They fetch a record by ID, call a method, and return. They never contain business logic, never share app state, and are always safe to run twice.

## Core Principles

1. **BackgroundTasks for simple fire-and-forget** - Email notifications, analytics, cache warming
2. **Celery/ARQ for important or retryable work** - Payment processing, data pipelines, anything that must not be lost
3. **async def for I/O-bound tasks** - ARQ is async-native, Celery supports async with limitations
4. **Don't share FastAPI app state in workers** - Workers run in separate processes
5. **Create new DB sessions in tasks** - Never reuse a request-scoped session
6. **Idempotent** - Safe to run multiple times. Check state before mutating
7. **Thin** - Fetch record, call method, return. No business logic in tasks
8. **Pass IDs, not objects** - Serialization boundary between caller and worker

## BackgroundTasks for Simple Work

```python
# WRONG - awaiting slow side effects in the request handler
@router.post("/orders", response_model=OrderRead, status_code=status.HTTP_201_CREATED)
async def create_order(
    payload: OrderCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    order = await OrderService.create(db, buyer=current_user, payload=payload)
    await send_confirmation_email(order)    # Blocks response for 2-3 seconds
    await notify_slack_channel(order)       # Another 1-2 seconds
    await update_analytics(order)           # More waiting
    return order  # User waited 5+ seconds for a 201
```

```python
# RIGHT - BackgroundTasks for fire-and-forget side effects
@router.post("/orders", response_model=OrderRead, status_code=status.HTTP_201_CREATED)
async def create_order(
    payload: OrderCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
    background_tasks: BackgroundTasks,
):
    order = await OrderService.create(db, buyer=current_user, payload=payload)
    background_tasks.add_task(send_confirmation_email, order.id)
    background_tasks.add_task(notify_slack_channel, order.id)
    background_tasks.add_task(update_analytics, order.id)
    return order  # Responds immediately


# The background task function — note: receives ID, creates own session
async def send_confirmation_email(order_id: int) -> None:
    async with async_session() as db:
        order = await db.get(Order, order_id)
        if order is None:
            return  # Deleted between dispatch and execution — idempotent
        await email_service.send_order_confirmation(order)
```

## Celery for Important Work

```python
# WRONG - business logic in the task, non-idempotent
@celery_app.task
def process_payment(user_id: int, amount: float, card_token: str):
    user = User.query.get(user_id)
    charge = stripe.Charge.create(amount=int(amount * 100), source=card_token)
    user.credits += amount
    user.save()
    send_receipt(user.email, amount)
    # Retry = double charge + double credits
```

```python
# RIGHT - thin, idempotent task with proper session management
@celery_app.task(
    bind=True,
    max_retries=3,
    default_retry_delay=60,
    acks_late=True,
)
def process_payment(self, payment_id: int) -> None:
    """Thin dispatcher — fetches record, calls domain method."""
    with SyncSessionLocal() as db:
        payment = db.get(Payment, payment_id)
        if payment is None:
            return  # Already cleaned up
        if payment.status == PaymentStatus.COMPLETED:
            return  # Already processed — idempotent guard

        try:
            payment.process()  # Business logic lives on the model
            db.commit()
        except PaymentGatewayError as exc:
            db.rollback()
            raise self.retry(exc=exc)
```

## ARQ for Async Task Queues

```python
# app/workers/tasks.py — ARQ async tasks
from arq import func
from app.database import async_session
from app.models import Report, ReportStatus


async def generate_report(ctx: dict, report_id: int) -> None:
    """Generate a report asynchronously. Idempotent."""
    async with async_session() as db:
        report = await db.get(Report, report_id)
        if report is None:
            return
        if report.status == ReportStatus.COMPLETED:
            return  # Already generated

        report.status = ReportStatus.PROCESSING
        await db.commit()

        try:
            result = await ReportService.generate(db, report)
            report.status = ReportStatus.COMPLETED
            report.result_url = result.url
        except Exception:
            report.status = ReportStatus.FAILED
            raise
        finally:
            await db.commit()


# app/workers/settings.py — ARQ worker configuration
class WorkerSettings:
    functions = [func(generate_report)]
    redis_settings = RedisSettings.from_dsn(settings.redis_url)
    max_jobs = 10
    job_timeout = 300


# Enqueue from route handler
from arq.connections import ArqRedis

@router.post("/reports", response_model=ReportRead, status_code=status.HTTP_201_CREATED)
async def create_report(
    payload: ReportCreate,
    db: AsyncSession = Depends(get_db),
    arq: ArqRedis = Depends(get_arq),
):
    report = Report(status=ReportStatus.PENDING, **payload.model_dump())
    db.add(report)
    await db.flush()
    await arq.enqueue_job("generate_report", report.id)
    return report
```

## Pass IDs, Not Objects

```python
# WRONG - passing ORM objects across the serialization boundary
@router.post("/invitations")
async def send_invitation(
    payload: InvitationCreate,
    db: AsyncSession = Depends(get_db),
    background_tasks: BackgroundTasks,
):
    invitation = await InvitationService.create(db, payload=payload)
    background_tasks.add_task(send_invitation_email, invitation)
    # ORM object may be detached from session when task runs
    # Lazy-loaded relationships will raise DetachedInstanceError
    return invitation
```

```python
# RIGHT - pass the ID, let the task fetch a fresh instance
@router.post("/invitations", response_model=InvitationRead, status_code=status.HTTP_201_CREATED)
async def send_invitation(
    payload: InvitationCreate,
    db: AsyncSession = Depends(get_db),
    background_tasks: BackgroundTasks,
):
    invitation = await InvitationService.create(db, payload=payload)
    background_tasks.add_task(send_invitation_email, invitation.id)
    return invitation


async def send_invitation_email(invitation_id: int) -> None:
    async with async_session() as db:
        invitation = await db.get(Invitation, invitation_id)
        if invitation is None:
            return  # Deleted — nothing to send
        if invitation.email_sent_at is not None:
            return  # Already sent — idempotent
        await email_service.send_invitation(invitation)
        invitation.email_sent_at = datetime.now(UTC)
        await db.commit()
```

## Creating Database Sessions in Tasks

```python
# WRONG - reusing the request session or accessing global state
async def process_webhook(order_id: int):
    # This session was closed when the request ended
    order = await request_db_session.get(Order, order_id)  # Error!


# WRONG - importing FastAPI app state in a worker
from app.main import app
async def process_webhook(order_id: int):
    # Workers are separate processes — app.state is not shared
    db = app.state.db_session  # This is a different process!
```

```python
# RIGHT - create a fresh session in every task
from app.database import async_session  # The sessionmaker, not an instance


async def process_webhook(order_id: int) -> None:
    async with async_session() as db:
        order = await db.get(Order, order_id)
        if order is None:
            return
        await WebhookService.process(db, order)
        await db.commit()
```

## When to Use What

| Scenario | Use | Why |
|----------|-----|-----|
| Send notification email | `BackgroundTasks` | Fire-and-forget, low stakes |
| Update analytics counter | `BackgroundTasks` | Best-effort, low stakes |
| Process payment | Celery/ARQ | Must succeed, needs retries |
| Generate PDF report | ARQ | I/O-bound, async, may be slow |
| Sync data to external API | Celery | Needs retry with backoff |
| Resize uploaded image | Celery | CPU-bound, separate worker |
| Cache warm after deploy | `BackgroundTasks` | One-time, best-effort |
| Send 10,000 bulk emails | Celery | Fan-out to individual tasks |

## Quick Reference

| Do | Don't |
|----|-------|
| `BackgroundTasks` for simple side effects | `await slow_operation()` in handler |
| Celery/ARQ for critical or retryable work | `BackgroundTasks` for payment processing |
| Pass record IDs as arguments | Pass ORM objects to tasks |
| Create new DB session in each task | Reuse request-scoped sessions |
| Check state before mutating (idempotent) | Assume task runs exactly once |
| `bind=True` + `self.retry(exc=exc)` | Bare `except: pass` |
| `acks_late=True` for critical tasks | Default `acks_early` for payment tasks |
| Thin task: fetch, delegate, return | Business logic inside task function |
| `async def` for I/O-bound ARQ tasks | Blocking I/O in async tasks |
| Set `max_retries` and timeouts | Infinite retries or no timeout |

## Common Mistakes

1. **Business logic in tasks** - Tasks are dispatchers. The logic lives in services or models
2. **Non-idempotent tasks** - Retries happen. Check state before mutating. Use idempotency keys
3. **Passing ORM objects** - Objects are bound to sessions. Pass IDs, fetch fresh in the task
4. **Reusing request sessions** - The request session is closed. Tasks must create their own
5. **No retry strategy** - Celery retries by default but ARQ does not. Configure `max_retries` and backoff
6. **Blocking I/O in async tasks** - Use `async def` with `await` for I/O, or run CPU work in a thread pool
7. **Sharing FastAPI app state** - Workers are separate processes. They cannot access `app.state`

**Remember:** Tasks are dispatchers, not implementers. Fetch by ID, delegate, be idempotent. They should be boring.
