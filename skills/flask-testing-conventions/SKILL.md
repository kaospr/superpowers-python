---
name: flask-testing-conventions
description: Use when creating or modifying Flask tests -- route tests, model tests, integration tests, or configuring test fixtures
---

# Flask Testing Conventions

Using **flask-testing-conventions** to guide Flask test development.

Tests verify behavior, not implementation. Real data, real objects, real HTTP requests.

## Core Principles

1. **pytest-flask** - Use pytest with the Flask test client, never unittest.TestCase
2. **App factory with test config** - `create_app("myapp.config.TestingConfig")` with `TESTING=True`
3. **Fixtures for setup** - `app`, `client`, `db_session` as pytest fixtures in conftest.py
4. **Test through HTTP** - Use `client.get()`, `client.post()` for route tests
5. **Never test mocked behavior** - If you mock it, you are not testing it
6. **Factory functions for test data** - Consistent, explicit test object creation
7. **Separate test database** - Always a dedicated DB, reset between tests
8. **Test names describe behavior** - `test_user_cannot_cancel_fulfilled_order` not `test_cancel`

## Core Fixtures

```python
# WRONG - no fixtures, repeated setup, no isolation
import unittest
from myapp import app, db

class TestUsers(unittest.TestCase):
    def setUp(self):
        app.config["TESTING"] = True
        app.config["SQLALCHEMY_DATABASE_URI"] = "sqlite:///:memory:"
        self.client = app.test_client()
        db.create_all()

    def tearDown(self):
        db.session.remove()
        db.drop_all()
```

```python
# RIGHT - conftest.py with proper fixtures
# tests/conftest.py
import pytest
from myapp import create_app
from myapp.extensions import db as _db


@pytest.fixture(scope="session")
def app():
    app = create_app("myapp.config.TestingConfig")
    with app.app_context():
        _db.create_all()
        yield app
        _db.drop_all()


@pytest.fixture(scope="function")
def db_session(app):
    """Provide a clean database session for each test."""
    with app.app_context():
        _db.session.begin_nested()
        yield _db.session
        _db.session.rollback()
        _db.session.remove()


@pytest.fixture(scope="function")
def client(app, db_session):
    """Test client with database session."""
    return app.test_client()
```

## Testing Routes Through HTTP

```python
# WRONG - testing internal implementation, not HTTP behavior
def test_create_user(app, db_session):
    from myapp.models.user import User
    user = User.register(email="test@example.com", name="Test", password="secret123")
    db_session.commit()
    assert user.id is not None
    assert user.email == "test@example.com"
    # This tests the model, not the route


# RIGHT - test through HTTP
def test_create_user(client, db_session):
    response = client.post(
        "/users/",
        json={"email": "test@example.com", "name": "Test User", "password": "secret123"},
    )

    assert response.status_code == 201
    data = response.get_json()
    assert data["email"] == "test@example.com"
    assert data["name"] == "Test User"
    assert "password" not in data  # Never expose passwords


def test_create_user_duplicate_email(client, db_session, make_user):
    make_user(email="taken@example.com")

    response = client.post(
        "/users/",
        json={"email": "taken@example.com", "name": "Another", "password": "secret123"},
    )

    assert response.status_code == 409
    assert "already registered" in response.get_json()["error"]


def test_get_user_not_found(client):
    response = client.get("/users/99999")
    assert response.status_code == 404
```

## Factory Functions for Test Data

```python
# WRONG - inline object creation, repeated across tests
def test_order_total(db_session):
    user = User(email="a@b.com", name="A")
    db_session.add(user)
    product = Product(name="Widget", price=1000, sku="WDG-001")
    db_session.add(product)
    db_session.flush()
    # ... copy-pasted in every test


# RIGHT - factory functions as fixtures
# tests/factories.py
from myapp.models.user import User
from myapp.models.product import Product
from myapp.models.order import Order
from myapp.extensions import db


def create_user(db_session, **overrides) -> User:
    defaults = {
        "email": f"user-{id(overrides)}@example.com",
        "name": "Test User",
        "is_active": True,
    }
    defaults.update(overrides)
    user = User(**defaults)
    user.set_password(overrides.get("password", "testpass123"))
    db_session.add(user)
    db_session.flush()
    return user


def create_product(db_session, **overrides) -> Product:
    defaults = {
        "name": "Test Product",
        "price": 1000,
        "sku": f"TST-{id(overrides):06d}",
        "is_available": True,
    }
    defaults.update(overrides)
    product = Product(**defaults)
    db_session.add(product)
    db_session.flush()
    return product


# tests/conftest.py - expose as fixtures
@pytest.fixture
def make_user(db_session):
    def _make_user(**kwargs):
        return create_user(db_session, **kwargs)
    return _make_user


@pytest.fixture
def make_product(db_session):
    def _make_product(**kwargs):
        return create_product(db_session, **kwargs)
    return _make_product
```

