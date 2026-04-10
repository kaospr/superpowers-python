---
name: django-permissions-conventions
description: Use when creating or modifying DRF permission classes, defining access rules, or configuring ViewSet authorization
---

# Django Permissions Conventions

Using **django-permissions-conventions** to guide permission development.

Permissions answer one question: "Is this user allowed to attempt this action?" They check WHO, not WHAT or WHEN.

## Core Principles

1. **Check WHO, not WHAT** - Permissions check the user's role and identity, not resource state
2. **has_permission and has_object_permission** - Use both levels appropriately
3. **Compose with & and |** - Combine simple permissions instead of writing complex ones
4. **Thin — return bool only** - No side effects, no exceptions, no logging. Return True or False
5. **Role-based patterns** - Map roles to permission classes, not inline checks
6. **Every ViewSet must have permission_classes** - No exceptions, no reliance on defaults

## Permission vs State

```python
# WRONG - checking resource state in permission
class CanPublishArticle(permissions.BasePermission):
    def has_object_permission(self, request, view, obj):
        return (
            request.user.role in ("editor", "admin")
            and obj.status == "draft"           # State check doesn't belong here
            and obj.word_count >= 300            # Business rule doesn't belong here
        )


# RIGHT - permission checks WHO, model checks WHAT
class IsEditorOrAbove(permissions.BasePermission):
    def has_permission(self, request, view):
        return request.user.is_authenticated and request.user.role in (
            "editor",
            "admin",
        )


# The model enforces state rules
class Article(models.Model):
    def publish(self, published_by):
        if self.status != "draft":
            raise ValueError("Only draft articles can be published.")
        if self.word_count < 300:
            raise ValueError("Article must be at least 300 words.")
        self.status = "published"
        self.published_by = published_by
        self.published_at = timezone.now()
        self.save(update_fields=["status", "published_by", "published_at"])
```

## has_permission vs has_object_permission

```python
class IsTeamMember(permissions.BasePermission):
    """
    has_permission: checks before any object is loaded (list, create).
    has_object_permission: checks against a specific object (retrieve, update, destroy).
    """

    def has_permission(self, request, view):
        # Called on every request. Use for general access control.
        return request.user.is_authenticated

    def has_object_permission(self, request, view, obj):
        # Called only when get_object() is invoked.
        # Check relationship between user and specific object.
        return obj.team.members.filter(user=request.user).exists()


# WRONG - putting object checks in has_permission (object not available yet)
class BadPermission(permissions.BasePermission):
    def has_permission(self, request, view):
        obj = view.get_object()  # Don't do this — causes infinite recursion
        return obj.owner == request.user
```

## Composing Permissions

```python
# WRONG - monolithic permission class
class CanManageTeamProject(permissions.BasePermission):
    def has_permission(self, request, view):
        if not request.user.is_authenticated:
            return False
        if request.method in permissions.SAFE_METHODS:
            return True
        if request.user.role == "admin":
            return True
        if request.user.role == "manager":
            return True
        return False

    def has_object_permission(self, request, view, obj):
        if request.method in permissions.SAFE_METHODS:
            return True
        if request.user.role == "admin":
            return True
        if obj.team.manager == request.user:
            return True
        return False


# RIGHT - small, composable permission classes
class IsAuthenticated(permissions.BasePermission):
    def has_permission(self, request, view):
        return request.user.is_authenticated


class ReadOnly(permissions.BasePermission):
    def has_permission(self, request, view):
        return request.method in permissions.SAFE_METHODS


class IsAdmin(permissions.BasePermission):
    def has_permission(self, request, view):
        return request.user.is_authenticated and request.user.role == "admin"


class IsTeamManager(permissions.BasePermission):
    def has_object_permission(self, request, view, obj):
        return obj.team.manager == request.user


# Compose in ViewSet
class ProjectViewSet(viewsets.ModelViewSet):
    permission_classes = [IsAuthenticated & (ReadOnly | IsAdmin | IsTeamManager)]
```

## Role-Based Patterns

```python
# Define reusable role checks
class IsStaff(permissions.BasePermission):
    def has_permission(self, request, view):
        return request.user.is_authenticated and request.user.is_staff


class IsOwner(permissions.BasePermission):
    """Object-level: user owns the resource."""

    def has_object_permission(self, request, view, obj):
        return obj.owner == request.user


class IsOwnerOrReadOnly(permissions.BasePermission):
    """Read access for all authenticated; write access for owner only."""

    def has_object_permission(self, request, view, obj):
        if request.method in permissions.SAFE_METHODS:
            return True
        return obj.owner == request.user


# Role hierarchy helper
class RolePermission(permissions.BasePermission):
    """Base class for role hierarchy checks."""

    ROLE_HIERARCHY = {
        "viewer": 0,
        "member": 1,
        "editor": 2,
        "admin": 3,
    }
    required_role = "member"

    def has_permission(self, request, view):
        if not request.user.is_authenticated:
            return False
        user_level = self.ROLE_HIERARCHY.get(request.user.role, -1)
        required_level = self.ROLE_HIERARCHY[self.required_role]
        return user_level >= required_level


class IsEditorOrAbove(RolePermission):
    required_role = "editor"


class IsAdminRole(RolePermission):
    required_role = "admin"
```

