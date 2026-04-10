---
name: django-serializer-conventions
description: Use when creating or modifying DRF serializers, handling validation, or designing API representations
---

# Django Serializer Conventions

Using **django-serializer-conventions** to guide serializer development.

Serializers handle validation and representation. They are the boundary between external data and your domain — not the domain itself.

## Core Principles

1. **Validation and representation only** - Serializers validate input and format output, not business logic
2. **Explicit fields always** - Never use `fields = "__all__"`. Declare every field
3. **Thin create/update** - `create()` and `update()` delegate to model methods, not implement logic
4. **Custom validate methods** - Use `validate_<field>` and `validate()` for cross-field rules
5. **Nested serializers for reads** - Use nested serializers for representation, IDs for writes
6. **SerializerMethodField sparingly** - If you need many, your model is missing methods

## Explicit Fields

```python
# WRONG - exposes everything, including fields you'll regret later
class UserSerializer(serializers.ModelSerializer):
    class Meta:
        model = User
        fields = "__all__"  # Exposes password hash, internal flags, etc.


# WRONG - exclude is just as dangerous
class UserSerializer(serializers.ModelSerializer):
    class Meta:
        model = User
        exclude = ["password"]  # New fields auto-exposed when you add them


# RIGHT - explicit whitelist
class UserSerializer(serializers.ModelSerializer):
    class Meta:
        model = User
        fields = [
            "id",
            "username",
            "email",
            "first_name",
            "last_name",
            "date_joined",
        ]
        read_only_fields = ["id", "date_joined"]
```

## Separate Read and Write Serializers

```python
# WRONG - one serializer struggling to do both
class OrderSerializer(serializers.ModelSerializer):
    customer = CustomerSerializer()  # Nested for reads
    # But writes need customer_id... now what?

    class Meta:
        model = Order
        fields = ["id", "customer", "items", "total", "status"]


# RIGHT - separate serializers for different responsibilities
class OrderReadSerializer(serializers.ModelSerializer):
    customer = CustomerSerializer(read_only=True)
    items = OrderItemSerializer(many=True, read_only=True)

    class Meta:
        model = Order
        fields = ["id", "customer", "items", "total", "status", "created_at"]
        read_only_fields = fields


class OrderWriteSerializer(serializers.ModelSerializer):
    class Meta:
        model = Order
        fields = ["customer", "shipping_address", "notes"]

    def create(self, validated_data):
        return Order.objects.create_order(**validated_data)


# ViewSet picks the right one
class OrderViewSet(viewsets.ModelViewSet):
    permission_classes = [IsAuthenticated]

    def get_serializer_class(self):
        if self.action in ("list", "retrieve"):
            return OrderReadSerializer
        return OrderWriteSerializer
```

## Validation

```python
# WRONG - business rules hidden in views
# views.py
class EventViewSet(viewsets.ModelViewSet):
    def perform_create(self, serializer):
        if serializer.validated_data["start_date"] >= serializer.validated_data["end_date"]:
            raise ValidationError("Start must be before end.")
        if Event.objects.filter(
            venue=serializer.validated_data["venue"],
            start_date__lt=serializer.validated_data["end_date"],
            end_date__gt=serializer.validated_data["start_date"],
        ).exists():
            raise ValidationError("Venue is already booked.")
        serializer.save()


# RIGHT - validation in serializer
class EventSerializer(serializers.ModelSerializer):
    class Meta:
        model = Event
        fields = ["id", "title", "venue", "start_date", "end_date"]

    def validate_title(self, value):
        """Single-field validation."""
        if len(value) < 5:
            raise serializers.ValidationError("Title must be at least 5 characters.")
        return value

    def validate(self, attrs):
        """Cross-field validation."""
        if attrs["start_date"] >= attrs["end_date"]:
            raise serializers.ValidationError(
                {"end_date": "End date must be after start date."}
            )
        return attrs

    def create(self, validated_data):
        # Delegate to model — the model checks venue availability
        return Event.objects.book_event(**validated_data)
```

## Thin create() and update()

```python
# WRONG - business logic in serializer
class SubscriptionSerializer(serializers.ModelSerializer):
    class Meta:
        model = Subscription
        fields = ["id", "plan", "user"]

    def create(self, validated_data):
        user = validated_data["user"]
        plan = validated_data["plan"]

        # Business logic that belongs in the model
        if user.subscriptions.active().exists():
            raise serializers.ValidationError("Already has an active subscription.")

        subscription = Subscription.objects.create(**validated_data)
        subscription.started_at = timezone.now()
        subscription.expires_at = timezone.now() + timedelta(days=30)
        subscription.save()

        SubscriptionMailer.send_welcome(user)
        Analytics.track("subscription_created", user_id=user.id)
        return subscription


# RIGHT - thin serializer delegates to model
class SubscriptionSerializer(serializers.ModelSerializer):
    class Meta:
        model = Subscription
        fields = ["id", "plan", "user"]

    def validate(self, attrs):
        if attrs["user"].subscriptions.active().exists():
            raise serializers.ValidationError("User already has an active subscription.")
        return attrs

    def create(self, validated_data):
        return Subscription.objects.start(**validated_data)
```

