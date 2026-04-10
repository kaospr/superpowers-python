---
name: django-testing-conventions
description: Use when creating or modifying Django tests, writing fixtures, or setting up test infrastructure
---

# Django Testing Conventions

Using **django-testing-conventions** to guide test development.

Tests verify behavior, not implementation. Real data, real objects, clear intent.

## Core Principles

1. **pytest-django, not unittest** - Use pytest with pytest-django, not Django's TestCase
2. **Factory Boy with explicit attributes** - No reliance on opaque defaults
3. **DRF APIClient for request tests** - Use `rest_framework.test.APIClient`
4. **Never test mocked behavior** - If you mock it, you are not testing it
5. **responses/httpretty for external APIs** - Mock the HTTP boundary, not internal classes
6. **Minimal fixtures** - Create only what each test needs
7. **pytest.fixture for shared setup** - Not class-based setUp methods
8. **parametrize for variations** - Not copy-pasted tests with one value changed
9. **Test names describe behavior** - `test_expired_subscription_cannot_renew` not `test_renew_3`
10. **pytest-cov for coverage** - Measure what you test

## pytest-django Setup

```python
# WRONG - Django's unittest style
from django.test import TestCase

class ArticleTestCase(TestCase):
    def setUp(self):
        self.user = User.objects.create_user(username="testuser", password="pass")
        self.article = Article.objects.create(title="Test", author=self.user)

    def test_article_str(self):
        self.assertEqual(str(self.article), "Test")

    def test_article_publish(self):
        self.article.publish()
        self.assertTrue(self.article.is_published)


# RIGHT - pytest-django style
import pytest
from tests.factories import ArticleFactory, UserFactory


@pytest.mark.django_db
class TestArticle:
    def test_str_returns_title(self):
        article = ArticleFactory(title="Django Testing Guide")
        assert str(article) == "Django Testing Guide"

    def test_publish_sets_published_status(self):
        article = ArticleFactory(status="draft")
        article.publish()
        assert article.is_published is True
        assert article.published_at is not None
```

## Factory Boy

```python
# WRONG - opaque factory with hidden defaults
class UserFactory(factory.django.DjangoModelFactory):
    class Meta:
        model = User

    username = factory.Sequence(lambda n: f"user{n}")
    email = factory.LazyAttribute(lambda o: f"{o.username}@example.com")
    is_staff = True  # Hidden default — tests silently get staff users
    role = "admin"   # Buried assumption


# RIGHT - minimal factory, explicit attributes in tests
class UserFactory(factory.django.DjangoModelFactory):
    class Meta:
        model = User

    username = factory.Sequence(lambda n: f"user{n}")
    email = factory.LazyAttribute(lambda o: f"{o.username}@example.com")

    class Params:
        admin = factory.Trait(is_staff=True, role="admin")
        staff = factory.Trait(is_staff=True, role="staff")


class ArticleFactory(factory.django.DjangoModelFactory):
    class Meta:
        model = Article

    title = factory.Sequence(lambda n: f"Article {n}")
    author = factory.SubFactory(UserFactory)
    status = "draft"

    class Params:
        published = factory.Trait(
            status="published",
            published_at=factory.LazyFunction(timezone.now),
        )


# Tests are explicit about what matters
@pytest.mark.django_db
def test_only_admins_can_feature_articles():
    admin = UserFactory(admin=True)
    regular = UserFactory()
    article = ArticleFactory()

    assert article.can_be_featured_by(admin) is True
    assert article.can_be_featured_by(regular) is False
```

## DRF APIClient

