---
name: python-typing-conventions
description: Use when adding type annotations, defining protocols or generics, configuring mypy/pyright, or resolving type-related issues
---

# Python Typing Conventions

Using **python-typing-conventions** to guide type annotation development.

Type every function signature. Modern syntax, strict checking, no `Any` escape hatches.

## Core Principles

1. **Type all function signatures** - Parameters and return types, always
2. **Modern syntax** - `list[int]` not `List[int]`, `str | None` not `Optional[str]` (Python 3.10+)
3. **Protocol for structural subtyping** - Duck typing with safety, not inheritance hierarchies
4. **TypedDict for structured dicts** - Not `dict[str, Any]` for known shapes
5. **Generic for typed containers** - Custom generic classes when built-ins do not suffice
6. **@overload for variant returns** - When the return type depends on the input
7. **TYPE_CHECKING guard** - Break import cycles without losing type safety
8. **Strict checking in CI** - `mypy --strict` or `pyright` basic mode minimum
9. **Avoid Any** - It disables type checking. Use `object` or proper generics instead
10. **Final for constants** - Mark module-level constants that should never be reassigned

## Modern Syntax (Python 3.10+)

```python
# WRONG - legacy typing imports
from typing import Dict, List, Optional, Tuple, Union

def process_users(
    users: List[Dict[str, Union[str, int]]],
    active_only: Optional[bool] = None,
) -> Tuple[List[str], int]:
    ...
```

```python
# RIGHT - modern built-in syntax
def process_users(
    users: list[dict[str, str | int]],
    active_only: bool | None = None,
) -> tuple[list[str], int]:
    ...
```

```python
# For Python 3.9 compatibility, use __future__ annotations
from __future__ import annotations

def process_users(
    users: list[dict[str, str | int]],
    active_only: bool | None = None,
) -> tuple[list[str], int]:
    ...
```

## TypedDict for Structured Data

```python
# WRONG - untyped dicts
def create_invoice(data: dict) -> dict:
    return {
        "id": generate_id(),
        "amount": data["amount"],
        "currency": data["currency"],
        "status": "draft",
    }

# What keys does data need? What does the return have? Nobody knows.


# RIGHT - TypedDict for known shapes
from typing import TypedDict

class InvoiceInput(TypedDict):
    amount: int
    currency: str
    customer_id: str

class Invoice(TypedDict):
    id: str
    amount: int
    currency: str
    status: str
    customer_id: str

def create_invoice(data: InvoiceInput) -> Invoice:
    return {
        "id": generate_id(),
        "amount": data["amount"],
        "currency": data["currency"],
        "status": "draft",
        "customer_id": data["customer_id"],
    }


# TypedDict with optional fields
class UserUpdate(TypedDict, total=False):
    name: str
    email: str
    is_active: bool
```

## Protocol for Structural Subtyping

```python
# WRONG - forcing inheritance for duck typing
from abc import ABC, abstractmethod

class Sendable(ABC):
    @abstractmethod
    def send(self, recipient: str) -> None: ...

class Email(Sendable):
    def send(self, recipient: str) -> None:
        ...

class SMS(Sendable):  # Must inherit even if it already has send()
    def send(self, recipient: str) -> None:
        ...


# RIGHT - Protocol for structural subtyping
from typing import Protocol

class Sendable(Protocol):
    def send(self, recipient: str) -> None: ...

class Email:
    def send(self, recipient: str) -> None:
        smtp_client.send(to=recipient, body=self.body)

class SMS:
    def send(self, recipient: str) -> None:
        twilio_client.send(to=recipient, message=self.text)

# Both work with Sendable without inheriting from it
def notify(channel: Sendable, recipient: str) -> None:
    channel.send(recipient)

notify(Email(...), "user@example.com")  # Type checks
notify(SMS(...), "+15551234567")         # Type checks
```

## Generic Classes

```python
# WRONG - using Any to handle multiple types
class Cache:
    def __init__(self) -> None:
        self._store: dict[str, Any] = {}

    def get(self, key: str) -> Any:
        return self._store.get(key)

    def set(self, key: str, value: Any) -> None:
        self._store[key] = value


# RIGHT - Generic for type-safe containers
from typing import Generic, TypeVar

T = TypeVar("T")

class Cache(Generic[T]):
    def __init__(self) -> None:
        self._store: dict[str, T] = {}

    def get(self, key: str) -> T | None:
        return self._store.get(key)

    def set(self, key: str, value: T) -> None:
        self._store[key] = value

# Usage - type checker knows the value types
user_cache: Cache[User] = Cache()
user_cache.set("u1", some_user)
user: User | None = user_cache.get("u1")  # Correctly typed
```