## Nested Serializers

```python
# WRONG - deeply nested writes
class TeamSerializer(serializers.ModelSerializer):
    members = MemberSerializer(many=True)
    projects = ProjectSerializer(many=True)

    class Meta:
        model = Team
        fields = ["id", "name", "members", "projects"]

    def create(self, validated_data):
        members_data = validated_data.pop("members")
        projects_data = validated_data.pop("projects")
        team = Team.objects.create(**validated_data)
        for member in members_data:
            Member.objects.create(team=team, **member)
        for project in projects_data:
            Project.objects.create(team=team, **project)
        return team  # Fragile, hard to maintain


# RIGHT - nested for reads, flat IDs for writes
class TeamReadSerializer(serializers.ModelSerializer):
    members = MemberSerializer(many=True, read_only=True)
    project_count = serializers.IntegerField(source="projects.count", read_only=True)

    class Meta:
        model = Team
        fields = ["id", "name", "members", "project_count", "created_at"]


class TeamWriteSerializer(serializers.ModelSerializer):
    member_ids = serializers.PrimaryKeyRelatedField(
        queryset=User.objects.all(), many=True, write_only=True
    )

    class Meta:
        model = Team
        fields = ["name", "member_ids"]

    def create(self, validated_data):
        member_ids = validated_data.pop("member_ids")
        return Team.objects.create_with_members(
            members=member_ids, **validated_data
        )
```

## SerializerMethodField — Use Sparingly

```python
# WRONG - overloaded with SerializerMethodFields
class ProfileSerializer(serializers.ModelSerializer):
    full_name = serializers.SerializerMethodField()
    is_premium = serializers.SerializerMethodField()
    days_since_joined = serializers.SerializerMethodField()
    active_subscription = serializers.SerializerMethodField()

    class Meta:
        model = Profile
        fields = ["id", "full_name", "is_premium", "days_since_joined", "active_subscription"]

    def get_full_name(self, obj):
        return f"{obj.user.first_name} {obj.user.last_name}"

    def get_is_premium(self, obj):
        return obj.user.subscriptions.filter(plan="premium", active=True).exists()

    def get_days_since_joined(self, obj):
        return (timezone.now() - obj.user.date_joined).days

    def get_active_subscription(self, obj):
        sub = obj.user.subscriptions.filter(active=True).first()
        return sub.plan if sub else None


# RIGHT - move logic to model, use properties and annotations
class Profile(models.Model):
    # ...
    @property
    def full_name(self):
        return f"{self.user.first_name} {self.user.last_name}"

    @property
    def is_premium(self):
        return self.user.has_active_subscription("premium")


class ProfileSerializer(serializers.ModelSerializer):
    full_name = serializers.CharField(source="full_name", read_only=True)
    is_premium = serializers.BooleanField(source="is_premium", read_only=True)

    class Meta:
        model = Profile
        fields = ["id", "full_name", "is_premium"]
```

## Context and Request Access

```python
class InvitationSerializer(serializers.ModelSerializer):
    class Meta:
        model = Invitation
        fields = ["id", "email", "team", "role"]

    def validate(self, attrs):
        request = self.context["request"]
        team = attrs["team"]
        if not team.members.filter(user=request.user, role="admin").exists():
            raise serializers.ValidationError("Only team admins can send invitations.")
        return attrs

    def create(self, validated_data):
        validated_data["invited_by"] = self.context["request"].user
        return Invitation.objects.send_invitation(**validated_data)
```

## Quick Reference

| Do | Don't |
|----|-------|
| `fields = ["id", "name", ...]` | `fields = "__all__"` |
| `read_only_fields` for computed data | Writable fields for server-managed data |
| Separate read/write serializers | One serializer doing everything |
| `validate_<field>` for field rules | Validation in views |
| `validate()` for cross-field rules | Conditional checks in `create()` |
| Delegate `create()` to model methods | Business logic in serializer |
| Nested serializers for reads | Deep nested writes |
| `PrimaryKeyRelatedField` for writes | Nested object creation |
| Model properties over `SerializerMethodField` | Many `get_*` methods |
| `source` kwarg for field mapping | Manual data transformation |

## Common Mistakes

1. **`fields = "__all__"`** - Exposes internal fields. Always whitelist explicitly
2. **Business logic in create/update** - Serializers validate and delegate, models implement
3. **Deeply nested writes** - Use flat IDs for writes, nested serializers for reads only
4. **Validation in views** - All input validation belongs in serializers
5. **SerializerMethodField overuse** - If your model had the right properties, you would not need them
6. **Missing read_only_fields** - Server-managed fields (id, timestamps) must be read-only
7. **One serializer for everything** - Separate read and write serializers when they diverge

**Remember:** Serializers are translators, not implementers. They validate input, format output, and delegate everything else.
