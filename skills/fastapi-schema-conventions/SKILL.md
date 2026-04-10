---
name: fastapi-schema-conventions
description: Use when creating or modifying Pydantic schemas, SQLAlchemy models, request/response shapes, or data validation logic
---

# FastAPI Schema Conventions

Using **fastapi-schema-conventions** to guide schema and model development.

Pydantic schemas define the API contract. SQLAlchemy models define the database contract. They are separate concerns in separate files — never conflate them.

## Core Principles

1. **Pydantic models for ALL request/response shapes** - Never accept or return raw dicts
2. **Separate schema variants** - `Create`, `Update`, `Read`, `InDB` per entity
3. **model_validator for cross-field** - `field_validator` for single-field validation
4. **ConfigDict with from_attributes** - Enable ORM mode for seamless SQLAlchemy conversion
5. **SQLAlchemy models separate from Pydantic schemas** - Different files, different concerns
6. **Mapped[] type annotations** - SQLAlchemy 2.0 style, not legacy Column()
7. **Optional[] explicitly** - Never rely on implicit None defaults
8. **enum.Enum for enum fields** - Not raw strings for constrained choices

## Schema Variants

```python
# WRONG - one model for everything
class User(BaseModel):
    id: int | None = None
    email: str
    password: str | None = None  # Sometimes present, sometimes not?
    name: str
    is_active: bool = True
    created_at: datetime | None = None
```

```python
# RIGHT - separate schemas per operation
class UserBase(BaseModel):
    """Shared fields across all user schemas."""
    email: EmailStr
    name: str


class UserCreate(UserBase):
    """Fields required when creating a user."""
    password: str = Field(min_length=8, max_length=128)


class UserUpdate(BaseModel):
    """Fields that can be updated. All optional."""
    email: EmailStr | None = None
    name: str | None = None


class UserRead(UserBase):
    """Fields returned to the client. Never includes password."""
    id: int
    is_active: bool
    created_at: datetime

    model_config = ConfigDict(from_attributes=True)


class UserInDB(UserRead):
    """Internal representation with hashed password. Never sent to client."""
    hashed_password: str
```

## Pydantic Validators

```python
# WRONG - validation in route handler
@router.post("/events")
async def create_event(payload: dict, db: AsyncSession = Depends(get_db)):
    if payload["end_date"] <= payload["start_date"]:
        raise HTTPException(400, "End date must be after start date")
    if not payload.get("title", "").strip():
        raise HTTPException(400, "Title is required")
    ...
```

```python
# RIGHT - validation in schema where it belongs
from pydantic import field_validator, model_validator


class EventCreate(BaseModel):
    title: str = Field(min_length=1, max_length=200)
    description: str = Field(default="", max_length=5000)
    start_date: datetime
    end_date: datetime
    event_type: EventType  # Enum, not a raw string

    @field_validator("title")
    @classmethod
    def title_must_not_be_blank(cls, v: str) -> str:
        if not v.strip():
            raise ValueError("Title must not be blank")
        return v.strip()

    @model_validator(mode="after")
    def end_after_start(self) -> "EventCreate":
        if self.end_date <= self.start_date:
            raise ValueError("end_date must be after start_date")
        return self
```

## Enum Fields

```python
# WRONG - raw strings for constrained values
class OrderCreate(BaseModel):
    status: str  # What values are valid? "pending"? "PENDING"? "Pending"?
    priority: str  # Who knows


# RIGHT - Python enums for type safety
import enum


class OrderStatus(str, enum.Enum):
    PENDING = "pending"
    CONFIRMED = "confirmed"
    SHIPPED = "shipped"
    DELIVERED = "delivered"
    CANCELLED = "cancelled"


class OrderPriority(str, enum.Enum):
    LOW = "low"
    NORMAL = "normal"
    HIGH = "high"
    URGENT = "urgent"


class OrderCreate(BaseModel):
    status: OrderStatus = OrderStatus.PENDING
    priority: OrderPriority = OrderPriority.NORMAL
    # FastAPI auto-documents valid values in OpenAPI schema
```

## SQLAlchemy Models (2.0 Style)

```python
# WRONG - legacy SQLAlchemy 1.x style
class User(Base):
    __tablename__ = "users"

    id = Column(Integer, primary_key=True)
    email = Column(String(255), unique=True, nullable=False)
    name = Column(String(100), nullable=False)
    is_active = Column(Boolean, default=True)
    created_at = Column(DateTime, default=datetime.utcnow)
    posts = relationship("Post", backref="author")
```

```python
# RIGHT - SQLAlchemy 2.0 with Mapped[] annotations
from sqlalchemy import String, ForeignKey
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column, relationship


class Base(DeclarativeBase):
    pass


class User(Base):
    __tablename__ = "users"

    id: Mapped[int] = mapped_column(primary_key=True)
    email: Mapped[str] = mapped_column(String(255), unique=True, index=True)
    name: Mapped[str] = mapped_column(String(100))
    hashed_password: Mapped[str] = mapped_column(String(128))
    is_active: Mapped[bool] = mapped_column(default=True)
    created_at: Mapped[datetime] = mapped_column(
        server_default=func.now(),
    )

    # Relationships with explicit back_populates
    posts: Mapped[list["Post"]] = relationship(back_populates="author")

    def __repr__(self) -> str:
        return f"<User(id={self.id}, email={self.email!r})>"


class Post(Base):
    __tablename__ = "posts"

    id: Mapped[int] = mapped_column(primary_key=True)
    title: Mapped[str] = mapped_column(String(200))
    body: Mapped[str] = mapped_column(Text)
    author_id: Mapped[int] = mapped_column(ForeignKey("users.id"), index=True)
    status: Mapped[PostStatus] = mapped_column(default=PostStatus.DRAFT)

    author: Mapped["User"] = relationship(back_populates="posts")
```

