---
name: fastapi-endpoint-conventions
description: Use when creating or modifying FastAPI route handlers, adding endpoints, setting up dependency injection, configuring routers, or handling responses
---

# FastAPI Endpoint Conventions

Using **fastapi-endpoint-conventions** to guide route handler development.

Route handlers are thin request coordinators. They validate input via type hints, delegate to services or models, and return typed responses — nothing more.

## Core Principles

1. **Thin route handlers** - No business logic. Validate, delegate, respond
2. **Dependency injection everywhere** - Auth, DB sessions, shared logic all use `Depends()`
3. **Type-annotate everything** - FastAPI derives validation, serialization, and docs from type hints
4. **APIRouter for grouping** - One router per domain, include in main app with prefix and tags
5. **Proper status codes** - Use `status.HTTP_201_CREATED`, not magic numbers
6. **response_model always** - Every endpoint declares its return shape for type safety and docs
7. **HTTPException for errors** - Raise exceptions, don't return error dicts
8. **Depends() for DB sessions** - Never create or manage sessions inside route handlers
9. **BackgroundTasks for fire-and-forget** - Celery/ARQ for important or retryable work
10. **RESTful ordering** - POST, GET (list), GET (detail), PUT/PATCH, DELETE

## Thin Route Handlers

```python
# WRONG - fat route handler with business logic
@router.post("/orders")
async def create_order(payload: OrderCreate, db: AsyncSession = Depends(get_db)):
    # Validate inventory
    for item in payload.items:
        product = await db.get(Product, item.product_id)
        if product.stock < item.quantity:
            raise HTTPException(status_code=400, detail="Out of stock")
        product.stock -= item.quantity

    # Calculate totals
    subtotal = sum(i.price * i.quantity for i in payload.items)
    tax = subtotal * Decimal("0.08")
    total = subtotal + tax

    # Create records
    order = Order(user_id=payload.user_id, total=total, tax=tax)
    db.add(order)
    for item in payload.items:
        db.add(OrderItem(order=order, product_id=item.product_id, quantity=item.quantity))
    await db.commit()

    # Send email
    await send_confirmation_email(order)
    return order
```

```python
# RIGHT - thin route handler delegates to service
@router.post(
    "/orders",
    response_model=OrderRead,
    status_code=status.HTTP_201_CREATED,
)
async def create_order(
    payload: OrderCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
    background_tasks: BackgroundTasks,
):
    order = await OrderService.create(db, buyer=current_user, payload=payload)
    background_tasks.add_task(send_confirmation_email, order.id)
    return order
```

## Dependency Injection

```python
# WRONG - inline auth check, manual session
@router.get("/projects/{project_id}")
async def get_project(project_id: int):
    db = AsyncSession(engine)
    try:
        token = request.headers.get("Authorization")
        if not token:
            return {"error": "unauthorized"}
        user = verify_token(token)
        project = await db.get(Project, project_id)
        if project.owner_id != user.id:
            return {"error": "forbidden"}
        return project
    finally:
        await db.close()
```

```python
# RIGHT - dependencies handle cross-cutting concerns
async def get_current_user(
    token: Annotated[str, Depends(oauth2_scheme)],
    db: AsyncSession = Depends(get_db),
) -> User:
    credentials_exception = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Invalid credentials",
        headers={"WWW-Authenticate": "Bearer"},
    )
    payload = decode_access_token(token)
    if payload is None:
        raise credentials_exception
    user = await db.get(User, payload.sub)
    if user is None:
        raise credentials_exception
    return user


async def get_project_or_404(
    project_id: int,
    db: AsyncSession = Depends(get_db),
) -> Project:
    project = await db.get(Project, project_id)
    if project is None:
        raise HTTPException(status_code=404, detail="Project not found")
    return project


@router.get("/projects/{project_id}", response_model=ProjectRead)
async def get_project(
    project: Project = Depends(get_project_or_404),
    current_user: User = Depends(get_current_user),
):
    if project.owner_id != current_user.id:
        raise HTTPException(status_code=403, detail="Not allowed")
    return project
```

## APIRouter Organization

```python
# WRONG - all routes on the app object, no grouping
# main.py
app = FastAPI()

@app.get("/api/v1/users")
async def list_users(): ...

@app.get("/api/v1/users/{user_id}")
async def get_user(): ...

@app.post("/api/v1/projects")
async def create_project(): ...

@app.get("/api/v1/projects/{project_id}")
async def get_project(): ...
```

