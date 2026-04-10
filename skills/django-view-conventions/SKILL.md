---
name: django-view-conventions
description: Use when creating or modifying Django views, ViewSets, or URL configurations
---

# Django View Conventions

Using **django-view-conventions** to guide view and endpoint development.

Views are thin request handlers. They check permissions, delegate to models or services, and return responses — nothing more.

## Core Principles

1. **Thin views** - No business logic. Delegate to models, managers, or service functions
2. **Permission on every ViewSet** - Every ViewSet MUST declare `permission_classes`. No exceptions
3. **Class-based views** - Use DRF ViewSets and generic views, not function views
4. **RESTful resources** - One ViewSet per resource, standard CRUD actions
5. **Proper status codes** - Return semantically correct HTTP status codes, not 200 for everything
6. **Paginate list endpoints** - Every list action must be paginated
7. **Delegate validation** - Serializers validate. Views do not
8. **URL namespacing** - Use `app_name` and `namespace` for clean URL routing

## Thin Views

```python
# WRONG - fat view with business logic
class OrderViewSet(viewsets.ModelViewSet):
    queryset = Order.objects.all()
    serializer_class = OrderSerializer
    permission_classes = [IsAuthenticated]

    def perform_create(self, serializer):
        order = serializer.save(customer=self.request.user)
        for item in order.items.all():
            item.product.stock -= item.quantity
            item.product.save()
        if order.total > 1000:
            order.discount = order.total * Decimal("0.10")
            order.save()
        send_mail(
            "Order Confirmation",
            f"Your order #{order.id} is confirmed.",
            "noreply@shop.com",
            [order.customer.email],
        )


# RIGHT - thin view delegates to model
class OrderViewSet(viewsets.ModelViewSet):
    queryset = Order.objects.all()
    serializer_class = OrderSerializer
    permission_classes = [IsAuthenticated]

    def get_queryset(self):
        return Order.objects.for_customer(self.request.user)

    def perform_create(self, serializer):
        serializer.save(customer=self.request.user)
```

The model owns `post_create` logic — inventory, discounts, confirmation emails — via signals or explicit method calls triggered from the serializer's `create()`.

## Permission Classes

```python
# WRONG - no permission_classes
class ArticleViewSet(viewsets.ModelViewSet):
    queryset = Article.objects.all()
    serializer_class = ArticleSerializer
    # Oops — anyone can do anything


# RIGHT - explicit permissions on every ViewSet
class ArticleViewSet(viewsets.ModelViewSet):
    queryset = Article.objects.all()
    serializer_class = ArticleSerializer
    permission_classes = [IsAuthenticated, IsAuthorOrReadOnly]


# RIGHT - different permissions per action
class ArticleViewSet(viewsets.ModelViewSet):
    queryset = Article.objects.all()
    serializer_class = ArticleSerializer

    def get_permissions(self):
        if self.action in ("list", "retrieve"):
            return [AllowAny()]
        if self.action == "create":
            return [IsAuthenticated()]
        return [IsAuthenticated(), IsAuthorOrReadOnly()]
```

## ViewSet Patterns

```python
# WRONG - function view with manual everything
@api_view(["GET", "POST"])
@permission_classes([IsAuthenticated])
def article_list(request):
    if request.method == "GET":
        articles = Article.objects.all()
        serializer = ArticleSerializer(articles, many=True)
        return Response(serializer.data)
    elif request.method == "POST":
        serializer = ArticleSerializer(data=request.data)
        if serializer.is_valid():
            serializer.save(author=request.user)
            return Response(serializer.data, status=201)
        return Response(serializer.errors, status=400)


# RIGHT - ModelViewSet handles CRUD
class ArticleViewSet(viewsets.ModelViewSet):
    queryset = Article.objects.select_related("author").all()
    serializer_class = ArticleSerializer
    permission_classes = [IsAuthenticated, IsAuthorOrReadOnly]
    filterset_fields = ["status", "category"]
    search_fields = ["title", "body"]
    ordering_fields = ["created_at", "title"]

    def perform_create(self, serializer):
        serializer.save(author=self.request.user)
```

## Custom Actions

```python
# WRONG - overloading standard actions with conditionals
class OrderViewSet(viewsets.ModelViewSet):
    def update(self, request, *args, **kwargs):
        if request.data.get("cancel"):
            # Cancel logic jammed into update
            ...
        elif request.data.get("ship"):
            # Shipping logic jammed into update
            ...


# RIGHT - explicit custom actions
class OrderViewSet(viewsets.ModelViewSet):
    queryset = Order.objects.all()
    serializer_class = OrderSerializer
    permission_classes = [IsAuthenticated]

    @action(detail=True, methods=["post"], permission_classes=[IsStaff])
    def cancel(self, request, pk=None):
        order = self.get_object()
        order.cancel(cancelled_by=request.user)
        return Response(OrderSerializer(order).data)

    @action(detail=True, methods=["post"], permission_classes=[IsStaff])
    def ship(self, request, pk=None):
        order = self.get_object()
        order.ship(shipped_by=request.user)
        return Response(OrderSerializer(order).data)
```

