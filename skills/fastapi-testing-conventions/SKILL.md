---
name: fastapi-testing-conventions
description: Use when creating or modifying tests for FastAPI applications — endpoint tests, service tests, or integration tests
---

# FastAPI Testing Conventions

Using **fastapi-testing-conventions** to guide test development.

Tests verify behavior through the real application stack. Real database, real dependencies, real validation — mocks only at the boundary.

## Core Principles

1. **httpx.AsyncClient with ASGITransport** - The standard for async FastAPI testing
2. **app.dependency_overrides for isolation** - Swap real dependencies for test versions cleanly
3. **Separate test database** - Real database, reset per test with transactions
4. **Factory functions for test data** - Explicit, composable, no magic
5. **Never test mocked behavior** - If you mock it, you're not testing it
6. **respx for external HTTP** - Mock outbound httpx calls, not internal logic
7. **pytest-anyio or pytest-asyncio** - Async tests need an async runner
8. **pytest-cov with branch coverage** - Measure what matters
9. **Test names describe behavior** - `test_expired_token_returns_401` not `test_auth_3`
10. **Fixtures for shared setup** - `conftest.py` per test directory

## Async Test Client Setup

```python
# WRONG - using deprecated TestClient for async app
from fastapi.testclient import TestClient

def test_list_users():
    client = TestClient(app)
    response = client.get("/api/v1/users")
    assert response.status_code == 200
```

```python
# RIGHT - httpx.AsyncClient with ASGITransport for async tests
import pytest
from httpx import ASGITransport, AsyncClient
from app.main import app


@pytest.fixture
async def client() -> AsyncGenerator[AsyncClient, None]:
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as ac:
        yield ac


@pytest.mark.anyio
async def test_list_users(client: AsyncClient):
    response = await client.get("/api/v1/users")
    assert response.status_code == 200
    data = response.json()
    assert isinstance(data, list)
```

## Database Isolation

```python
# WRONG - tests share database state, order-dependent failures
@pytest.mark.anyio
async def test_create_user(client: AsyncClient):
    response = await client.post("/api/v1/users", json={"email": "a@b.com", "name": "A"})
    assert response.status_code == 201
    # This user persists — next test might fail due to unique constraint


# WRONG - dropping and recreating tables between tests (slow)
@pytest.fixture(autouse=True)
async def reset_db():
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.drop_all)
        await conn.run_sync(Base.metadata.create_all)
```

```python
# RIGHT - transaction-per-test isolation
from sqlalchemy.ext.asyncio import AsyncSession, create_async_engine, async_sessionmaker

test_engine = create_async_engine(settings.test_database_url)


@pytest.fixture(scope="session")
async def setup_database():
    """Create tables once for the test session."""
    async with test_engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)
    yield
    async with test_engine.begin() as conn:
        await conn.run_sync(Base.metadata.drop_all)


@pytest.fixture
async def db_session(setup_database) -> AsyncGenerator[AsyncSession, None]:
    """Each test gets a session wrapped in a transaction that rolls back."""
    connection = await test_engine.connect()
    transaction = await connection.begin()
    session = AsyncSession(bind=connection, expire_on_commit=False)

    yield session

    await session.close()
    await transaction.rollback()
    await connection.close()


@pytest.fixture
async def client(db_session: AsyncSession) -> AsyncGenerator[AsyncClient, None]:
    """Client that uses the test DB session."""
    async def override_get_db():
        yield db_session

    app.dependency_overrides[get_db] = override_get_db
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as ac:
        yield ac
    app.dependency_overrides.clear()
```

## Dependency Overrides

```python
# WRONG - monkeypatching internals
@pytest.mark.anyio
async def test_admin_only(client: AsyncClient, monkeypatch):
    monkeypatch.setattr("app.routers.users.get_current_user", lambda: fake_admin)
    response = await client.get("/api/v1/admin/stats")
    assert response.status_code == 200
```

```python
# RIGHT - FastAPI's dependency_overrides mechanism
@pytest.fixture
async def admin_client(db_session: AsyncSession) -> AsyncGenerator[AsyncClient, None]:
    admin = await create_user(db_session, role=UserRole.ADMIN)

    async def override_get_db():
        yield db_session

    async def override_get_current_user():
        return admin

    app.dependency_overrides[get_db] = override_get_db
    app.dependency_overrides[get_current_user] = override_get_current_user
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as ac:
        yield ac
    app.dependency_overrides.clear()


@pytest.mark.anyio
async def test_admin_can_view_stats(admin_client: AsyncClient):
    response = await admin_client.get("/api/v1/admin/stats")
    assert response.status_code == 200
    assert "total_users" in response.json()


@pytest.mark.anyio
async def test_regular_user_cannot_view_stats(client: AsyncClient, db_session: AsyncSession):
    user = await create_user(db_session, role=UserRole.MEMBER)

    async def override_current_user():
        return user

    app.dependency_overrides[get_current_user] = override_current_user
    response = await client.get("/api/v1/admin/stats")
    assert response.status_code == 403
```

## Factory Functions

```python
# WRONG - inline object creation with duplicated defaults
@pytest.mark.anyio
async def test_list_posts(client: AsyncClient, db_session: AsyncSession):
    user = User(email="author@test.com", name="Author", hashed_password="abc123")
    db_session.add(user)
    await db_session.flush()
    post1 = Post(title="First", body="Body 1", author_id=user.id, status="published")
    post2 = Post(title="Second", body="Body 2", author_id=user.id, status="published")
    db_session.add_all([post1, post2])
    await db_session.flush()
    ...
```