## Per-Action Permissions

```python
# RIGHT - different permissions for different actions
class ArticleViewSet(viewsets.ModelViewSet):
    queryset = Article.objects.all()
    serializer_class = ArticleSerializer

    def get_permissions(self):
        if self.action in ("list", "retrieve"):
            return [permissions.IsAuthenticated()]
        if self.action == "create":
            return [IsEditorOrAbove()]
        if self.action in ("update", "partial_update"):
            return [IsEditorOrAbove(), IsOwnerOrReadOnly()]
        if self.action == "destroy":
            return [IsAdminRole()]
        # Custom actions
        if self.action == "publish":
            return [IsEditorOrAbove()]
        return [permissions.IsAuthenticated()]

    @action(detail=True, methods=["post"])
    def publish(self, request, pk=None):
        article = self.get_object()  # Triggers has_object_permission
        article.publish(published_by=request.user)
        return Response(ArticleSerializer(article).data)
```

## Every ViewSet Must Have Permissions

```python
# WRONG - relying on global defaults
REST_FRAMEWORK = {
    "DEFAULT_PERMISSION_CLASSES": ["rest_framework.permissions.AllowAny"],
}

class UserViewSet(viewsets.ModelViewSet):
    queryset = User.objects.all()
    serializer_class = UserSerializer
    # No permission_classes — anyone can read/write user data!


# RIGHT - explicit permissions even if they match defaults
REST_FRAMEWORK = {
    "DEFAULT_PERMISSION_CLASSES": ["rest_framework.permissions.IsAuthenticated"],
}

class UserViewSet(viewsets.ModelViewSet):
    queryset = User.objects.all()
    serializer_class = UserSerializer
    permission_classes = [IsAuthenticated, IsOwnerOrReadOnly]  # Always explicit


class PublicHealthCheckView(views.APIView):
    permission_classes = [permissions.AllowAny]  # Intentionally public — be explicit

    def get(self, request):
        return Response({"status": "ok"})
```

## Testing Permissions

```python
import pytest
from rest_framework.test import APIClient
from tests.factories import UserFactory, ArticleFactory


@pytest.fixture
def api_client():
    return APIClient()


@pytest.mark.django_db
class TestArticlePermissions:
    def test_unauthenticated_user_cannot_create(self, api_client):
        response = api_client.post("/api/v1/articles/", {"title": "New"}, format="json")
        assert response.status_code == 401

    def test_viewer_cannot_create(self, api_client):
        viewer = UserFactory(role="viewer")
        api_client.force_authenticate(viewer)
        response = api_client.post("/api/v1/articles/", {"title": "New"}, format="json")
        assert response.status_code == 403

    def test_editor_can_create(self, api_client):
        editor = UserFactory(role="editor")
        api_client.force_authenticate(editor)
        response = api_client.post(
            "/api/v1/articles/", {"title": "New", "body": "Content"}, format="json"
        )
        assert response.status_code == 201

    def test_non_owner_cannot_update(self, api_client):
        author = UserFactory(role="editor")
        other = UserFactory(role="editor")
        article = ArticleFactory(owner=author)
        api_client.force_authenticate(other)
        response = api_client.patch(
            f"/api/v1/articles/{article.pk}/", {"title": "Changed"}, format="json"
        )
        assert response.status_code == 403

    def test_admin_can_delete_any(self, api_client):
        admin = UserFactory(role="admin")
        article = ArticleFactory()
        api_client.force_authenticate(admin)
        response = api_client.delete(f"/api/v1/articles/{article.pk}/")
        assert response.status_code == 204
```

## Quick Reference

| Do | Don't |
|----|-------|
| Check WHO (user role, identity) | Check WHAT (resource state, business rules) |
| `has_permission` for general access | Object checks in `has_permission` |
| `has_object_permission` for ownership | Skip object-level checks |
| Compose with `&` and `\|` | Monolithic permission classes |
| Return `True` or `False` only | Raise exceptions or log in permissions |
| `permission_classes` on every ViewSet | Rely on global defaults |
| `get_permissions()` for per-action rules | Inline role checks in view methods |
| Role hierarchy base class | Repeated role comparisons |
| Test each role explicitly | Only test the happy path |
| Separate permission classes per concern | One class checking everything |

## Common Mistakes

1. **State checks in permissions** - Permissions check WHO, models check WHAT and WHEN
2. **Missing permission_classes** - Every ViewSet must declare them explicitly
3. **Monolithic permissions** - Keep them small and compose with `&` / `|`
4. **Side effects in permissions** - Return a boolean, nothing else
5. **Calling get_object() in has_permission** - Object is not available at that stage
6. **Not testing each role** - Every role must have explicit test coverage
7. **AllowAny without intent** - If a view is public, declare it explicitly with a comment

**Remember:** Permissions are gatekeepers, not validators. They check WHO, not WHAT or WHEN.
