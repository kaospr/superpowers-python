---
name: django-model-conventions
description: Use when creating or modifying Django models, adding domain logic, defining managers, or designing query interfaces
---

# Django Model Conventions

Using **django-model-conventions** to guide model development.

Models own all domain logic. They provide clean, intent-based interfaces and hide implementation details.

## Core Principles

1. **Business logic lives here** - Models own ALL domain logic, not views or serializers
2. **Clean interfaces** - Expose intent-based methods, hide implementation
3. **Custom managers and querysets** - Encapsulate query logic in managers, not views
4. **`__str__` on every model** - No exceptions. Admin and debugging depend on it
5. **Proper Meta class** - Ordering, constraints, indexes, verbose names
6. **Signals used sparingly** - Prefer explicit method calls. Signals for decoupled cross-app communication only
7. **Avoid N+1** - Use `select_related` and `prefetch_related` at the manager level
8. **F() and Q() expressions** - Database-level operations, not Python-level

## Clean Interfaces

```python
# WRONG - leaking implementation into views
# views.py
class OrderViewSet(viewsets.ModelViewSet):
    def perform_create(self, serializer):
        order = serializer.save()
        order.status = "confirmed"
        order.confirmed_at = timezone.now()
        order.save()
        for item in order.items.all():
            item.product.stock -= item.quantity
            item.product.save()


# RIGHT - clean interface on the model
# models.py
class Order(models.Model):
    status = models.CharField(max_length=20, default="pending")
    confirmed_at = models.DateTimeField(null=True, blank=True)

    def confirm(self):
        """Confirm the order and reserve inventory."""
        self.status = "confirmed"
        self.confirmed_at = timezone.now()
        self.save(update_fields=["status", "confirmed_at"])
        self._reserve_inventory()

    def _reserve_inventory(self):
        for item in self.items.select_related("product"):
            item.product.decrement_stock(item.quantity)


# views.py - thin
class OrderViewSet(viewsets.ModelViewSet):
    def perform_create(self, serializer):
        order = serializer.save(customer=self.request.user)
        order.confirm()
```

## Custom Managers and QuerySets

```python
# WRONG - query logic scattered in views
# views.py
def get_queryset(self):
    return Article.objects.filter(
        status="published",
        published_at__lte=timezone.now(),
    ).exclude(
        flags__count__gte=3,
    ).select_related("author")


# RIGHT - encapsulated in a custom queryset
class ArticleQuerySet(models.QuerySet):
    def published(self):
        return self.filter(
            status="published",
            published_at__lte=timezone.now(),
        )

    def unflagged(self):
        return self.exclude(flags__count__gte=3)

    def with_author(self):
        return self.select_related("author")

    def visible(self):
        return self.published().unflagged().with_author()


class ArticleManager(models.Manager):
    def get_queryset(self):
        return ArticleQuerySet(self.model, using=self._db)

    def visible(self):
        return self.get_queryset().visible()


class Article(models.Model):
    title = models.CharField(max_length=200)
    status = models.CharField(max_length=20, default="draft")
    published_at = models.DateTimeField(null=True, blank=True)
    author = models.ForeignKey("auth.User", on_delete=models.CASCADE)

    objects = ArticleManager()

    class Meta:
        ordering = ["-published_at"]
        indexes = [
            models.Index(fields=["status", "published_at"]),
        ]

    def __str__(self):
        return self.title
```

Views then call `Article.objects.visible()` — one clean call.

## Model Organization

Order within a model class:

1. Constants and choices
2. Fields
3. Manager assignment
4. `Meta` class
5. `__str__`
6. `save()` / `clean()` overrides
7. Properties
8. Public methods
9. Private methods

```python
class Subscription(models.Model):
    # 1. Constants and choices
    class Plan(models.TextChoices):
        FREE = "free", "Free"
        PRO = "pro", "Professional"
        ENTERPRISE = "enterprise", "Enterprise"

    # 2. Fields
    user = models.OneToOneField("auth.User", on_delete=models.CASCADE)
    plan = models.CharField(max_length=20, choices=Plan.choices, default=Plan.FREE)
    started_at = models.DateTimeField(auto_now_add=True)
    expires_at = models.DateTimeField(null=True, blank=True)

    # 3. Manager
    objects = SubscriptionManager()

    # 4. Meta
    class Meta:
        ordering = ["-started_at"]
        constraints = [
            models.UniqueConstraint(fields=["user"], name="unique_active_subscription"),
        ]

    # 5. __str__
    def __str__(self):
        return f"{self.user} - {self.get_plan_display()}"

    # 6. clean
    def clean(self):
        if self.plan != self.Plan.FREE and not self.expires_at:
            raise ValidationError("Paid plans must have an expiration date.")

    # 7. Properties
    @property
    def is_active(self):
        if self.expires_at is None:
            return True
        return self.expires_at > timezone.now()

    # 8. Public methods
    def upgrade(self, new_plan):
        if new_plan == self.plan:
            raise ValueError("Already on this plan.")
        self.plan = new_plan
        self.save(update_fields=["plan"])

    def renew(self, duration_days=30):
        self.expires_at = timezone.now() + timedelta(days=duration_days)
        self.save(update_fields=["expires_at"])
```

