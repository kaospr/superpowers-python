---
name: flask-model-conventions
description: Use when creating or modifying Flask-SQLAlchemy models, adding domain logic, defining relationships, or designing query interfaces
---

# Flask-SQLAlchemy Model Conventions

Using **flask-model-conventions** to guide Flask model development.

Models own all domain logic. They provide clean interfaces and hide implementation details.

## Core Principles

1. **Business logic lives here** - Models own ALL domain logic, not route handlers
2. **Mapped[] annotations** - Use SQLAlchemy 2.0 style with `Mapped[]` and `mapped_column()`
3. **Clean interfaces** - Expose intent-based methods, hide implementation
4. **Relationships with back_populates** - Always explicit, never `backref`
5. **Session discipline** - Models never call `db.session.commit()`. Routes and services commit
6. **Avoid N+1** - Use `joinedload()` and `selectinload()` for relationship access
7. **Every model gets __repr__** - Debugging demands readable representations

## SQLAlchemy 2.0 Style

```python
# WRONG - legacy SQLAlchemy style
class User(db.Model):
    id = db.Column(db.Integer, primary_key=True)
    email = db.Column(db.String(255), nullable=False, unique=True)
    name = db.Column(db.String(100), nullable=False)
    is_active = db.Column(db.Boolean, default=True)
    orders = db.relationship("Order", backref="user")
```

```python
# RIGHT - SQLAlchemy 2.0 with Mapped[] annotations
from __future__ import annotations
from myapp.extensions import db
from sqlalchemy.orm import Mapped, mapped_column, relationship

class User(db.Model):
    __tablename__ = "users"

    id: Mapped[int] = mapped_column(primary_key=True)
    email: Mapped[str] = mapped_column(db.String(255), unique=True)
    name: Mapped[str] = mapped_column(db.String(100))
    is_active: Mapped[bool] = mapped_column(default=True)

    orders: Mapped[list[Order]] = relationship(back_populates="user")

    def __repr__(self) -> str:
        return f"<User {self.id}: {self.email}>"

    def __str__(self) -> str:
        return self.name
```

## Clean Interfaces

```python
# WRONG - leaking implementation to route handlers
# In a route:
user = User.query.get(user_id)
order = Order(
    user_id=user.id,
    product_id=product.id,
    quantity=quantity,
    total=product.price * quantity,
    status="pending",
)
db.session.add(order)
```

```python
# RIGHT - intent-based model methods
class Order(db.Model):
    __tablename__ = "orders"

    id: Mapped[int] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(db.ForeignKey("users.id"))
    product_id: Mapped[int] = mapped_column(db.ForeignKey("products.id"))
    quantity: Mapped[int] = mapped_column(default=1)
    total: Mapped[int] = mapped_column()  # cents
    status: Mapped[str] = mapped_column(db.String(20), default="pending")

    user: Mapped[User] = relationship(back_populates="orders")
    product: Mapped[Product] = relationship(back_populates="orders")

    def __repr__(self) -> str:
        return f"<Order {self.id}: {self.status}>"

    @classmethod
    def place(cls, user: User, product: Product, quantity: int = 1) -> Order:
        """Place a new order, calculating total from product price."""
        order = cls(
            user=user,
            product=product,
            quantity=quantity,
            total=product.price * quantity,
        )
        db.session.add(order)
        return order

    def cancel(self) -> None:
        if self.status != "pending":
            raise ValueError(f"Cannot cancel order in '{self.status}' status")
        self.status = "cancelled"

    def fulfill(self) -> None:
        if self.status != "pending":
            raise ValueError(f"Cannot fulfill order in '{self.status}' status")
        self.status = "fulfilled"

    @property
    def is_cancellable(self) -> bool:
        return self.status == "pending"
```

```python
# In the route handler - thin and clean
@bp.post("/")
@login_required
def create():
    data = create_order_schema.load(request.get_json())
    product = db.get_or_404(Product, data["product_id"])
    order = Order.place(user=current_user, product=product, quantity=data["quantity"])
    db.session.commit()
    return order.to_dict(), 201
```

## Session Discipline

```python
# WRONG - model commits its own session
class User(db.Model):
    def deactivate(self) -> None:
        self.is_active = False
        db.session.commit()  # Never commit inside model methods

    @classmethod
    def register(cls, email: str, name: str, password: str) -> User:
        user = cls(email=email, name=name)
        user.set_password(password)
        db.session.add(user)
        db.session.commit()  # Never commit inside model methods
        return user
```