## @overload for Variant Returns

```python
# WRONG - Union return type loses precision
def fetch_user(user_id: int, raw: bool = False) -> User | dict:
    user = db.get(User, user_id)
    if raw:
        return user.to_dict()
    return user
# Caller always gets User | dict, even when they know raw=True


# RIGHT - @overload narrows the return type
from typing import overload, Literal

@overload
def fetch_user(user_id: int, raw: Literal[True]) -> dict: ...
@overload
def fetch_user(user_id: int, raw: Literal[False] = ...) -> User: ...

def fetch_user(user_id: int, raw: bool = False) -> User | dict:
    user = db.get(User, user_id)
    if raw:
        return user.to_dict()
    return user

# Caller gets precise types
user = fetch_user(1)           # type: User
data = fetch_user(1, raw=True) # type: dict
```

## TYPE_CHECKING Guard

```python
# WRONG - circular import at runtime
# models/order.py
from models.user import User  # User imports Order, circular!

class Order:
    def __init__(self, user: User) -> None:
        self.user = user


# RIGHT - TYPE_CHECKING guard breaks the cycle
from __future__ import annotations
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from models.user import User

class Order:
    def __init__(self, user: User) -> None:
        self.user = user
    # User is only imported at type-checking time, not runtime
```

## Final for Constants

```python
from typing import Final

MAX_RETRIES: Final = 3
API_BASE_URL: Final = "https://api.example.com/v1"
DEFAULT_TIMEOUT: Final[int] = 30

# mypy will error on reassignment:
# MAX_RETRIES = 5  # error: Cannot assign to final name "MAX_RETRIES"
```

## Callable Types

```python
from collections.abc import Callable

# Simple callable
def retry(func: Callable[[], bool], max_attempts: int = 3) -> bool:
    for _ in range(max_attempts):
        if func():
            return True
    return False

# Callable with specific parameters
type EventHandler = Callable[[str, dict[str, str]], None]

def register_handler(event: str, handler: EventHandler) -> None:
    ...

# ParamSpec for decorator typing
from typing import ParamSpec, TypeVar

P = ParamSpec("P")
R = TypeVar("R")

def log_calls(func: Callable[P, R]) -> Callable[P, R]:
    def wrapper(*args: P.args, **kwargs: P.kwargs) -> R:
        print(f"Calling {func.__name__}")
        return func(*args, **kwargs)
    return wrapper
```

## Mypy/Pyright Configuration

```toml
# pyproject.toml - mypy configuration
[tool.mypy]
python_version = "3.12"
strict = true
warn_return_any = true
warn_unused_configs = true
disallow_untyped_defs = true

[[tool.mypy.overrides]]
module = "tests.*"
disallow_untyped_defs = false

[[tool.mypy.overrides]]
module = "alembic.*"
ignore_errors = true
```

```toml
# pyproject.toml - pyright configuration
[tool.pyright]
pythonVersion = "3.12"
typeCheckingMode = "basic"
reportMissingTypeStubs = false
reportUnnecessaryTypeIgnoreComment = true
```

## Quick Reference

| Do | Don't |
|----|-------|
| `list[int]` | `List[int]` |
| `str \| None` | `Optional[str]` |
| `TypedDict` for dict shapes | `dict[str, Any]` |
| `Protocol` for duck typing | ABC inheritance hierarchies |
| `Generic[T]` for containers | `Any` to dodge type errors |
| `@overload` for variant returns | `Union` when input determines type |
| `TYPE_CHECKING` for import cycles | Runtime circular imports |
| `Final` for constants | Mutable module-level values |
| `mypy --strict` in CI | No type checking at all |
| `Callable[P, R]` with ParamSpec | Untyped decorators |

## Common Mistakes

1. **Using Any as escape hatch** - Almost always a sign of missing design. Use `object`, generics, or overloads
2. **Legacy typing imports** - Use built-in generics (`list`, `dict`, `tuple`) from Python 3.10+ or with `from __future__ import annotations`
3. **Skipping return types** - A function without a return type annotation is untyped. Always annotate
4. **Not using Protocol** - If you need "anything with a `.send()` method", that is a Protocol, not an ABC
5. **Ignoring mypy errors with `# type: ignore`** - Fix the type, do not silence the checker. Each ignore erodes safety
6. **dict[str, Any] for everything** - If the dict has known keys, use TypedDict. If it is truly dynamic, document why

**Remember:** Types are documentation that the compiler verifies. Modern syntax, strict checking, no Any.