## Optional Fields Done Right

```python
# WRONG - ambiguous optionals
class ProfileUpdate(BaseModel):
    bio: str = None        # Is this Optional[str]? Type checkers say no
    website: str | None    # Missing default — required field that can be None?
    avatar_url = None      # No type annotation at all!
```

```python
# RIGHT - explicit Optional with clear defaults
class ProfileUpdate(BaseModel):
    """All fields optional for partial update."""
    bio: str | None = None
    website: str | None = None
    avatar_url: str | None = None


class ProfileRead(BaseModel):
    """Nullable fields explicit. Required fields have no default."""
    id: int                              # Required, never None
    username: str                        # Required, never None
    bio: str | None                      # Can be None (no profile bio set)
    website: str | None                  # Can be None
    avatar_url: str | None               # Can be None
    created_at: datetime                 # Required, never None

    model_config = ConfigDict(from_attributes=True)
```

## File Organization

```python
# WRONG - schemas and models in the same file
# app/models.py
class User(Base):
    __tablename__ = "users"
    ...

class UserCreate(BaseModel):
    ...

class UserRead(BaseModel):
    ...
```

```
# RIGHT - separate files, separate concerns
app/
├── models/
│   ├── __init__.py          # Re-export all models
│   ├── base.py              # Base, common mixins (TimestampMixin, etc.)
│   ├── user.py              # User SQLAlchemy model
│   └── post.py              # Post SQLAlchemy model
├── schemas/
│   ├── __init__.py          # Re-export all schemas
│   ├── user.py              # UserCreate, UserUpdate, UserRead, UserInDB
│   └── post.py              # PostCreate, PostUpdate, PostRead
```

## Reusable Mixins and Base Schemas

```python
# app/models/base.py — Timestamp mixin for SQLAlchemy models
from sqlalchemy import func
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column


class Base(DeclarativeBase):
    pass


class TimestampMixin:
    created_at: Mapped[datetime] = mapped_column(server_default=func.now())
    updated_at: Mapped[datetime] = mapped_column(
        server_default=func.now(),
        onupdate=func.now(),
    )


class User(TimestampMixin, Base):
    __tablename__ = "users"
    ...


# app/schemas/base.py — Shared schema config
class ReadSchema(BaseModel):
    """Base for all read schemas. Enables ORM mode."""
    model_config = ConfigDict(from_attributes=True)


class UserRead(ReadSchema):
    id: int
    email: EmailStr
    name: str
    created_at: datetime
```

## Nested Schemas

```python
# RIGHT - compose schemas for nested responses
class CommentRead(BaseModel):
    id: int
    body: str
    author: UserRead  # Nested — returns full user shape
    created_at: datetime

    model_config = ConfigDict(from_attributes=True)


class PostRead(BaseModel):
    id: int
    title: str
    body: str
    author: UserRead
    comments: list[CommentRead] = []
    comment_count: int

    model_config = ConfigDict(from_attributes=True)


# In the route — SQLAlchemy eager loading ensures no N+1
@router.get("/posts/{post_id}", response_model=PostRead)
async def get_post(post_id: int, db: AsyncSession = Depends(get_db)):
    stmt = (
        select(Post)
        .options(selectinload(Post.author), selectinload(Post.comments).selectinload(Comment.author))
        .where(Post.id == post_id)
    )
    result = await db.execute(stmt)
    post = result.scalar_one_or_none()
    if post is None:
        raise HTTPException(status_code=404, detail="Post not found")
    return post
```

## Quick Reference

| Do | Don't |
|----|-------|
| Separate `Create`, `Update`, `Read` schemas | One schema for everything |
| `model_config = ConfigDict(from_attributes=True)` | `class Config: orm_mode = True` (Pydantic v1) |
| `field_validator` for single field | Validate in route handlers |
| `model_validator(mode="after")` for cross-field | Multiple ad-hoc checks in endpoints |
| `Mapped[str]` with `mapped_column()` | `Column(String)` (legacy 1.x style) |
| `str \| None = None` for optional fields | `str = None` without type annotation |
| `enum.Enum` for constrained choices | Raw strings for status/role/type |
| Schemas in `schemas/`, models in `models/` | Everything in one file |
| `back_populates` on both sides | `backref` (implicit, harder to trace) |
| `relationship(back_populates=...)` | Bare `relationship()` without back_populates |

## Common Mistakes

1. **One schema for all operations** - Leaks password hashes, accepts fields that shouldn't be writable, confuses required vs optional
2. **Validation in route handlers** - Pydantic validates before the handler runs. Put validation in schemas
3. **Legacy SQLAlchemy style** - Use `Mapped[]` and `mapped_column()` for type safety and IDE support
4. **Implicit None** - `bio: str = None` is not the same as `bio: str | None = None`. Be explicit
5. **Schemas and models in one file** - They serve different purposes. Separate files, separate imports
6. **Missing from_attributes** - Without it, Pydantic cannot read attributes from SQLAlchemy model instances
7. **Raw strings for enums** - "pending" vs "Pending" vs "PENDING" bugs. Use `enum.Enum`
8. **No back_populates** - Relationships without `back_populates` cause stale data and confusing behavior

**Remember:** Schemas define the API contract, models define the database contract. Separate concerns, explicit types, validate at the boundary.