```python
# RIGHT - factory functions with sensible defaults and explicit overrides
# tests/factories.py
from app.models import User, Post, PostStatus


async def create_user(
    db: AsyncSession,
    *,
    email: str = "user@test.com",
    name: str = "Test User",
    role: UserRole = UserRole.MEMBER,
    is_active: bool = True,
) -> User:
    user = User(
        email=email,
        name=name,
        hashed_password=hash_password("testpass123"),
        role=role,
        is_active=is_active,
    )
    db.add(user)
    await db.flush()
    return user


async def create_post(
    db: AsyncSession,
    *,
    author: User,
    title: str = "Test Post",
    body: str = "Test body content.",
    status: PostStatus = PostStatus.PUBLISHED,
) -> Post:
    post = Post(title=title, body=body, author_id=author.id, status=status)
    db.add(post)
    await db.flush()
    return post


# tests/test_posts.py
@pytest.mark.anyio
async def test_list_published_posts(client: AsyncClient, db_session: AsyncSession):
    author = await create_user(db_session, email="author@test.com")
    await create_post(db_session, author=author, title="Visible")
    await create_post(db_session, author=author, title="Hidden", status=PostStatus.DRAFT)

    response = await client.get("/api/v1/posts")
    assert response.status_code == 200
    titles = [p["title"] for p in response.json()]
    assert "Visible" in titles
    assert "Hidden" not in titles
```

## Mocking External HTTP with respx

```python
# WRONG - mocking the internal service function
@pytest.mark.anyio
async def test_geocode(client: AsyncClient, monkeypatch):
    monkeypatch.setattr(
        "app.services.geocoding.geocode_address",
        lambda addr: {"lat": 40.7, "lng": -74.0},
    )
    response = await client.post("/api/v1/locations", json={"address": "NYC"})
    assert response.status_code == 201
    # You tested nothing — the real geocode_address was never called
```

```python
# RIGHT - mock the HTTP boundary with respx
import respx
from httpx import Response


@pytest.mark.anyio
async def test_geocode_creates_location(client: AsyncClient):
    with respx.mock:
        respx.get("https://maps.googleapis.com/maps/api/geocode/json").mock(
            return_value=Response(200, json={
                "results": [{"geometry": {"location": {"lat": 40.7128, "lng": -74.006}}}],
                "status": "OK",
            })
        )

        response = await client.post(
            "/api/v1/locations",
            json={"address": "350 Fifth Avenue, New York, NY"},
        )
        assert response.status_code == 201
        data = response.json()
        assert data["latitude"] == pytest.approx(40.7128)
        assert data["longitude"] == pytest.approx(-74.006)
```

## Test Organization and conftest.py

```python
# tests/conftest.py — shared fixtures
import pytest
from httpx import ASGITransport, AsyncClient
from sqlalchemy.ext.asyncio import AsyncSession

from app.main import app
from app.database import get_db


@pytest.fixture(scope="session")
def anyio_backend():
    return "asyncio"


@pytest.fixture(scope="session")
async def setup_database():
    async with test_engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)
    yield
    async with test_engine.begin() as conn:
        await conn.run_sync(Base.metadata.drop_all)


@pytest.fixture
async def db_session(setup_database) -> AsyncGenerator[AsyncSession, None]:
    connection = await test_engine.connect()
    transaction = await connection.begin()
    session = AsyncSession(bind=connection, expire_on_commit=False)
    yield session
    await session.close()
    await transaction.rollback()
    await connection.close()


@pytest.fixture
async def client(db_session: AsyncSession) -> AsyncGenerator[AsyncClient, None]:
    async def override_get_db():
        yield db_session

    app.dependency_overrides[get_db] = override_get_db
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as ac:
        yield ac
    app.dependency_overrides.clear()
```

```
# Test file organization
tests/
├── conftest.py              # Shared fixtures: client, db_session, factories
├── factories.py             # Factory functions
├── test_users.py            # User endpoint tests
├── test_posts.py            # Post endpoint tests
├── test_auth.py             # Authentication flow tests
└── services/
    ├── conftest.py          # Service-specific fixtures
    └── test_order_service.py
```

## Quick Reference

| Do | Don't |
|----|-------|
| `httpx.AsyncClient` with `ASGITransport` | Deprecated `TestClient` for async apps |
| `app.dependency_overrides[dep] = override` | `monkeypatch` internal functions |
| Transaction-per-test rollback | Drop/recreate tables between tests |
| Factory functions with explicit params | Inline object construction in every test |
| `respx` for external HTTP mocking | Mock internal service functions |
| `pytest.mark.anyio` for async tests | `asyncio.run()` in tests |
| Assert response body content | Only check status codes |
| One behavior per test function | Multiple assertions testing different behaviors |
| `conftest.py` for shared fixtures | Duplicate fixture code across files |
| `pytest-cov --cov-branch` | Skip coverage measurement |

## Common Mistakes

1. **Testing mocked internals** - If you replace `geocode_address` with a lambda, you tested the lambda, not the geocoding. Mock at the HTTP boundary
2. **Shared database state** - Tests must not depend on execution order. Transaction rollback isolates each test
3. **Only checking status codes** - `assert response.status_code == 200` alone proves nothing. Check the response body
4. **Forgetting dependency_overrides.clear()** - Leaking overrides between tests causes mystery failures
5. **Sync TestClient for async app** - Use `httpx.AsyncClient` with `ASGITransport` for async FastAPI apps
6. **No test for error paths** - Test 401, 403, 404, 422 responses, not just happy paths
7. **Creating real HTTP connections in tests** - External services must be mocked. Tests must run offline

**Remember:** Tests verify real behavior through the real stack. Mock only at external boundaries.