```python
# WRONG - using Django's test client for API tests
from django.test import Client

def test_create_article(self):
    client = Client()
    client.login(username="admin", password="password")
    response = client.post(
        "/api/articles/",
        data='{"title": "New"}',
        content_type="application/json",
    )


# RIGHT - DRF APIClient with force_authenticate
import pytest
from rest_framework.test import APIClient
from rest_framework import status


@pytest.fixture
def api_client():
    return APIClient()


@pytest.fixture
def authenticated_client(api_client):
    user = UserFactory()
    api_client.force_authenticate(user=user)
    return api_client


@pytest.mark.django_db
class TestArticleAPI:
    def test_create_article(self, authenticated_client):
        payload = {"title": "New Article", "body": "Content here."}
        response = authenticated_client.post("/api/v1/articles/", payload, format="json")

        assert response.status_code == status.HTTP_201_CREATED
        assert response.data["title"] == "New Article"
        assert Article.objects.filter(title="New Article").exists()

    def test_create_article_requires_authentication(self, api_client):
        payload = {"title": "New Article", "body": "Content here."}
        response = api_client.post("/api/v1/articles/", payload, format="json")

        assert response.status_code == status.HTTP_401_UNAUTHORIZED

    def test_list_articles_paginates(self, authenticated_client):
        ArticleFactory.create_batch(30)
        response = authenticated_client.get("/api/v1/articles/")

        assert response.status_code == status.HTTP_200_OK
        assert "results" in response.data
        assert len(response.data["results"]) == 25  # Page size
```

## External API Mocking

```python
# WRONG - mocking internal classes
from unittest.mock import patch

@patch("myapp.services.stripe.Charge.create")
def test_payment(mock_charge):
    mock_charge.return_value = {"id": "ch_123", "status": "succeeded"}
    result = process_payment(amount=1000)
    assert result.success  # You're testing your mock, not your code


# RIGHT - mock the HTTP boundary with responses
import responses


@responses.activate
@pytest.mark.django_db
def test_payment_processes_successful_charge():
    responses.add(
        responses.POST,
        "https://api.stripe.com/v1/charges",
        json={"id": "ch_123", "status": "succeeded", "amount": 1000},
        status=200,
    )

    order = OrderFactory(total=1000)
    result = order.process_payment()

    assert result.is_successful is True
    assert order.payment_status == "paid"
    assert len(responses.calls) == 1


@responses.activate
@pytest.mark.django_db
def test_payment_handles_stripe_failure():
    responses.add(
        responses.POST,
        "https://api.stripe.com/v1/charges",
        json={"error": {"message": "Card declined"}},
        status=402,
    )

    order = OrderFactory(total=1000)
    result = order.process_payment()

    assert result.is_successful is False
    assert order.payment_status == "failed"
```

## pytest Fixtures

```python
# WRONG - class-based setUp with everything
class TestOrderWorkflow(TestCase):
    def setUp(self):
        self.user = User.objects.create_user(...)
        self.product1 = Product.objects.create(...)
        self.product2 = Product.objects.create(...)
        self.order = Order.objects.create(...)
        self.item1 = OrderItem.objects.create(...)
        self.item2 = OrderItem.objects.create(...)
        # Every test pays for this setup even if it only needs user


# RIGHT - composable fixtures, each test uses what it needs
@pytest.fixture
def customer():
    return UserFactory()


@pytest.fixture
def product():
    return ProductFactory(price=Decimal("29.99"), stock=10)


@pytest.fixture
def order_with_items(customer, product):
    order = OrderFactory(customer=customer)
    OrderItemFactory(order=order, product=product, quantity=2)
    return order


@pytest.mark.django_db
def test_order_total_includes_all_items(order_with_items):
    assert order_with_items.calculate_total() == Decimal("59.98")


@pytest.mark.django_db
def test_new_customer_has_no_orders(customer):
    assert customer.orders.count() == 0
```

## pytest.mark.parametrize