```python
# RIGHT - model mutates, caller commits
class User(db.Model):
    def deactivate(self) -> None:
        self.is_active = False

    @classmethod
    def register(cls, email: str, name: str, password: str) -> User:
        user = cls(email=email, name=name)
        user.set_password(password)
        db.session.add(user)
        return user


# In route handler:
@bp.post("/<int:user_id>/deactivate")
@login_required
def deactivate(user_id: int):
    user = db.get_or_404(User, user_id)
    user.deactivate()
    db.session.commit()  # Caller commits
    return "", 204
```

## Avoiding N+1 Queries

```python
# WRONG - N+1 query: one query per user's orders
users = User.query.all()
for user in users:
    print(user.orders)  # Lazy load triggers query per user


# RIGHT - eager loading
from sqlalchemy.orm import joinedload, selectinload

# joinedload for single-value relationships (many-to-one)
order = db.session.execute(
    db.select(Order).options(joinedload(Order.user)).filter_by(id=order_id)
).scalar_one()

# selectinload for collection relationships (one-to-many)
users = db.session.execute(
    db.select(User).options(selectinload(User.orders))
).scalars().all()
```

## Model Organization

Order within each model class: columns, relationships, repr/str, class methods, instance methods, properties, private methods.

```python
class Product(db.Model):
    __tablename__ = "products"

    # Columns
    id: Mapped[int] = mapped_column(primary_key=True)
    name: Mapped[str] = mapped_column(db.String(200))
    price: Mapped[int] = mapped_column()  # cents
    sku: Mapped[str] = mapped_column(db.String(50), unique=True)
    is_available: Mapped[bool] = mapped_column(default=True)
    created_at: Mapped[datetime] = mapped_column(default=func.now())

    # Relationships
    orders: Mapped[list[Order]] = relationship(back_populates="product")
    categories: Mapped[list[Category]] = relationship(
        secondary=product_categories, back_populates="products"
    )

    # Repr
    def __repr__(self) -> str:
        return f"<Product {self.id}: {self.sku}>"

    def __str__(self) -> str:
        return self.name

    # Class methods
    @classmethod
    def find_by_sku(cls, sku: str) -> Product | None:
        return cls.query.filter_by(sku=sku).first()

    @classmethod
    def available(cls) -> list[Product]:
        return cls.query.filter_by(is_available=True).all()

    # Instance methods
    def discontinue(self) -> None:
        self.is_available = False

    # Properties
    @property
    def display_price(self) -> str:
        return f"${self.price / 100:.2f}"
```

## Serialization

```python
# RIGHT - to_dict method for JSON responses
class User(db.Model):
    # ... columns and relationships ...

    def to_dict(self) -> dict:
        return {
            "id": self.id,
            "email": self.email,
            "name": self.name,
            "is_active": self.is_active,
            "created_at": self.created_at.isoformat(),
        }

    def to_dict_with_orders(self) -> dict:
        data = self.to_dict()
        data["orders"] = [o.to_dict() for o in self.orders]
        return data
```

## Quick Reference

| Do | Don't |
|----|-------|
| `Mapped[str]` annotations | `db.Column(db.String)` legacy style |
| `back_populates` on both sides | `backref` shortcut |
| `db.session.commit()` in routes | `db.session.commit()` in models |
| `joinedload()` / `selectinload()` | Lazy loading in loops |
| Intent-based methods: `order.cancel()` | Inline state manipulation |
| `__repr__` on every model | Missing repr (unreadable debug output) |
| `@classmethod` for creation | Raw constructor calls in routes |
| `db.select(Model)` (2.0 style) | `Model.query` (legacy, but acceptable) |

## Common Mistakes

1. **Anemic models** - Business logic belongs in models, not route handlers or utility functions
2. **Committing inside models** - Let the caller control transaction boundaries
3. **Missing back_populates** - Always define both sides of relationships explicitly
4. **N+1 queries** - Use eager loading when iterating over relationships
5. **No __repr__** - Every model needs a repr for debugging. Include id and a human-readable identifier
6. **Legacy Column style** - Use `Mapped[]` with `mapped_column()` for type safety and IDE support
7. **God models** - If a model exceeds 300 lines, extract mixins or split responsibilities

**Remember:** Models are the domain. Rich interfaces, hidden implementation, session discipline.
