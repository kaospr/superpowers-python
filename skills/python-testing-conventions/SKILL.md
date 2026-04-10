---
name: python-testing-conventions
description: Use when creating or modifying Python tests with pytest -- fixtures, parametrize, mocking strategy, markers, or test organization
---

# Python Testing Conventions

Using **python-testing-conventions** to guide pytest test development.

Tests verify behavior, not implementation. Plain asserts, proper fixtures, mocks only at boundaries.

## Core Principles

1. **pytest, not unittest** - No `unittest.TestCase`, no `self.assertEqual`. Plain `assert`
2. **Fixtures with proper scope** - `conftest.py` for shared fixtures, explicit scope declarations
3. **Parametrize for variations** - `@pytest.mark.parametrize` instead of copy-pasted tests
4. **Mock at boundaries only** - External APIs, file systems, clocks. Never mock the thing under test
5. **Test names describe behavior** - `test_expired_token_returns_401` not `test_token_3`
6. **tmp_path for file ops** - Built-in fixture, automatic cleanup
7. **Markers for categorization** - `@pytest.mark.slow`, `@pytest.mark.integration`
8. **Branch coverage in CI** - `pytest-cov` with `--cov-branch` flag

## Plain Assert, Not unittest

```python
# WRONG - unittest style
import unittest

class TestUser(unittest.TestCase):
    def test_full_name(self):
        user = User(first="Jane", last="Doe")
        self.assertEqual(user.full_name, "Jane Doe")
        self.assertTrue(user.is_active)
        self.assertIsNotNone(user.created_at)
        self.assertIn("Jane", user.full_name)


# RIGHT - plain pytest assert with introspection
def test_full_name():
    user = User(first="Jane", last="Doe")

    assert user.full_name == "Jane Doe"
    assert user.is_active
    assert user.created_at is not None
    assert "Jane" in user.full_name
```

## Fixtures in conftest.py

```python
# WRONG - repeated setup in every test file
def test_send_invoice():
    db = Database("sqlite:///:memory:")
    db.create_tables()
    user = db.create_user(email="a@b.com")
    invoice = db.create_invoice(user_id=user.id, amount=1000)
    # ... 10 lines of setup before the actual test


# RIGHT - fixtures with proper scope in conftest.py
# tests/conftest.py
import pytest

@pytest.fixture(scope="session")
def db():
    """Database connection shared across the entire test session."""
    database = Database("sqlite:///:memory:")
    database.create_tables()
    yield database
    database.close()


@pytest.fixture(scope="function")
def db_session(db):
    """Fresh transaction for each test, rolled back after."""
    session = db.new_session()
    yield session
    session.rollback()


@pytest.fixture
def make_user(db_session):
    """Factory fixture for creating test users."""
    def _make_user(**overrides):
        defaults = {"email": "test@example.com", "name": "Test User", "is_active": True}
        defaults.update(overrides)
        return db_session.create_user(**defaults)
    return _make_user


@pytest.fixture
def make_invoice(db_session, make_user):
    def _make_invoice(**overrides):
        if "user_id" not in overrides:
            user = make_user()
            overrides["user_id"] = user.id
        defaults = {"amount": 1000, "status": "draft"}
        defaults.update(overrides)
        return db_session.create_invoice(**defaults)
    return _make_invoice


# tests/test_invoicing.py - clean, focused tests
def test_send_invoice_changes_status(make_invoice):
    invoice = make_invoice(status="draft")

    invoice.send()

    assert invoice.status == "sent"
    assert invoice.sent_at is not None
```

## Parametrize for Variations

```python
# WRONG - copy-pasted tests
def test_validate_email_valid():
    assert validate_email("user@example.com") is True

def test_validate_email_no_at():
    assert validate_email("userexample.com") is False

def test_validate_email_no_domain():
    assert validate_email("user@") is False

def test_validate_email_empty():
    assert validate_email("") is False


# RIGHT - parametrize
@pytest.mark.parametrize("email, expected", [
    ("user@example.com", True),
    ("name+tag@domain.co.uk", True),
    ("userexample.com", False),
    ("user@", False),
    ("", False),
    ("@domain.com", False),
])
def test_validate_email(email, expected):
    assert validate_email(email) is expected


# RIGHT - parametrize with ids for clear failure messages
@pytest.mark.parametrize("amount, currency, expected", [
    (1000, "usd", "$10.00"),
    (1000, "eur", "EUR10.00"),
    (50, "usd", "$0.50"),
    (0, "usd", "$0.00"),
], ids=["usd-whole", "eur-whole", "usd-cents", "zero"])
def test_format_price(amount, currency, expected):
    assert format_price(amount, currency) == expected
```

## Mock at Boundaries Only