## URL Configuration

```python
# WRONG - flat, un-namespaced, manual URL patterns
urlpatterns = [
    path("articles/", article_list),
    path("articles/<int:pk>/", article_detail),
    path("articles/<int:pk>/comments/", article_comments),
]


# RIGHT - router-based with namespacing
# articles/urls.py
from rest_framework.routers import DefaultRouter

router = DefaultRouter()
router.register("articles", ArticleViewSet, basename="article")
router.register("comments", CommentViewSet, basename="comment")

app_name = "articles"
urlpatterns = router.urls


# project/urls.py
urlpatterns = [
    path("api/v1/", include("articles.urls", namespace="articles")),
    path("api/v1/", include("users.urls", namespace="users")),
]
```

## Pagination

```python
# WRONG - returning unbounded querysets
class EventViewSet(viewsets.ModelViewSet):
    queryset = Event.objects.all()
    serializer_class = EventSerializer
    permission_classes = [IsAuthenticated]
    pagination_class = None  # Never do this on list endpoints


# RIGHT - project-wide default with per-view override
# settings.py
REST_FRAMEWORK = {
    "DEFAULT_PAGINATION_CLASS": "rest_framework.pagination.CursorPagination",
    "PAGE_SIZE": 25,
}


# views.py - override only when needed
class EventViewSet(viewsets.ModelViewSet):
    queryset = Event.objects.all()
    serializer_class = EventSerializer
    permission_classes = [IsAuthenticated]
    pagination_class = PageNumberPagination  # Override default if needed
```

## Status Codes

```python
# WRONG - 200 for everything
class UserViewSet(viewsets.ModelViewSet):
    def create(self, request):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        serializer.save()
        return Response(serializer.data)  # 200 for a creation?


# RIGHT - semantically correct codes
from rest_framework import status

class UserViewSet(viewsets.ModelViewSet):
    def create(self, request):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        serializer.save()
        return Response(serializer.data, status=status.HTTP_201_CREATED)

    def destroy(self, request, *args, **kwargs):
        instance = self.get_object()
        instance.deactivate()
        return Response(status=status.HTTP_204_NO_CONTENT)
```

## Filtering with get_queryset

```python
# WRONG - filtering in list() with manual code
class TaskViewSet(viewsets.ModelViewSet):
    queryset = Task.objects.all()
    permission_classes = [IsAuthenticated]

    def list(self, request):
        tasks = Task.objects.filter(assignee=request.user)
        if request.query_params.get("status"):
            tasks = tasks.filter(status=request.query_params["status"])
        serializer = self.get_serializer(tasks, many=True)
        return Response(serializer.data)


# RIGHT - scoping in get_queryset, filtering via django-filter
class TaskViewSet(viewsets.ModelViewSet):
    serializer_class = TaskSerializer
    permission_classes = [IsAuthenticated]
    filterset_fields = ["status", "priority"]

    def get_queryset(self):
        return Task.objects.for_assignee(self.request.user).select_related(
            "project", "assignee"
        )
```

## Quick Reference

| Do | Don't |
|----|-------|
| `permission_classes` on every ViewSet | Leave ViewSets unprotected |
| `ModelViewSet` for CRUD resources | Function views with method switching |
| `@action` for non-CRUD operations | Conditional logic in update/create |
| `get_queryset()` for scoping | Manual filtering in `list()` |
| Router-based URL registration | Hand-written URL patterns |
| Paginate all list endpoints | `pagination_class = None` |
| `status.HTTP_201_CREATED` | Bare `200` for everything |
| `select_related` in `get_queryset` | N+1 queries from views |
| `filterset_fields` / django-filter | Manual query param parsing |
| Namespace URL includes | Flat global URL patterns |

## Common Mistakes

1. **Missing permission_classes** - Every ViewSet MUST declare permissions. Defaults are not enough
2. **Fat views with business logic** - Move to models, managers, or service functions
3. **Unpaginated list endpoints** - Will crash or slow down on large datasets
4. **Function views** - Use class-based ViewSets for consistency and DRY
5. **Manual queryset filtering** - Use `get_queryset()` and django-filter
6. **Forgetting select_related** - Views are the last place to prevent N+1 queries
7. **Wrong status codes** - 201 for creates, 204 for deletes, 400 for validation errors

**Remember:** Views authorize and delegate. Everything else belongs in models and serializers.