```python
# RIGHT - routers per domain, included with prefix and tags
# app/routers/users.py
from fastapi import APIRouter

router = APIRouter(prefix="/users", tags=["users"])

@router.post("/", response_model=UserRead, status_code=status.HTTP_201_CREATED)
async def create_user(...): ...

@router.get("/", response_model=list[UserRead])
async def list_users(...): ...

@router.get("/{user_id}", response_model=UserRead)
async def get_user(...): ...


# app/routers/projects.py
router = APIRouter(prefix="/projects", tags=["projects"])

@router.post("/", response_model=ProjectRead, status_code=status.HTTP_201_CREATED)
async def create_project(...): ...

@router.get("/", response_model=list[ProjectRead])
async def list_projects(...): ...


# app/main.py
from app.routers import users, projects

app = FastAPI(title="MyApp")
app.include_router(users.router, prefix="/api/v1")
app.include_router(projects.router, prefix="/api/v1")
```

## Error Handling

```python
# WRONG - returning error dicts, inconsistent status codes
@router.get("/users/{user_id}")
async def get_user(user_id: int, db: AsyncSession = Depends(get_db)):
    user = await db.get(User, user_id)
    if not user:
        return {"error": "not found", "status": 404}  # Still returns 200!
    return user
```

```python
# RIGHT - HTTPException with proper status codes
@router.get("/users/{user_id}", response_model=UserRead)
async def get_user(user_id: int, db: AsyncSession = Depends(get_db)):
    user = await db.get(User, user_id)
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"User {user_id} not found",
        )
    return user


# For app-wide error handling, register exception handlers
@app.exception_handler(DomainError)
async def domain_error_handler(request: Request, exc: DomainError):
    return JSONResponse(
        status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
        content={"detail": str(exc)},
    )
```

## Response Models and Status Codes

```python
# WRONG - no response_model, default 200 for creation
@router.post("/users")
async def create_user(payload: UserCreate, db: AsyncSession = Depends(get_db)):
    user = User(**payload.model_dump())
    db.add(user)
    await db.commit()
    return user  # Might expose password_hash or internal fields
```

```python
# RIGHT - explicit response_model and status code
@router.post(
    "/users",
    response_model=UserRead,
    status_code=status.HTTP_201_CREATED,
)
async def create_user(
    payload: UserCreate,
    db: AsyncSession = Depends(get_db),
):
    user = await UserService.create(db, payload=payload)
    return user  # Filtered through UserRead — only declared fields exposed


@router.delete(
    "/users/{user_id}",
    status_code=status.HTTP_204_NO_CONTENT,
)
async def delete_user(
    user_id: int,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_admin),
):
    await UserService.delete(db, user_id=user_id)
    # 204 — no body returned
```

## Database Session Dependency

```python
# RIGHT - async session dependency with proper lifecycle
from sqlalchemy.ext.asyncio import AsyncSession, create_async_engine, async_sessionmaker

engine = create_async_engine(settings.database_url)
async_session = async_sessionmaker(engine, expire_on_commit=False)


async def get_db() -> AsyncGenerator[AsyncSession, None]:
    async with async_session() as session:
        try:
            yield session
            await session.commit()
        except Exception:
            await session.rollback()
            raise


# Usage in route — session lifecycle managed by the dependency
@router.post("/items", response_model=ItemRead, status_code=status.HTTP_201_CREATED)
async def create_item(
    payload: ItemCreate,
    db: AsyncSession = Depends(get_db),
):
    item = Item(**payload.model_dump())
    db.add(item)
    await db.flush()  # Get the ID without committing — commit happens in get_db
    await db.refresh(item)
    return item
```

## Quick Reference

| Do | Don't |
|----|-------|
| `Depends(get_db)` for sessions | Create sessions in handlers |
| `response_model=UserRead` | Return raw ORM objects unfiltered |
| `status.HTTP_201_CREATED` | Magic number `201` |
| `raise HTTPException(404)` | `return {"error": "not found"}` |
| `APIRouter(prefix="/users")` | All routes on `app` object |
| `Depends(get_current_user)` for auth | Inline token parsing |
| `BackgroundTasks` for fire-and-forget | `await` slow side effects in handler |
| Type-annotate every parameter | `**kwargs` or untyped params |
| One router per domain area | One giant router file |
| POST, GET list, GET detail, PATCH, DELETE order | Random endpoint ordering |

## Common Mistakes

1. **Fat route handlers** - Business logic belongs in service functions or model methods, not endpoints
2. **Missing response_model** - Without it, internal fields like password hashes can leak
3. **Returning error dicts** - The client still gets 200. Use `HTTPException` for proper status codes
4. **Manual session management** - Let `Depends(get_db)` handle the session lifecycle
5. **No auth dependency** - Every endpoint that needs auth should use `Depends(get_current_user)`
6. **Awaiting slow operations** - Email, webhooks, analytics belong in `BackgroundTasks` or a task queue
7. **Forgetting status codes on POST/DELETE** - `201` for creation, `204` for deletion

**Remember:** Route handlers validate, delegate, and respond. Everything else belongs in dependencies, services, or models.