```python
# WRONG - copy-pasted tests
def test_free_plan_has_5_project_limit():
    sub = SubscriptionFactory(plan="free")
    assert sub.project_limit == 5

def test_pro_plan_has_50_project_limit():
    sub = SubscriptionFactory(plan="pro")
    assert sub.project_limit == 50

def test_enterprise_plan_has_unlimited_projects():
    sub = SubscriptionFactory(plan="enterprise")
    assert sub.project_limit is None


# RIGHT - parametrize for variations
@pytest.mark.django_db
@pytest.mark.parametrize(
    "plan,expected_limit",
    [
        ("free", 5),
        ("pro", 50),
        ("enterprise", None),
    ],
)
def test_plan_project_limits(plan, expected_limit):
    subscription = SubscriptionFactory(plan=plan)
    assert subscription.project_limit == expected_limit


# RIGHT - parametrize for validation rules
@pytest.mark.django_db
@pytest.mark.parametrize(
    "age,is_valid",
    [
        (12, False),
        (13, True),
        (25, True),
        (0, False),
        (-1, False),
    ],
)
def test_profile_age_validation(age, is_valid):
    profile = ProfileFactory.build(age=age)
    if is_valid:
        profile.full_clean()  # Should not raise
    else:
        with pytest.raises(ValidationError):
            profile.full_clean()
```

## Test Names Describe Behavior

```python
# WRONG - vague names
def test_order():
    ...

def test_order_2():
    ...

def test_edge_case():
    ...


# RIGHT - names describe the behavior being verified
def test_order_with_expired_coupon_does_not_apply_discount():
    ...

def test_cancelled_order_releases_reserved_inventory():
    ...

def test_user_cannot_create_duplicate_subscription():
    ...
```

## Model Tests

```python
@pytest.mark.django_db
class TestOrder:
    def test_confirm_sets_status_and_timestamp(self):
        order = OrderFactory(status="pending")
        order.confirm()

        order.refresh_from_db()
        assert order.status == "confirmed"
        assert order.confirmed_at is not None

    def test_confirm_reserves_inventory(self):
        product = ProductFactory(stock=10)
        order = OrderFactory(status="pending")
        OrderItemFactory(order=order, product=product, quantity=3)

        order.confirm()

        product.refresh_from_db()
        assert product.stock == 7

    def test_cancel_already_shipped_raises(self):
        order = OrderFactory(status="shipped")

        with pytest.raises(ValueError, match="Cannot cancel a shipped order"):
            order.cancel()

    def test_str_returns_order_number(self):
        order = OrderFactory(number="ORD-001")
        assert str(order) == "ORD-001"
```

## Coverage

```ini
# pytest.ini or pyproject.toml
[tool:pytest]
addopts = --cov=myapp --cov-report=term-missing --cov-fail-under=90

# pyproject.toml alternative
[tool.pytest.ini_options]
addopts = "--cov=myapp --cov-report=term-missing --cov-fail-under=90"
```

```bash
# Run with coverage
pytest --cov=myapp --cov-report=html
```

## Quick Reference

| Do | Don't |
|----|-------|
| pytest + pytest-django | Django TestCase / unittest |
| `Factory.build()` when DB not needed | `Factory.create()` for everything |
| Explicit factory attributes | Rely on hidden factory defaults |
| `force_authenticate` | `client.login()` with passwords |
| `responses` for external APIs | `unittest.mock.patch` on internals |
| `pytest.fixture` for shared setup | Class-based `setUp` |
| `parametrize` for variations | Copy-pasted tests |
| `test_expired_sub_cannot_renew` | `test_renew_3` |
| `refresh_from_db()` after mutations | Assert on stale in-memory objects |
| `pytest-cov` with fail-under | No coverage measurement |

## Common Mistakes

1. **Testing mocks** - If you mock it, you are testing your mock, not your code
2. **Opaque factory defaults** - Use traits and explicit attributes so tests are self-documenting
3. **Missing `@pytest.mark.django_db`** - Required for any test that touches the database
4. **Not calling `refresh_from_db()`** - After model mutations, refresh before asserting DB state
5. **Giant setUp** - Fixtures should be composable. Each test uses only what it needs
6. **Asserting only status codes** - Check response data, database state, and side effects
7. **Brittle ordering assertions** - Use `set()` or sort when order does not matter

**Remember:** Tests verify behavior, not implementation. Real objects, explicit setup, clear intent.
