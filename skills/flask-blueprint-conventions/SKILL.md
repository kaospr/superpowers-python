---
name: flask-blueprint-conventions
description: Use when creating or modifying Flask blueprints, route handlers, app factories, request validation, or configuring application structure
---

# Flask Blueprint Conventions

Using **flask-blueprint-conventions** to guide Flask application development.

Blueprints are thin route handlers. They validate, delegate to services or models, and respond -- nothing more.

## Core Principles

1. **App factory pattern** - Always use `create_app()`. Never create `app` at module level
2. **Blueprints for domains** - One blueprint per domain area, registered with URL prefixes
3. **Thin route handlers** - Validate input, call business logic, return response. No logic in routes
4. **Abort for errors** - Use `flask.abort()` with proper HTTP codes, not manual error returns
5. **Validate input** - Use marshmallow schemas or flask-smorest for request validation
6. **Config from environment** - `app.config.from_object()` with env-specific classes, secrets from env vars
7. **Understand contexts** - Know when you need app context vs request context
8. **Auth via decorators** - `@login_required` before route logic, never inline auth checks

## App Factory Pattern

```python
# WRONG - module-level app, untestable, circular imports
from flask import Flask

app = Flask(__name__)
app.config["SECRET_KEY"] = "hardcoded-secret"

from myapp.routes import users  # circular import risk
```

```python
# RIGHT - app factory, testable, clean imports
# myapp/__init__.py
from flask import Flask

def create_app(config_class="myapp.config.ProductionConfig"):
    app = Flask(__name__)
    app.config.from_object(config_class)

    # Initialize extensions
    from myapp.extensions import db, migrate, login_manager
    db.init_app(app)
    migrate.init_app(app, db)
    login_manager.init_app(app)

    # Register blueprints
    from myapp.blueprints.auth import bp as auth_bp
    from myapp.blueprints.users import bp as users_bp
    from myapp.blueprints.orders import bp as orders_bp

    app.register_blueprint(auth_bp, url_prefix="/auth")
    app.register_blueprint(users_bp, url_prefix="/users")
    app.register_blueprint(orders_bp, url_prefix="/orders")

    return app
```

## Blueprint Structure

```python
# WRONG - everything in one file, fat routes
@app.route("/users/<int:user_id>/orders", methods=["POST"])
def create_order(user_id):
    user = User.query.get(user_id)
    if user is None:
        return jsonify({"error": "not found"}), 404
    if not current_user.is_authenticated:
        return jsonify({"error": "unauthorized"}), 401
    data = request.get_json()
    if not data.get("product_id"):
        return jsonify({"error": "product_id required"}), 400
    product = Product.query.get(data["product_id"])
    order = Order(user=user, product=product, quantity=data.get("quantity", 1))
    order.total = product.price * order.quantity
    db.session.add(order)
    db.session.commit()
    return jsonify(order.to_dict()), 201
```

```python
# RIGHT - blueprint with thin handler
# myapp/blueprints/orders.py
from flask import Blueprint, request, abort
from flask_login import login_required, current_user
from myapp.extensions import db
from myapp.models.order import Order
from myapp.models.user import User
from myapp.schemas.order import CreateOrderSchema

bp = Blueprint("orders", __name__)
create_order_schema = CreateOrderSchema()


@bp.post("/")
@login_required
def create():
    user = db.get_or_404(User, current_user.id)
    data = create_order_schema.load(request.get_json())
    order = Order.place(user=user, **data)
    db.session.commit()
    return order.to_dict(), 201


@bp.get("/<int:order_id>")
@login_required
def show(order_id: int):
    order = db.get_or_404(Order, order_id)
    return order.to_dict()


@bp.get("/")
@login_required
def index():
    orders = Order.query.filter_by(user_id=current_user.id).all()
    return [o.to_dict() for o in orders]
```

## Error Handling

```python
# WRONG - manual error returns scattered everywhere
@bp.post("/")
def create():
    data = request.get_json()
    if not data:
        return {"error": "No JSON body"}, 400
    if "email" not in data:
        return {"error": "Email required"}, 400
    user = User.query.filter_by(email=data["email"]).first()
    if user:
        return {"error": "Email taken"}, 409
    # ... more manual checks
```