## Validators

```python
# WRONG - validation logic in views or serializers only
# serializers.py
class ProfileSerializer(serializers.ModelSerializer):
    def validate_age(self, value):
        if value < 13:
            raise serializers.ValidationError("Must be at least 13.")
        return value


# RIGHT - validators on the model so they apply everywhere
from django.core.validators import MinValueValidator

class Profile(models.Model):
    age = models.PositiveIntegerField(validators=[MinValueValidator(13)])
    website = models.URLField(blank=True)

    def clean(self):
        if self.website and "example.com" in self.website:
            raise ValidationError({"website": "Example domains are not allowed."})
```

## F() and Q() Expressions

```python
# WRONG - loading into Python to do math
products = Product.objects.all()
for product in products:
    product.price = product.price * 1.10
    product.save()


# RIGHT - database-level update with F()
from django.db.models import F

Product.objects.filter(category="electronics").update(price=F("price") * 1.10)


# WRONG - chained excludes for OR conditions
articles = Article.objects.filter(status="published").exclude(
    author=None
)  # What about drafts by staff?


# RIGHT - explicit Q() for complex lookups
from django.db.models import Q

Article.objects.filter(
    Q(status="published") | Q(author__is_staff=True),
    created_at__gte=last_week,
)
```

## Avoiding N+1 Queries

```python
# WRONG - N+1 on every access
def get_queryset(self):
    return Order.objects.all()
    # Template or serializer accesses order.customer.name => 1 query per order


# RIGHT - eager loading at the queryset level
class OrderQuerySet(models.QuerySet):
    def with_details(self):
        return self.select_related(
            "customer", "shipping_address"
        ).prefetch_related(
            "items__product",
        )


# Use select_related for ForeignKey/OneToOne (SQL JOIN)
# Use prefetch_related for ManyToMany/reverse FK (separate query + Python join)
```

## Signals — Use Sparingly

```python
# WRONG - signal for same-model logic
@receiver(post_save, sender=Order)
def update_order_total(sender, instance, **kwargs):
    instance.total = sum(i.subtotal for i in instance.items.all())
    instance.save()  # Infinite loop risk!


# RIGHT - explicit method call
class Order(models.Model):
    def recalculate_total(self):
        self.total = self.items.aggregate(total=Sum("subtotal"))["total"] or 0
        self.save(update_fields=["total"])


# ACCEPTABLE - signal for cross-app, decoupled communication
@receiver(post_save, sender=Order)
def notify_warehouse(sender, instance, created, **kwargs):
    if created:
        warehouse_notify.delay(instance.pk)
```

## Quick Reference

| Do | Don't |
|----|-------|
| `__str__` on every model | Leave `__str__` undefined |
| Custom managers for queries | Query logic in views |
| `F()` for database math | Python-level arithmetic on querysets |
| `Q()` for complex lookups | Chained filter/exclude gymnastics |
| `select_related` / `prefetch_related` | Access related objects without eager loading |
| Validators on model fields | Validation only in serializers |
| `update_fields` in `save()` | Bare `save()` updating all columns |
| TextChoices for enums | Magic strings for status fields |
| Explicit method calls | Signals for same-model logic |
| `Meta` with ordering, indexes, constraints | Missing Meta class |

## Common Mistakes

1. **Anemic models** - Business logic belongs in models, not views or serializers
2. **Missing `__str__`** - Every model must define it. Admin and logging depend on it
3. **N+1 queries** - Use `select_related` and `prefetch_related` in custom querysets
4. **Bare `save()`** - Use `update_fields` to avoid race conditions and unnecessary writes
5. **Signal spaghetti** - Prefer explicit method calls. Signals are for decoupled cross-app events only
6. **Magic strings** - Use `TextChoices` for any field with a fixed set of values
7. **Query logic in views** - Encapsulate in managers and querysets

**Remember:** Models are the domain. Rich interfaces, hidden implementation, clean querysets.