```python
# WRONG - mocking the thing under test
def test_process_payment(mocker):
    mock_order = mocker.Mock()
    mock_order.total = 5000
    mock_order.process = mocker.Mock(return_value=True)

    result = mock_order.process()

    assert result is True  # Congratulations, you tested Mock.__call__


# WRONG - mocking internal collaborators
def test_create_user(mocker):
    mocker.patch("myapp.models.User.save")
    mocker.patch("myapp.services.email.send_welcome")

    user = create_user("test@example.com", "Test")

    assert user.email == "test@example.com"
    # Saved? Who knows. Email sent? Who knows. Mocks say yes.


# RIGHT - mock external boundaries
def test_create_user_sends_welcome_email(mocker, db_session):
    mock_send = mocker.patch("myapp.services.email.send_welcome_email")

    user = create_user(db_session, email="test@example.com", name="Test")

    assert user.id is not None  # Actually saved
    mock_send.assert_called_once_with("test@example.com", "Test")


# RIGHT - responses library for HTTP boundaries
import responses

@responses.activate
def test_fetch_exchange_rate():
    responses.get(
        "https://api.exchangerate.host/latest",
        json={"rates": {"EUR": 0.85}},
    )

    rate = fetch_exchange_rate("EUR")

    assert rate == 0.85
```

## tmp_path for File Operations

```python
# WRONG - writing to fixed paths, no cleanup
def test_export_csv():
    export_to_csv([{"name": "Alice"}], "/tmp/test_output.csv")
    with open("/tmp/test_output.csv") as f:
        assert "Alice" in f.read()
    os.remove("/tmp/test_output.csv")  # Easy to forget


# RIGHT - tmp_path fixture, automatic cleanup
def test_export_csv(tmp_path):
    output = tmp_path / "output.csv"

    export_to_csv([{"name": "Alice"}, {"name": "Bob"}], output)

    content = output.read_text()
    assert "Alice" in content
    assert "Bob" in content


def test_import_csv(tmp_path):
    input_file = tmp_path / "input.csv"
    input_file.write_text("name,age\nAlice,30\nBob,25\n")

    records = import_csv(input_file)

    assert len(records) == 2
    assert records[0]["name"] == "Alice"
```

## Markers for Categorization

```python
# pyproject.toml
# [tool.pytest.ini_options]
# markers = [
#     "slow: marks tests as slow (deselect with '-m \"not slow\"')",
#     "integration: marks tests that hit external services",
#     "unit: marks pure unit tests",
# ]

@pytest.mark.slow
def test_generate_large_report(make_invoice):
    invoices = [make_invoice() for _ in range(1000)]
    report = generate_report(invoices)
    assert len(report.pages) > 0


@pytest.mark.integration
@responses.activate
def test_stripe_webhook_processing(client):
    # ... integration test with external service
    pass
```

```bash
# Run only fast tests during development
pytest -m "not slow"

# Run integration tests in CI
pytest -m integration
```

## Exception Testing

```python
# RIGHT - test exceptions with pytest.raises
def test_withdraw_insufficient_funds():
    account = Account(balance=100)

    with pytest.raises(InsufficientFundsError, match="Cannot withdraw 200"):
        account.withdraw(200)

    assert account.balance == 100  # Balance unchanged


def test_divide_by_zero():
    with pytest.raises(ZeroDivisionError):
        divide(10, 0)
```

## Coverage Configuration

```toml
# pyproject.toml
[tool.pytest.ini_options]
testpaths = ["tests"]
addopts = "--cov=myapp --cov-branch --cov-report=term-missing --cov-fail-under=90"

[tool.coverage.run]
branch = true
source = ["myapp"]

[tool.coverage.report]
exclude_lines = [
    "pragma: no cover",
    "if TYPE_CHECKING:",
    "if __name__ == .__main__.",
]
```

## Quick Reference

| Do | Don't |
|----|-------|
| `assert x == y` | `self.assertEqual(x, y)` |
| `conftest.py` for shared fixtures | Setup repeated in every file |
| `@pytest.mark.parametrize` | Copy-pasted test variations |
| Mock external APIs (HTTP, email) | Mock the class under test |
| `tmp_path` for file operations | Hardcoded `/tmp/` paths |
| `pytest.raises(ExcType, match=...)` | Bare `try/except` in tests |
| Descriptive test names | `test_1`, `test_case_a` |
| `--cov-branch` for branch coverage | Line-only coverage |
| Factory fixtures (`make_user`) | Inline construction everywhere |
| Markers for test categories | All tests always run together |

## Common Mistakes

1. **Testing mocks** - If you mock the subject, you test nothing. Mock boundaries, not internals
2. **unittest style** - Use plain `assert`. pytest introspection gives better failure messages
3. **Fixture scope too broad** - `session` scope for DB connections, `function` scope for data. Never share mutable state
4. **No parametrize** - If you have 3+ tests that differ only by input/output, use parametrize
5. **Missing branch coverage** - Line coverage misses untested `else` branches. Always use `--cov-branch`
6. **Test names that say nothing** - A failing `test_expired_token_returns_401` tells you what broke without reading code

**Remember:** Tests prove behavior with real objects. Mocks are for boundaries, not shortcuts.