```python
# RIGHT - abort() with error handlers
# myapp/blueprints/users.py
@bp.post("/")
@login_required
def create():
    data = create_user_schema.load(request.get_json())
    if User.query.filter_by(email=data["email"]).first():
        abort(409, description="Email already registered")
    user = User.register(**data)
    db.session.commit()
    return user.to_dict(), 201


# myapp/errors.py - registered once in create_app()
def register_error_handlers(app):
    @app.errorhandler(404)
    def not_found(error):
        return {"error": error.description or "Not found"}, 404

    @app.errorhandler(409)
    def conflict(error):
        return {"error": error.description or "Conflict"}, 409

    @app.errorhandler(422)
    def unprocessable(error):
        return {"error": error.description or "Unprocessable entity"}, 422
```

## Configuration

```python
# WRONG - hardcoded config, secrets in code
app.config["SQLALCHEMY_DATABASE_URI"] = "postgresql://user:pass@localhost/mydb"
app.config["SECRET_KEY"] = "super-secret-key"
app.config["DEBUG"] = True
```

```python
# RIGHT - env-based config classes
# myapp/config.py
import os

class BaseConfig:
    SQLALCHEMY_TRACK_MODIFICATIONS = False
    SECRET_KEY = os.environ["SECRET_KEY"]

class DevelopmentConfig(BaseConfig):
    DEBUG = True
    SQLALCHEMY_DATABASE_URI = os.environ.get(
        "DATABASE_URL", "postgresql://localhost/myapp_dev"
    )

class TestingConfig(BaseConfig):
    TESTING = True
    SQLALCHEMY_DATABASE_URI = os.environ.get(
        "TEST_DATABASE_URL", "postgresql://localhost/myapp_test"
    )

class ProductionConfig(BaseConfig):
    SQLALCHEMY_DATABASE_URI = os.environ["DATABASE_URL"]
```

## Extensions Pattern

```python
# RIGHT - extensions in their own module, initialized without app
# myapp/extensions.py
from flask_sqlalchemy import SQLAlchemy
from flask_migrate import Migrate
from flask_login import LoginManager

db = SQLAlchemy()
migrate = Migrate()
login_manager = LoginManager()
```

## Request Validation with Marshmallow

```python
# myapp/schemas/order.py
from marshmallow import Schema, fields, validate

class CreateOrderSchema(Schema):
    product_id = fields.Int(required=True)
    quantity = fields.Int(
        required=False, load_default=1, validate=validate.Range(min=1, max=100)
    )
    notes = fields.Str(required=False, validate=validate.Length(max=500))
```

## Quick Reference

| Do | Don't |
|----|-------|
| `create_app()` factory | Module-level `app = Flask()` |
| One blueprint per domain | All routes in one file |
| `abort(404)` | `return {"error": ...}, 404` |
| `@login_required` decorator | Inline auth checks |
| Config from env vars | Hardcoded secrets |
| Marshmallow for validation | Manual `if not data.get(...)` |
| `db.get_or_404(Model, id)` | `Model.query.get(id)` + manual None check |
| `bp.post("/")` shorthand | `bp.route("/", methods=["POST"])` |

## Common Mistakes

1. **Module-level app** - Makes testing impossible and causes circular imports. Always use `create_app()`
2. **Fat route handlers** - Business logic belongs in models or service functions, not in routes
3. **Manual error responses** - Use `abort()` with registered error handlers for consistency
4. **Hardcoded secrets** - All secrets come from environment variables, never committed to code
5. **Missing auth decorators** - Every protected route needs `@login_required` before any logic
6. **Ignoring app context** - Extensions like `db` need app context. Use `with app.app_context():` outside requests
7. **One giant blueprint** - Split by domain. If a blueprint has more than 10 routes, it probably needs splitting

**Remember:** Blueprints validate and delegate. Business logic belongs in models and services.