## Authenticated Requests

```python
# tests/conftest.py
@pytest.fixture
def authenticated_client(app, db_session, make_user):
    """Client that is logged in as a test user."""
    user = make_user(email="auth@example.com")
    client = app.test_client()

    with client.session_transaction() as session:
        session["_user_id"] = str(user.id)

    client.user = user  # Attach for test access
    return client


# In tests:
def test_authenticated_user_can_create_order(authenticated_client, make_product, db_session):
    product = make_product(price=2500)

    response = authenticated_client.post(
        "/orders/",
        json={"product_id": product.id, "quantity": 2},
    )

    assert response.status_code == 201
    assert response.get_json()["total"] == 5000


def test_unauthenticated_user_cannot_create_order(client, make_product):
    product = make_product()

    response = client.post(
        "/orders/",
        json={"product_id": product.id},
    )

    assert response.status_code == 401
```

## Mocking External Services

```python
# WRONG - mocking internal classes
from unittest.mock import patch

def test_create_order(client, db_session):
    with patch("myapp.models.order.Order.place") as mock_place:
        mock_place.return_value = {"id": 1}
        response = client.post("/orders/", json={"product_id": 1})
    # You just tested that mock returns what you told it to. Useless.


# RIGHT - mock external boundaries only with responses
import responses

@responses.activate
def test_payment_processing(authenticated_client, make_product, db_session):
    product = make_product(price=5000)
    responses.post(
        "https://api.stripe.com/v1/charges",
        json={"id": "ch_123", "status": "succeeded"},
        status=200,
    )

    response = authenticated_client.post(
        "/orders/",
        json={"product_id": product.id, "quantity": 1, "payment_token": "tok_visa"},
    )

    assert response.status_code == 201
    assert len(responses.calls) == 1


# RIGHT - mock at the boundary for email
def test_registration_sends_welcome_email(client, db_session, mocker):
    mock_send = mocker.patch("myapp.services.email.send_welcome_email")

    response = client.post(
        "/users/",
        json={"email": "new@example.com", "name": "New User", "password": "secret123"},
    )

    assert response.status_code == 201
    mock_send.assert_called_once_with("new@example.com")
```

## Model Tests

```python
# tests/models/test_order.py
def test_place_calculates_total(db_session, make_user, make_product):
    user = make_user()
    product = make_product(price=1500)

    order = Order.place(user=user, product=product, quantity=3)
    db_session.flush()

    assert order.total == 4500
    assert order.status == "pending"
    assert order.user == user


def test_cancel_pending_order(db_session, make_user, make_product):
    user = make_user()
    product = make_product()
    order = Order.place(user=user, product=product)
    db_session.flush()

    order.cancel()

    assert order.status == "cancelled"


def test_cannot_cancel_fulfilled_order(db_session, make_user, make_product):
    user = make_user()
    product = make_product()
    order = Order.place(user=user, product=product)
    order.fulfill()
    db_session.flush()

    with pytest.raises(ValueError, match="Cannot cancel"):
        order.cancel()
```

## Quick Reference

| Do | Don't |
|----|-------|
| `pytest` with fixtures | `unittest.TestCase` |
| `create_app(TestConfig)` | Mutate production app config |
| `client.get()` / `client.post()` | Call route functions directly |
| Factory functions for test data | Inline object creation |
| `responses` for external APIs | Mock internal models/services |
| Descriptive test names | `test_1`, `test_create` |
| `db_session.rollback()` in teardown | Shared state between tests |
| Assert response status AND body | Only check status codes |

## Common Mistakes

1. **Testing mocks** - If you mock the thing being tested, the test proves nothing
2. **Shared test state** - Each test must start with a clean database
3. **Testing internals instead of HTTP** - Route tests go through `client`, model tests call methods directly
4. **Missing error case tests** - Test 404s, 401s, 409s, validation errors
5. **No test config** - Always use `TESTING=True` and a separate database
6. **Vague test names** - `test_user_cannot_cancel_fulfilled_order` tells you exactly what broke

**Remember:** Tests verify behavior through the same interface your users see -- HTTP for routes, method calls for models.
