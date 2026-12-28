import json
import threading
from datetime import timedelta, timezone
from pathlib import Path

import pytest

from conftest import make_ingredient
from ramekin_client.api import PhotosApi, RecipesApi, TagsApi
from ramekin_client.exceptions import ApiException
from ramekin_client.models import (
    CreateRecipeRequest,
    Direction,
    SortBy,
    UpdateRecipeRequest,
)

ZERO_UUID = "00000000-0000-0000-0000-000000000000"


def current_version_id(recipes_api: RecipesApi, recipe_id):
    return recipes_api.get_recipe(recipe_id).version_id


def test_list_recipes_empty(authed_api_client):
    """Test listing recipes when user has no recipes."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    response = recipes_api.list_recipes(offset=10)
    assert response.recipes == []
    assert response.pagination.total == 0
    assert response.pagination.offset == 10


def test_list_recipes_requires_auth(unauthed_api_client):
    """Test that listing recipes requires authentication."""
    recipes_api = RecipesApi(unauthed_api_client)

    with pytest.raises(ApiException) as exc_info:
        recipes_api.list_recipes()

    assert exc_info.value.status == 401


def test_create_recipe_success(authed_api_client):
    """Test creating a recipe successfully."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    request = CreateRecipeRequest(
        title="Test Recipe",
        instructions="Mix ingredients and cook.",
        ingredients=[
            make_ingredient(item="flour", amount="2", unit="cups"),
            make_ingredient(item="sugar", amount="1", unit="cup"),
        ],
        description="A test recipe",
        tags=["test", "easy"],
    )

    response = recipes_api.create_recipe(request)
    assert response.id is not None


def test_create_recipe_requires_auth(unauthed_api_client):
    """Test that creating a recipe requires authentication."""
    recipes_api = RecipesApi(unauthed_api_client)

    request = CreateRecipeRequest(
        title="Test Recipe",
        instructions="Mix ingredients and cook.",
        ingredients=[],
    )

    with pytest.raises(ApiException) as exc_info:
        recipes_api.create_recipe(request)

    assert exc_info.value.status == 401


def test_create_recipe_empty_title_fails(authed_api_client):
    """Test that creating a recipe with empty title fails."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    request = CreateRecipeRequest(
        title="   ",
        instructions="Mix ingredients and cook.",
        ingredients=[],
    )

    with pytest.raises(ApiException) as exc_info:
        recipes_api.create_recipe(request)

    assert exc_info.value.status == 400


def test_create_recipe_empty_instructions_fails(authed_api_client):
    """Test that creating a recipe with empty instructions fails."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    request = CreateRecipeRequest(
        title="Test Recipe",
        instructions="   ",
        ingredients=[],
    )

    with pytest.raises(ApiException) as exc_info:
        recipes_api.create_recipe(request)

    assert exc_info.value.status == 400


def test_get_recipe_success(authed_api_client):
    """Test getting a recipe by ID."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create a recipe first
    create_request = CreateRecipeRequest(
        title="Get Test Recipe",
        instructions="Step 1: Do this. Step 2: Do that.",
        ingredients=[
            make_ingredient(item="eggs", amount="3"),
            make_ingredient(item="milk", amount="1", unit="cup", note="whole milk"),
        ],
        description="A recipe to test get",
        source_url="https://example.com/recipe",
        source_name="Example Recipes",
        tags=["breakfast", "quick"],
    )

    create_response = recipes_api.create_recipe(create_request)
    recipe_id = str(create_response.id)

    # Get the recipe
    recipe = recipes_api.get_recipe(id=recipe_id)

    assert str(recipe.id) == recipe_id
    assert recipe.title == "Get Test Recipe"
    assert recipe.instructions == "Step 1: Do this. Step 2: Do that."
    assert recipe.description == "A recipe to test get"
    assert recipe.source_url == "https://example.com/recipe"
    assert recipe.source_name == "Example Recipes"
    assert len(recipe.ingredients) == 2
    assert recipe.ingredients[0].item == "eggs"
    assert recipe.ingredients[1].note == "whole milk"
    assert set(recipe.tags) == {"breakfast", "quick"}
    assert recipe.created_at is not None
    assert recipe.updated_at is not None


def test_get_recipe_not_found(authed_api_client):
    """Test getting a non-existent recipe returns 404."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    fake_id = "00000000-0000-0000-0000-000000000000"

    with pytest.raises(ApiException) as exc_info:
        recipes_api.get_recipe(id=fake_id)

    assert exc_info.value.status == 404


def test_get_recipe_requires_auth(unauthed_api_client):
    """Test that getting a recipe requires authentication."""
    recipes_api = RecipesApi(unauthed_api_client)

    with pytest.raises(ApiException) as exc_info:
        recipes_api.get_recipe(id="00000000-0000-0000-0000-000000000000")

    assert exc_info.value.status == 401


def test_update_recipe_success(authed_api_client):
    """Test updating a recipe."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create a recipe first
    create_request = CreateRecipeRequest(
        title="Original Title",
        instructions="Original instructions",
        ingredients=[make_ingredient(item="original ingredient")],
    )

    create_response = recipes_api.create_recipe(create_request)
    recipe_id = str(create_response.id)

    # Update the recipe
    update_request = UpdateRecipeRequest(
        expected_version_id=current_version_id(recipes_api, recipe_id),
        title="Updated Title",
        instructions="Updated instructions",
        ingredients=[
            make_ingredient(item="new ingredient 1"),
            make_ingredient(item="new ingredient 2"),
        ],
        description="Now with a description",
        tags=["updated"],
    )

    recipes_api.update_recipe(id=recipe_id, update_recipe_request=update_request)

    # Verify the update
    recipe = recipes_api.get_recipe(id=recipe_id)
    assert recipe.title == "Updated Title"
    assert recipe.instructions == "Updated instructions"
    assert recipe.description == "Now with a description"
    assert len(recipe.ingredients) == 2
    assert recipe.tags == ["updated"]


def test_update_recipe_partial(authed_api_client):
    """Test partially updating a recipe (only some fields)."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create a recipe first
    create_request = CreateRecipeRequest(
        title="Original Title",
        instructions="Original instructions",
        ingredients=[make_ingredient(item="ingredient")],
        description="Original description",
    )

    create_response = recipes_api.create_recipe(create_request)
    recipe_id = str(create_response.id)

    # Update only the title
    update_request = UpdateRecipeRequest(
        expected_version_id=current_version_id(recipes_api, recipe_id),
        title="New Title Only",
    )

    recipes_api.update_recipe(id=recipe_id, update_recipe_request=update_request)

    # Verify only title changed
    recipe = recipes_api.get_recipe(id=recipe_id)
    assert recipe.title == "New Title Only"
    assert recipe.instructions == "Original instructions"
    assert recipe.description == "Original description"


def test_create_and_update_trim_title(authed_api_client):
    """Leading/trailing whitespace never reaches the stored title."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    create_response = recipes_api.create_recipe(
        CreateRecipeRequest(
            title="  Reverse-Seared Steak \n",
            instructions="Sear it",
            ingredients=[make_ingredient(item="steak")],
        )
    )
    recipe_id = str(create_response.id)
    assert recipes_api.get_recipe(id=recipe_id).title == "Reverse-Seared Steak"

    recipes_api.update_recipe(
        id=recipe_id,
        update_recipe_request=UpdateRecipeRequest(
            expected_version_id=current_version_id(recipes_api, recipe_id),
            title="Bless This Pickle Sandwich ",
        ),
    )
    assert recipes_api.get_recipe(id=recipe_id).title == "Bless This Pickle Sandwich"


def test_concurrent_updates_allow_exactly_one_writer(authed_api_client):
    """Two edits of one version cannot both become current."""
    client, _user_id = authed_api_client
    recipes_api = RecipesApi(client)
    created = recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Original",
            instructions="Cook it.",
            ingredients=[],
        )
    )
    expected_version_id = current_version_id(recipes_api, created.id)
    start = threading.Barrier(3)
    outcomes: list[tuple[str, int | None, str | None]] = []

    def update(title: str) -> None:
        start.wait()
        try:
            recipes_api.update_recipe(
                created.id,
                UpdateRecipeRequest(
                    expected_version_id=expected_version_id,
                    title=title,
                ),
            )
            outcomes.append(("success", None, None))
        except ApiException as error:
            outcomes.append(("error", error.status, error.body))

    threads = [
        threading.Thread(target=update, args=("First edit",)),
        threading.Thread(target=update, args=("Second edit",)),
    ]
    for thread in threads:
        thread.start()
    start.wait()
    for thread in threads:
        thread.join(timeout=5)
        assert not thread.is_alive()

    assert sorted((kind, status) for kind, status, _body in outcomes) == [
        ("error", 409),
        ("success", None),
    ]
    conflict_body = next(body for kind, _status, body in outcomes if kind == "error")
    assert json.loads(conflict_body)["code"] == "conflict"


def test_update_recipe_rejects_missing_expected_version(authed_api_client):
    """The wire contract requires callers to identify the edited version."""
    client, _user_id = authed_api_client
    recipes_api = RecipesApi(client)
    created = recipes_api.create_recipe(
        CreateRecipeRequest(title="Original", instructions="Cook it.", ingredients=[])
    )

    response = client.rest_client.request(
        "PUT",
        f"{client.configuration.host}/api/recipes/{created.id}",
        headers={
            "Authorization": f"Bearer {client.configuration.access_token}",
            "Content-Type": "application/json",
        },
        body=json.dumps({"title": "Missing version"}),
    )
    response.read()

    assert response.status == 400
    assert json.loads(response.data)["code"] == "invalid_request"


def test_update_recipe_not_found(authed_api_client):
    """Test updating a non-existent recipe returns 404."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    fake_id = "00000000-0000-0000-0000-000000000000"
    update_request = UpdateRecipeRequest(
        expected_version_id=ZERO_UUID, title="New Title"
    )

    with pytest.raises(ApiException) as exc_info:
        recipes_api.update_recipe(id=fake_id, update_recipe_request=update_request)

    assert exc_info.value.status == 404


def test_update_recipe_empty_title_fails(authed_api_client):
    """Test that updating a recipe with empty title fails."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create a recipe first
    create_request = CreateRecipeRequest(
        title="Original Title",
        instructions="Instructions",
        ingredients=[],
    )

    create_response = recipes_api.create_recipe(create_request)
    recipe_id = str(create_response.id)

    # Try to update with empty title
    update_request = UpdateRecipeRequest(
        expected_version_id=current_version_id(recipes_api, recipe_id), title="   "
    )

    with pytest.raises(ApiException) as exc_info:
        recipes_api.update_recipe(id=recipe_id, update_recipe_request=update_request)

    assert exc_info.value.status == 400


def test_update_recipe_requires_auth(unauthed_api_client):
    """Test that updating a recipe requires authentication."""
    recipes_api = RecipesApi(unauthed_api_client)

    update_request = UpdateRecipeRequest(
        expected_version_id=ZERO_UUID, title="New Title"
    )

    with pytest.raises(ApiException) as exc_info:
        recipes_api.update_recipe(
            id="00000000-0000-0000-0000-000000000000",
            update_recipe_request=update_request,
        )

    assert exc_info.value.status == 401


def test_update_recipe_clear_optional_fields(authed_api_client):
    """Test that optional fields can be cleared back to null."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create recipe with all optional fields populated
    create_response = recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Full Recipe",
            instructions="Cook it.",
            ingredients=[],
            description="A nice recipe",
            source_url="https://example.com",
            source_name="Example",
            servings="4",
            prep_time="10 min",
            cook_time="20 min",
            total_time="30 min",
            rating=4,
            difficulty="Easy",
            nutritional_info="200 cal",
            notes="Some notes",
        )
    )
    recipe_id = str(create_response.id)

    # Verify fields are populated
    recipe = recipes_api.get_recipe(id=recipe_id)
    assert recipe.description == "A nice recipe"
    assert recipe.source_url == "https://example.com"
    assert recipe.rating == 4
    assert recipe.notes == "Some notes"

    # Clear all optional fields by explicitly setting them to None
    recipes_api.update_recipe(
        id=recipe_id,
        update_recipe_request=UpdateRecipeRequest(
            expected_version_id=recipe.version_id,
            description=None,
            source_url=None,
            source_name=None,
            servings=None,
            prep_time=None,
            cook_time=None,
            total_time=None,
            rating=None,
            difficulty=None,
            nutritional_info=None,
            notes=None,
        ),
    )

    # Verify all fields are now null
    recipe = recipes_api.get_recipe(id=recipe_id)
    assert recipe.description is None
    assert recipe.source_url is None
    assert recipe.source_name is None
    assert recipe.servings is None
    assert recipe.prep_time is None
    assert recipe.cook_time is None
    assert recipe.total_time is None
    assert recipe.rating is None
    assert recipe.difficulty is None
    assert recipe.nutritional_info is None
    assert recipe.notes is None

    # Verify non-cleared fields are preserved
    assert recipe.title == "Full Recipe"
    assert recipe.instructions == "Cook it."


def test_delete_recipe_success(authed_api_client):
    """Test deleting a recipe."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create a recipe first
    create_request = CreateRecipeRequest(
        title="Recipe to Delete",
        instructions="Instructions",
        ingredients=[],
    )

    create_response = recipes_api.create_recipe(create_request)
    recipe_id = str(create_response.id)

    # Delete the recipe
    recipes_api.delete_recipe(id=recipe_id)

    # Verify it's gone
    with pytest.raises(ApiException) as exc_info:
        recipes_api.get_recipe(id=recipe_id)

    assert exc_info.value.status == 404


def test_delete_recipe_not_found(authed_api_client):
    """Test deleting a non-existent recipe returns 404."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    fake_id = "00000000-0000-0000-0000-000000000000"

    with pytest.raises(ApiException) as exc_info:
        recipes_api.delete_recipe(id=fake_id)

    assert exc_info.value.status == 404


def test_delete_recipe_requires_auth(unauthed_api_client):
    """Test that deleting a recipe requires authentication."""
    recipes_api = RecipesApi(unauthed_api_client)

    with pytest.raises(ApiException) as exc_info:
        recipes_api.delete_recipe(id="00000000-0000-0000-0000-000000000000")

    assert exc_info.value.status == 401


def test_list_recipes_returns_created_recipes(authed_api_client):
    """Test that list_recipes returns recipes the user has created."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create two recipes
    recipe1 = recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Recipe 1",
            instructions="Instructions 1",
            ingredients=[],
            tags=["tag1"],
        )
    )
    recipe2 = recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Recipe 2",
            instructions="Instructions 2",
            ingredients=[],
            description="Description 2",
        )
    )

    # List recipes
    response = recipes_api.list_recipes()
    assert len(response.recipes) == 2

    # Check that both created recipes are in the list
    recipe_ids = {str(r.id) for r in response.recipes}
    assert str(recipe1.id) in recipe_ids
    assert str(recipe2.id) in recipe_ids

    # Verify each recipe has required fields
    for recipe in response.recipes:
        assert recipe.id is not None
        assert recipe.title is not None
        assert recipe.created_at is not None
        assert recipe.updated_at is not None


def test_list_recipes_created_date_filter_covers_whole_utc_day(authed_api_client):
    """created: filters name inclusive UTC calendar days on both ends."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    created = recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Boundary Recipe",
            instructions="Instructions",
            ingredients=[],
        )
    )
    recipe = recipes_api.get_recipe(str(created.id))
    created_day = recipe.created_at.astimezone(timezone.utc).date()
    day_before = created_day - timedelta(days=1)
    day_after = created_day + timedelta(days=1)

    def listed_ids(q: str) -> set[str]:
        return {str(r.id) for r in recipes_api.list_recipes(q=q).recipes}

    recipe_id = str(recipe.id)
    # Inclusive bounds: the creation day itself matches on both ends.
    assert recipe_id in listed_ids(f"created:<{created_day}")
    assert recipe_id in listed_ids(f"created:>{created_day}")
    assert recipe_id in listed_ids(f"created:{created_day}")
    assert recipe_id in listed_ids(f"created:{created_day}..{created_day}")
    # Days that exclude the creation day filter it out.
    assert recipe_id not in listed_ids(f"created:<{day_before}")
    assert recipe_id not in listed_ids(f"created:>{day_after}")


def test_recipes_only_visible_to_owner(authed_api_client, second_authed_api_client):
    """Test that users can only see their own recipes."""
    client1, user1_id = authed_api_client
    client2, user2_id = second_authed_api_client
    recipes_api1 = RecipesApi(client1)
    recipes_api2 = RecipesApi(client2)

    # User 1 creates a recipe
    recipes_api1.create_recipe(
        CreateRecipeRequest(
            title="User 1 Recipe",
            instructions="Instructions",
            ingredients=[],
        )
    )

    # User 2 creates a recipe
    recipes_api2.create_recipe(
        CreateRecipeRequest(
            title="User 2 Recipe",
            instructions="Instructions",
            ingredients=[],
        )
    )

    # User 1 should only see their own recipe
    user1_recipes = recipes_api1.list_recipes()
    assert len(user1_recipes.recipes) == 1
    assert user1_recipes.recipes[0].title == "User 1 Recipe"

    # User 2 should only see their own recipe
    user2_recipes = recipes_api2.list_recipes()
    assert len(user2_recipes.recipes) == 1
    assert user2_recipes.recipes[0].title == "User 2 Recipe"


def test_cannot_access_other_users_recipe(authed_api_client, second_authed_api_client):
    """Test that a user cannot get/update/delete another user's recipe."""
    client1, user1_id = authed_api_client
    client2, user2_id = second_authed_api_client
    recipes_api1 = RecipesApi(client1)
    recipes_api2 = RecipesApi(client2)

    # User 1 creates a recipe
    create_response = recipes_api1.create_recipe(
        CreateRecipeRequest(
            title="User 1 Private Recipe",
            instructions="Secret instructions",
            ingredients=[],
        )
    )
    recipe_id = str(create_response.id)

    # User 2 should not be able to get it
    with pytest.raises(ApiException) as exc_info:
        recipes_api2.get_recipe(id=recipe_id)
    assert exc_info.value.status == 404

    # User 2 should not be able to update it
    with pytest.raises(ApiException) as exc_info:
        recipes_api2.update_recipe(
            id=recipe_id,
            update_recipe_request=UpdateRecipeRequest(
                expected_version_id=ZERO_UUID, title="Hacked!"
            ),
        )
    assert exc_info.value.status == 404

    # User 2 should not be able to delete it
    with pytest.raises(ApiException) as exc_info:
        recipes_api2.delete_recipe(id=recipe_id)
    assert exc_info.value.status == 404

    # Verify it still exists for user 1
    recipe = recipes_api1.get_recipe(id=recipe_id)
    assert recipe.title == "User 1 Private Recipe"


def test_list_recipes_pagination_defaults(authed_api_client):
    """Test that pagination defaults work (limit=20, offset=0)."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create 30 recipes
    for i in range(30):
        recipes_api.create_recipe(
            create_recipe_request=CreateRecipeRequest(
                title=f"Recipe {i:02d}",
                instructions="Test instructions",
                ingredients=[],
            )
        )

    # List without pagination params
    response = recipes_api.list_recipes()

    # Should return only 20 (default limit)
    assert len(response.recipes) == 20
    assert response.pagination.total == 30
    assert response.pagination.limit == 20
    assert response.pagination.offset == 0


def test_list_recipes_pagination_custom(authed_api_client):
    """Test custom limit and offset."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create 50 recipes
    for i in range(50):
        recipes_api.create_recipe(
            create_recipe_request=CreateRecipeRequest(
                title=f"Recipe {i:02d}",
                instructions="Test instructions",
                ingredients=[],
            )
        )

    # Get second page with limit=10
    response = recipes_api.list_recipes(limit=10, offset=10)

    assert len(response.recipes) == 10
    assert response.pagination.total == 50
    assert response.pagination.limit == 10
    assert response.pagination.offset == 10


def test_list_recipes_pagination_max_limit(authed_api_client):
    """Test that limit is clamped to 1000."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create 10 recipes
    for i in range(10):
        recipes_api.create_recipe(
            create_recipe_request=CreateRecipeRequest(
                title=f"Recipe {i}",
                instructions="Test instructions",
                ingredients=[],
            )
        )

    # Request limit=9999
    response = recipes_api.list_recipes(limit=9999)

    # Actual limit should be clamped to 1000
    assert response.pagination.limit == 1000
    assert response.pagination.total == 10
    assert len(response.recipes) == 10  # Only 10 exist


def test_list_recipes_pagination_total_count(authed_api_client):
    """Test that total count is accurate across pages."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create 25 recipes
    for i in range(25):
        recipes_api.create_recipe(
            create_recipe_request=CreateRecipeRequest(
                title=f"Recipe {i:02d}",
                instructions="Test instructions",
                ingredients=[],
            )
        )

    # Request page 1
    page1 = recipes_api.list_recipes(limit=20, offset=0)
    assert page1.pagination.total == 25
    assert len(page1.recipes) == 20

    # Request page 2
    page2 = recipes_api.list_recipes(limit=20, offset=20)
    assert page2.pagination.total == 25  # Same total
    assert len(page2.recipes) == 5  # Only 5 remaining


def test_list_recipes_empty_page_preserves_total(authed_api_client):
    """Empty pages retain the total for both unfiltered and filtered lists."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    for i in range(3):
        recipes_api.create_recipe(
            CreateRecipeRequest(
                title=f"Matching Recipe {i}",
                instructions="Cook it",
                ingredients=[],
                source_name="Matching Source",
            )
        )
    for i in range(2):
        recipes_api.create_recipe(
            CreateRecipeRequest(
                title=f"Other Recipe {i}",
                instructions="Cook it",
                ingredients=[],
                source_name="Other Source",
            )
        )

    at_end = recipes_api.list_recipes(offset=5)
    assert at_end.recipes == []
    assert at_end.pagination.total == 5

    beyond_end = recipes_api.list_recipes(offset=8)
    assert beyond_end.recipes == []
    assert beyond_end.pagination.total == 5

    filtered_at_end = recipes_api.list_recipes(q="source:Matching", offset=3)
    assert filtered_at_end.recipes == []
    assert filtered_at_end.pagination.total == 3


def test_list_recipes_pagination_ordering(authed_api_client):
    """Test that pagination preserves order (updated_at DESC)."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create recipes sequentially
    recipe_ids = []
    for i in range(5):
        result = recipes_api.create_recipe(
            create_recipe_request=CreateRecipeRequest(
                title=f"Recipe {i}",
                instructions="Test instructions",
                ingredients=[],
            )
        )
        recipe_ids.append(result.id)

    first = recipes_api.list_recipes(limit=3)
    second = recipes_api.list_recipes(limit=3, offset=3)
    recipes = first.recipes + second.recipes

    # Creations can share a millisecond. The server breaks ties by ascending ID.
    assert sorted(recipe.id for recipe in recipes) == sorted(recipe_ids)
    keys = [(-recipe.updated_at.timestamp(), recipe.id) for recipe in recipes]
    assert keys == sorted(keys)


# Search query tests


def test_search_by_title(authed_api_client):
    """Test searching recipes by title."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create recipes with different titles
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Chicken Parmesan",
            instructions="Cook it",
            ingredients=[],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Beef Stew",
            instructions="Cook it",
            ingredients=[],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Grilled Chicken Salad",
            instructions="Cook it",
            ingredients=[],
        )
    )

    # Search for chicken
    response = recipes_api.list_recipes(q="chicken")
    assert len(response.recipes) == 2
    titles = {r.title for r in response.recipes}
    assert "Chicken Parmesan" in titles
    assert "Grilled Chicken Salad" in titles


def test_search_by_description(authed_api_client):
    """Test searching recipes by description."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Mystery Dish",
            description="A delicious vegetarian meal",
            instructions="Cook it",
            ingredients=[],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Another Dish",
            description="A meaty feast",
            instructions="Cook it",
            ingredients=[],
        )
    )

    response = recipes_api.list_recipes(q="vegetarian")
    assert len(response.recipes) == 1
    assert response.recipes[0].title == "Mystery Dish"


def test_search_case_insensitive(authed_api_client):
    """Test that search is case-insensitive."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="UPPERCASE RECIPE",
            instructions="Cook it",
            ingredients=[],
        )
    )

    response = recipes_api.list_recipes(q="uppercase")
    assert len(response.recipes) == 1

    response = recipes_api.list_recipes(q="UPPERCASE")
    assert len(response.recipes) == 1


def test_search_short_tokens(authed_api_client):
    """Tokens under three characters are too short for the trigram index and
    match through a scan of the same normalized text, accents and case
    folded, LIKE wildcards literal."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)
    matching = recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Œ Dish",
            instructions="Cook it",
            ingredients=[make_ingredient(item="flour")],
            notes="Serve with jus at 50% power",
        )
    ).id
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Plain Dish",
            instructions="Cook it",
            ingredients=[make_ingredient(item="flour")],
        )
    )

    for query in ["oe", "OE", "Œ", "ju", "0%"]:
        response = recipes_api.list_recipes(q=query)
        assert [r.id for r in response.recipes] == [matching], query
    assert recipes_api.list_recipes(q="_%").recipes == []


def test_search_accent_insensitive(authed_api_client):
    """Search is accent-insensitive: plain ASCII matches diacritics and vice versa."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Crème Brûlée",
            instructions="Torch the top",
            ingredients=[],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Jalapeno Poppers",
            description="Stuffed jalapeños with cream cheese",
            instructions="Bake",
            ingredients=[],
        )
    )

    # Plain ASCII query finds accented title.
    response = recipes_api.list_recipes(q="creme brulee")
    assert {r.title for r in response.recipes} == {"Crème Brûlée"}

    # Accented query finds plain-ASCII content.
    response = recipes_api.list_recipes(q="jalapeño")
    assert {r.title for r in response.recipes} == {"Jalapeno Poppers"}

    # Accented query also finds accented content.
    response = recipes_api.list_recipes(q="crème")
    assert {r.title for r in response.recipes} == {"Crème Brûlée"}


def test_create_recipe_rejects_invalid_tag_name(authed_api_client):
    """Invalid hierarchical tag names are rejected when creating a recipe."""
    client, _ = authed_api_client
    recipes_api = RecipesApi(client)

    with pytest.raises(ApiException) as exc_info:
        recipes_api.create_recipe(
            CreateRecipeRequest(
                title="bad tags",
                instructions="none",
                ingredients=[make_ingredient(item="water", amount="1", unit="cup")],
                tags=["a:b:c"],
            )
        )
    assert exc_info.value.status == 400


def test_create_recipe_trims_tag_names_before_storage(authed_api_client):
    """Recipe tags with outer whitespace are normalized to the trimmed form
    so `  course:breakfast  ` doesn't create a distinct user_tags row from
    `course:breakfast`."""
    client, _ = authed_api_client
    recipes_api = RecipesApi(client)
    tags_api = TagsApi(client)

    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="padded",
            instructions="none",
            ingredients=[make_ingredient(item="water", amount="1", unit="cup")],
            tags=["  course:breakfast  "],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="clean",
            instructions="none",
            ingredients=[make_ingredient(item="water", amount="1", unit="cup")],
            tags=["course:breakfast"],
        )
    )

    names = [t.name for t in tags_api.list_all_tags().tags]
    assert names.count("course:breakfast") == 1
    assert "  course:breakfast  " not in names


def test_filter_by_single_tag(authed_api_client):
    """Test filtering by a single tag."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Quick Breakfast",
            instructions="Cook it",
            ingredients=[],
            tags=["breakfast", "quick"],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Slow Dinner",
            instructions="Cook it",
            ingredients=[],
            tags=["dinner", "slow"],
        )
    )

    response = recipes_api.list_recipes(q="tag:breakfast")
    assert len(response.recipes) == 1
    assert response.recipes[0].title == "Quick Breakfast"


def test_filter_by_multiple_tags_and_logic(authed_api_client):
    """Test filtering by multiple tags uses AND logic."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Quick Breakfast",
            instructions="Cook it",
            ingredients=[],
            tags=["breakfast", "quick"],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Slow Breakfast",
            instructions="Cook it",
            ingredients=[],
            tags=["breakfast", "slow"],
        )
    )

    # Both tags must match
    response = recipes_api.list_recipes(q="tag:breakfast tag:quick")
    assert len(response.recipes) == 1
    assert response.recipes[0].title == "Quick Breakfast"


def test_filter_by_tag_case_insensitive(authed_api_client):
    """Test that tag filtering is case-insensitive."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Mixed Case Recipe",
            instructions="Cook it",
            ingredients=[],
            tags=["Breakfast", "QUICK", "Vegetarian"],
        )
    )

    # Search with different cases should all match
    response = recipes_api.list_recipes(q="tag:breakfast")
    assert len(response.recipes) == 1

    response = recipes_api.list_recipes(q="tag:BREAKFAST")
    assert len(response.recipes) == 1

    response = recipes_api.list_recipes(q="tag:quick")
    assert len(response.recipes) == 1

    response = recipes_api.list_recipes(q="tag:vegetarian")
    assert len(response.recipes) == 1


def test_filter_by_source(authed_api_client):
    """Test filtering by source name."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="NYT Recipe",
            instructions="Cook it",
            ingredients=[],
            source_name="New York Times",
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Other Recipe",
            instructions="Cook it",
            ingredients=[],
            source_name="AllRecipes",
        )
    )

    response = recipes_api.list_recipes(q="source:York")
    assert len(response.recipes) == 1
    assert response.recipes[0].title == "NYT Recipe"


@pytest.mark.parametrize("character", ["％", "﹪", "＿", "∖", "﹨", "＼"])
def test_source_normalization_preserves_literal_metacharacters(
    authed_api_client, character
):
    client, _ = authed_api_client
    recipes_api = RecipesApi(client)
    literal = {"％": "%", "﹪": "%", "＿": "_", "∖": "\\", "﹨": "\\", "＼": "\\"}[
        character
    ]
    expected = recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Literal source",
            instructions="Cook",
            ingredients=[],
            source_name=f"a{literal}b",
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Nonliteral source",
            instructions="Cook",
            ingredients=[],
            source_name="axb ab",
        )
    )
    response = recipes_api.list_recipes(q=f"source:a{character}b")
    assert [recipe.id for recipe in response.recipes] == [expected.id]


def test_filter_photo_size_and_dim(authed_api_client, test_image):
    """Test filtering recipes by photo file size / photo dimensions."""
    client, _ = authed_api_client
    recipes_api = RecipesApi(client)
    photos_api = PhotosApi(client)

    upload = photos_api.upload(file=("bread.png", test_image))
    photo_id = str(upload.id)

    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Has A Photo",
            instructions="Cook it",
            ingredients=[],
            photo_ids=[photo_id],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="No Photo",
            instructions="Cook it",
            ingredients=[],
        )
    )

    # Photo should match both "anything smaller than a huge number" filters
    response = recipes_api.list_recipes(q="photo_size:<99999999")
    titles = {r.title for r in response.recipes}
    assert "Has A Photo" in titles
    assert "No Photo" not in titles

    response = recipes_api.list_recipes(q="photo_dim:<99999")
    titles = {r.title for r in response.recipes}
    assert "Has A Photo" in titles
    assert "No Photo" not in titles

    # And neither filter should match when the threshold is 1
    response = recipes_api.list_recipes(q="photo_size:<1")
    assert all(r.title != "Has A Photo" for r in response.recipes)
    response = recipes_api.list_recipes(q="photo_dim:<1")
    assert all(r.title != "Has A Photo" for r in response.recipes)


def test_filter_has_photos(authed_api_client):
    """Test filtering by presence of photos."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create recipe without photos
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="No Photos Recipe",
            instructions="Cook it",
            ingredients=[],
        )
    )

    # Note: We can't easily add photos in this test, so just test no:photos
    response = recipes_api.list_recipes(q="no:photos")
    assert len(response.recipes) == 1
    assert response.recipes[0].title == "No Photos Recipe"

    response = recipes_api.list_recipes(q="has:photos")
    assert len(response.recipes) == 0


def test_combined_search_and_filters(authed_api_client):
    """Test combining text search with filters."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Chicken Dinner",
            instructions="Cook it",
            ingredients=[],
            tags=["dinner"],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Chicken Breakfast",
            instructions="Cook it",
            ingredients=[],
            tags=["breakfast"],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Beef Dinner",
            instructions="Cook it",
            ingredients=[],
            tags=["dinner"],
        )
    )

    # Search for chicken with dinner tag
    response = recipes_api.list_recipes(q="chicken tag:dinner")
    assert len(response.recipes) == 1
    assert response.recipes[0].title == "Chicken Dinner"


def test_quoted_search_phrase(authed_api_client):
    """Test searching with quoted phrases."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Green Bean Casserole",
            instructions="Cook it",
            ingredients=[],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Green Salad with Beans",
            instructions="Cook it",
            ingredients=[],
        )
    )

    # Search for exact phrase "green bean"
    response = recipes_api.list_recipes(q='"green bean"')
    assert len(response.recipes) == 1
    assert response.recipes[0].title == "Green Bean Casserole"


def test_search_with_pagination(authed_api_client):
    """Test that search works with pagination."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create 5 chicken recipes
    for i in range(5):
        recipes_api.create_recipe(
            CreateRecipeRequest(
                title=f"Chicken Recipe {i}",
                instructions="Cook it",
                ingredients=[],
            )
        )

    # Create 3 beef recipes
    for i in range(3):
        recipes_api.create_recipe(
            CreateRecipeRequest(
                title=f"Beef Recipe {i}",
                instructions="Cook it",
                ingredients=[],
            )
        )

    # Search for chicken with limit
    response = recipes_api.list_recipes(q="chicken", limit=2)
    assert len(response.recipes) == 2
    assert response.pagination.total == 5

    # Get next page
    response = recipes_api.list_recipes(q="chicken", limit=2, offset=2)
    assert len(response.recipes) == 2
    assert response.pagination.total == 5


def _create_garlic_bread_corpus(recipes_api):
    """Three recipes matching "garlic bread", created worst-match-last so
    that recency ordering would invert the expected relevance ordering."""
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Garlic Bread",
            instructions="Mix garlic into butter. Spread on bread. Bake.",
            ingredients=[make_ingredient("baguette"), make_ingredient("garlic")],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Cheesy Garlic Bread Bites",
            instructions="Cut bread into cubes. Top with garlic and cheese.",
            ingredients=[make_ingredient("bread"), make_ingredient("garlic")],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Roast Chicken",
            instructions="Stuff with garlic. Serve with bread.",
            ingredients=[
                make_ingredient("whole chicken"),
                make_ingredient("garlic"),
                make_ingredient("bread crumbs"),
            ],
        )
    )


def test_search_relevance_default_ordering(authed_api_client):
    """Text searches default to relevance: title matches rank above
    body-only matches regardless of recency."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)
    _create_garlic_bread_corpus(recipes_api)

    response = recipes_api.list_recipes(q="garlic bread")
    titles = [r.title for r in response.recipes]
    assert titles == ["Garlic Bread", "Cheesy Garlic Bread Bites", "Roast Chicken"]

    # Explicit relevance behaves identically to the default.
    response = recipes_api.list_recipes(q="garlic bread", sort_by=SortBy.RELEVANCE)
    assert [r.title for r in response.recipes] == titles


def test_search_relevance_pagination(authed_api_client):
    """Relevance ordering paginates in memory; totals and page boundaries
    must still be correct."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)
    _create_garlic_bread_corpus(recipes_api)

    response = recipes_api.list_recipes(q="garlic bread", limit=2)
    assert [r.title for r in response.recipes] == [
        "Garlic Bread",
        "Cheesy Garlic Bread Bites",
    ]
    assert response.pagination.total == 3

    response = recipes_api.list_recipes(q="garlic bread", limit=2, offset=2)
    assert [r.title for r in response.recipes] == ["Roast Chicken"]
    assert response.pagination.total == 3


def test_search_explicit_sort_overrides_relevance(authed_api_client):
    """An explicit sort_by with a text query is honored instead of
    relevance."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)
    _create_garlic_bread_corpus(recipes_api)

    response = recipes_api.list_recipes(
        q="garlic bread", sort_by=SortBy.TITLE, sort_dir=Direction.ASC
    )
    assert [r.title for r in response.recipes] == [
        "Cheesy Garlic Bread Bites",
        "Garlic Bread",
        "Roast Chicken",
    ]


def test_search_relevance_accent_insensitive(authed_api_client):
    """Relevance ranking normalizes accents the same way matching does."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Created title-match-first so recency ordering would invert the
    # expected relevance ordering.
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Crème Brûlée",
            instructions="Bake in a water bath. Torch the sugar.",
            ingredients=[],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Custard Base",
            description="Use for crème brûlée later.",
            instructions="Whisk and chill.",
            ingredients=[],
        )
    )

    response = recipes_api.list_recipes(q="creme brulee")
    assert [r.title for r in response.recipes] == ["Crème Brûlée", "Custard Base"]


def test_search_relevance_ligature_expansion(authed_api_client):
    """The normalization contract expands ligatures (Œ -> OE); the scorer must rank
    the same way so a ligature title still wins for its ascii query."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Created title-match-first so recency ordering would invert the
    # expected relevance ordering.
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Œufs en Meurette",
            instructions="Poach the eggs. Reduce the wine.",
            ingredients=[],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Brunch Board",
            description="Includes oeufs en meurette on toast.",
            instructions="Assemble everything.",
            ingredients=[],
        )
    )

    response = recipes_api.list_recipes(q="oeufs")
    assert [r.title for r in response.recipes] == ["Œufs en Meurette", "Brunch Board"]


def test_search_relevance_presentation_ligature(authed_api_client):
    """The normalization contract expands presentation ligatures (U+FB01 'ﬁ' -> fi);
    the scorer must credit those matches too. If it didn't, Hot Cocoa would
    score only its 'chocolate' matches (250), tying newer Spice Blend (250)
    and losing the recency tiebreak."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Hot Cocoa",
            instructions="Warm the milk. Whisk in the chocolate.",
            ingredients=[make_ingredient("ﬁnely chopped chocolate")],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Spice Blend",
            instructions="Grind finely.",
            ingredients=[make_ingredient("chocolate shavings")],
        )
    )

    response = recipes_api.list_recipes(q="finely chocolate")
    assert [r.title for r in response.recipes] == ["Hot Cocoa", "Spice Blend"]


def test_search_relevance_measurement_text(authed_api_client):
    """Amounts and units live only in ingredient measurements; the SQL filter
    matches them via the stored JSON text, so the scorer must credit them too. If
    it didn't, Snack Mix would score 0 and lose to newer Muffins (50)."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Snack Mix",
            instructions="Toss together.",
            ingredients=[make_ingredient("sugar", amount="2", unit="cups")],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Muffins",
            instructions="Fill the cups halfway.",
            ingredients=[],
        )
    )

    response = recipes_api.list_recipes(q="cups")
    assert [r.title for r in response.recipes] == ["Snack Mix", "Muffins"]


def test_empty_search_returns_all(authed_api_client):
    """Test that empty search returns all recipes."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    for i in range(3):
        recipes_api.create_recipe(
            CreateRecipeRequest(
                title=f"Recipe {i}",
                instructions="Cook it",
                ingredients=[],
            )
        )

    # Empty q should return all
    response = recipes_api.list_recipes(q="")
    assert len(response.recipes) == 3

    # No q should return all
    response = recipes_api.list_recipes()
    assert len(response.recipes) == 3


def test_search_by_ingredient(authed_api_client):
    """Test searching recipes by ingredient name."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Pasta Dinner",
            instructions="Boil water, cook pasta",
            ingredients=[
                make_ingredient(item="spaghetti", amount="1", unit="lb"),
                make_ingredient(item="marinara sauce", amount="2", unit="cups"),
            ],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Rice Bowl",
            instructions="Cook rice, add toppings",
            ingredients=[
                make_ingredient(item="jasmine rice", amount="2", unit="cups"),
                make_ingredient(item="soy sauce", amount="2", unit="tbsp"),
            ],
        )
    )

    response = recipes_api.list_recipes(q="spaghetti")
    assert len(response.recipes) == 1
    assert response.recipes[0].title == "Pasta Dinner"


def test_search_by_instructions(authed_api_client):
    """Test searching recipes by instruction text."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Simple Dish A",
            instructions="Preheat the oven to 375 degrees and bake for 30 minutes",
            ingredients=[],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Simple Dish B",
            instructions="Stir fry in a hot wok for 5 minutes",
            ingredients=[],
        )
    )

    response = recipes_api.list_recipes(q="preheat")
    assert len(response.recipes) == 1
    assert response.recipes[0].title == "Simple Dish A"


def test_search_by_notes(authed_api_client):
    """Test searching recipes by notes field."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Recipe With Notes",
            instructions="Cook it well",
            ingredients=[],
            notes="Substitute almond milk for dairy-free version",
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Recipe Without Matching Notes",
            instructions="Prepare carefully",
            ingredients=[],
            notes="Serve hot",
        )
    )

    response = recipes_api.list_recipes(q="almond")
    assert len(response.recipes) == 1
    assert response.recipes[0].title == "Recipe With Notes"


def test_multi_word_search_matches_per_word(authed_api_client):
    """Test that multi-word search matches each word independently (AND logic)."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Chicken Noodle Soup",
            instructions="Simmer together",
            ingredients=[],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Chicken Parmesan",
            instructions="Bread and fry",
            ingredients=[],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Hearty Soup",
            instructions="Simmer together",
            ingredients=[
                make_ingredient(item="chicken breast", amount="2", unit="lbs")
            ],
        )
    )

    response = recipes_api.list_recipes(q="chicken soup")
    assert len(response.recipes) == 2
    titles = {r.title for r in response.recipes}
    assert "Chicken Noodle Soup" in titles
    assert "Hearty Soup" in titles


def test_search_across_fields(authed_api_client):
    """Test search where terms match across different fields."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Dinner Entree",
            instructions="Roast in the oven for 45 minutes",
            ingredients=[make_ingredient(item="garlic", amount="4", unit="cloves")],
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Garlic Bread",
            instructions="Toast in oven",
            ingredients=[make_ingredient(item="garlic", amount="2", unit="cloves")],
        )
    )

    response = recipes_api.list_recipes(q="garlic roast")
    assert len(response.recipes) == 1
    assert response.recipes[0].title == "Dinner Entree"


def test_list_recipes_random_order(authed_api_client):
    """Test that order=random returns recipes in random order."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create 10 recipes
    for i in range(10):
        recipes_api.create_recipe(
            CreateRecipeRequest(
                title=f"Recipe {i:02d}",
                instructions="Test instructions",
                ingredients=[],
            )
        )

    # Get recipes with random order multiple times
    # and check that we get valid results (just verifying it works, not randomness)
    response = recipes_api.list_recipes(sort_by="random", limit=1)
    assert len(response.recipes) == 1
    assert response.pagination.total == 10

    # Get another random recipe
    response2 = recipes_api.list_recipes(sort_by="random", limit=1)
    assert len(response2.recipes) == 1
    assert response2.pagination.total == 10


def test_list_recipes_direction_asc_vs_desc(authed_api_client):
    """Test that dir=asc and dir=desc return opposite orders."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create recipes
    for i in range(5):
        recipes_api.create_recipe(
            CreateRecipeRequest(
                title=f"Recipe {i}",
                instructions="Test instructions",
                ingredients=[],
            )
        )

    # Get recipes in ascending and descending order (explicitly set sort_by=updated_at)
    asc_response = recipes_api.list_recipes(
        sort_by=SortBy.UPDATED_AT, sort_dir=Direction.ASC, limit=10
    )
    desc_response = recipes_api.list_recipes(
        sort_by=SortBy.UPDATED_AT, sort_dir=Direction.DESC, limit=10
    )

    # Both should return all recipes
    assert len(asc_response.recipes) == 5
    assert len(desc_response.recipes) == 5

    # Check that timestamps are actually different and in order
    asc_times = [r.updated_at for r in asc_response.recipes]
    desc_times = [r.updated_at for r in desc_response.recipes]

    # ASC should have oldest first (times increasing)
    assert asc_times == sorted(asc_times), f"ASC not sorted: {asc_times}"
    # DESC should have newest first (times decreasing)
    assert desc_times == sorted(desc_times, reverse=True), (
        f"DESC not sorted: {desc_times}"
    )


def test_list_recipes_sort_by_rating(authed_api_client):
    """Test sorting recipes by rating, with nulls sorted last."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create recipes with different ratings (including unrated)
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Unrated", instructions="x", ingredients=[], rating=None
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Three Stars", instructions="x", ingredients=[], rating=3
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Five Stars", instructions="x", ingredients=[], rating=5
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="One Star", instructions="x", ingredients=[], rating=1
        )
    )

    # Sort by rating desc: highest first, unrated last
    desc_response = recipes_api.list_recipes(
        sort_by=SortBy.RATING, sort_dir=Direction.DESC
    )
    titles = [r.title for r in desc_response.recipes]
    assert titles == ["Five Stars", "Three Stars", "One Star", "Unrated"]

    # Sort by rating asc: lowest first, unrated last
    asc_response = recipes_api.list_recipes(
        sort_by=SortBy.RATING, sort_dir=Direction.ASC
    )
    titles = [r.title for r in asc_response.recipes]
    assert titles == ["One Star", "Three Stars", "Five Stars", "Unrated"]


def test_list_recipes_sort_by_title(authed_api_client):
    """The API follows the shared locale-independent title sort contract."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    vectors = json.loads(
        (
            Path(__file__).parent.parent / "shared-test-vectors/recipe-title-sort.json"
        ).read_text()
    )
    created_ids = [
        recipes_api.create_recipe(
            CreateRecipeRequest(
                title=f"Placeholder {index}", instructions="x", ingredients=[]
            )
        ).id
        for index, _ in enumerate(vectors["recipes"])
    ]

    # Map vector IDs to generated recipe IDs in the same UUID order, then set
    # the real titles. This lets the shared fixture verify UUID tie-breaking
    # without exposing a test-only way to choose IDs in the create endpoint.
    actual_id_by_vector_id = dict(
        zip(
            sorted(recipe["id"] for recipe in vectors["recipes"]),
            sorted(created_ids),
        )
    )
    for recipe in vectors["recipes"]:
        recipes_api.update_recipe(
            id=actual_id_by_vector_id[recipe["id"]],
            update_recipe_request=UpdateRecipeRequest(
                expected_version_id=current_version_id(
                    recipes_api, actual_id_by_vector_id[recipe["id"]]
                ),
                title=recipe["title"],
            ),
        )

    asc_response = recipes_api.list_recipes(
        sort_by=SortBy.TITLE, sort_dir=Direction.ASC
    )
    assert [recipe.id for recipe in asc_response.recipes] == [
        actual_id_by_vector_id[vector_id] for vector_id in vectors["ascending"]
    ]

    paged_response = recipes_api.list_recipes(
        sort_by=SortBy.TITLE,
        sort_dir=Direction.ASC,
        limit=3,
        offset=2,
    )
    assert [recipe.id for recipe in paged_response.recipes] == [
        actual_id_by_vector_id[vector_id] for vector_id in vectors["ascending"][2:5]
    ]
    assert paged_response.pagination.total == len(vectors["recipes"])

    desc_response = recipes_api.list_recipes(
        sort_by=SortBy.TITLE, sort_dir=Direction.DESC
    )
    assert [recipe.id for recipe in desc_response.recipes] == [
        actual_id_by_vector_id[vector_id] for vector_id in vectors["descending"]
    ]


def test_list_recipes_sort_by_created_at(authed_api_client):
    """Test sorting recipes by creation time (distinct from updated_at)."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create three recipes in order
    ids = []
    for i in range(3):
        recipe = recipes_api.create_recipe(
            CreateRecipeRequest(title=f"Recipe {i}", instructions="x", ingredients=[])
        )
        ids.append(recipe.id)

    # Update the first recipe so its updated_at changes but created_at stays earliest
    recipes_api.update_recipe(
        str(ids[0]),
        UpdateRecipeRequest(
            expected_version_id=current_version_id(recipes_api, ids[0]),
            title="Recipe 0 Updated",
        ),
    )

    # Sort by created_at desc: most recently created first
    desc_response = recipes_api.list_recipes(
        sort_by=SortBy.CREATED_AT, sort_dir=Direction.DESC
    )
    result_ids = [r.id for r in desc_response.recipes]
    created_recipes = [recipes_api.get_recipe(str(recipe_id)) for recipe_id in ids]
    created_by_id = sorted(created_recipes, key=lambda recipe: str(recipe.id))
    expected = sorted(created_by_id, key=lambda recipe: recipe.created_at, reverse=True)
    assert result_ids == [recipe.id for recipe in expected]

    # Sort by updated_at desc: most recently updated first (Recipe 0 should be first)
    updated_response = recipes_api.list_recipes(
        sort_by=SortBy.UPDATED_AT, sort_dir=Direction.DESC
    )
    assert updated_response.recipes[0].id == ids[0]


def test_list_recipes_deterministic_sort(authed_api_client):
    """Test that sorting with ties produces deterministic ordering via id tiebreaker."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create recipes with the same rating
    for i in range(5):
        recipes_api.create_recipe(
            CreateRecipeRequest(
                title=f"Recipe {i}", instructions="x", ingredients=[], rating=3
            )
        )

    # Fetch multiple times and verify same order
    first_response = recipes_api.list_recipes(
        sort_by=SortBy.RATING, sort_dir=Direction.DESC
    )
    first_ids = [r.id for r in first_response.recipes]

    for _ in range(3):
        response = recipes_api.list_recipes(
            sort_by=SortBy.RATING, sort_dir=Direction.DESC
        )
        assert [r.id for r in response.recipes] == first_ids


def test_recipe_summary_includes_rating(authed_api_client):
    """Test that rating is included in the recipe summary response."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Rated Recipe", instructions="x", ingredients=[], rating=4
        )
    )
    recipes_api.create_recipe(
        CreateRecipeRequest(title="Unrated Recipe", instructions="x", ingredients=[])
    )

    response = recipes_api.list_recipes()
    by_title = {r.title: r for r in response.recipes}
    assert by_title["Rated Recipe"].rating == 4
    assert by_title["Unrated Recipe"].rating is None


def test_create_recipe_with_paprika_fields(authed_api_client):
    """Test creating a recipe with Paprika-compatible fields."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    request = CreateRecipeRequest(
        title="Paprika Test Recipe",
        instructions="Cook the thing.",
        ingredients=[make_ingredient(item="chicken", amount="1", unit="lb")],
        servings="4 servings",
        prep_time="15 mins",
        cook_time="30 mins",
        total_time="45 mins",
        rating=4,
        difficulty="Medium",
        nutritional_info="200 calories per serving",
        notes="Chef's tip: use fresh herbs.",
    )

    response = recipes_api.create_recipe(request)
    assert response.id is not None

    # Fetch the recipe and verify fields
    recipe = recipes_api.get_recipe(str(response.id))
    assert recipe.title == "Paprika Test Recipe"
    assert recipe.servings == "4 servings"
    assert recipe.prep_time == "15 mins"
    assert recipe.cook_time == "30 mins"
    assert recipe.total_time == "45 mins"
    assert recipe.rating == 4
    assert recipe.difficulty == "Medium"
    assert recipe.nutritional_info == "200 calories per serving"
    assert recipe.notes == "Chef's tip: use fresh herbs."


def test_update_recipe_paprika_fields(authed_api_client):
    """Test updating Paprika-compatible fields on a recipe."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create recipe without paprika fields
    create_response = recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Update Test",
            instructions="Original instructions",
            ingredients=[],
        )
    )

    # Update with paprika fields
    recipes_api.update_recipe(
        str(create_response.id),
        UpdateRecipeRequest(
            expected_version_id=current_version_id(recipes_api, create_response.id),
            servings="2 servings",
            rating=5,
            notes="Updated notes",
        ),
    )

    # Verify updates
    recipe = recipes_api.get_recipe(str(create_response.id))
    assert recipe.servings == "2 servings"
    assert recipe.rating == 5
    assert recipe.notes == "Updated notes"


def test_recipe_paprika_fields_optional(authed_api_client):
    """Test that Paprika fields are optional and default to None."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create minimal recipe
    response = recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Minimal Recipe",
            instructions="Just cook it.",
            ingredients=[],
        )
    )

    # Verify optional fields are None
    recipe = recipes_api.get_recipe(str(response.id))
    assert recipe.servings is None
    assert recipe.prep_time is None
    assert recipe.cook_time is None
    assert recipe.total_time is None
    assert recipe.rating is None
    assert recipe.difficulty is None
    assert recipe.nutritional_info is None
    assert recipe.notes is None


# Version tests


def test_recipe_has_version_info_on_create(authed_api_client):
    """Test that a newly created recipe has version info."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    response = recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Versioned Recipe",
            instructions="Do the thing",
            ingredients=[],
        )
    )

    recipe = recipes_api.get_recipe(str(response.id))

    # Should have version metadata
    assert recipe.version_id is not None
    assert recipe.version_source == "user"


def test_update_recipe_creates_new_version(authed_api_client):
    """Test that updating a recipe creates a new version."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create a recipe
    create_response = recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Original Title",
            instructions="Original instructions",
            ingredients=[],
        )
    )
    recipe_id = str(create_response.id)

    # Get original version info
    original_recipe = recipes_api.get_recipe(recipe_id)
    original_version_id = original_recipe.version_id

    # Update the recipe
    recipes_api.update_recipe(
        recipe_id,
        UpdateRecipeRequest(
            expected_version_id=original_version_id,
            title="Updated Title",
        ),
    )

    # Get updated recipe
    updated_recipe = recipes_api.get_recipe(recipe_id)

    # Version ID should be different
    assert updated_recipe.version_id != original_version_id
    assert updated_recipe.title == "Updated Title"
    assert updated_recipe.version_source == "user"


def test_list_versions(authed_api_client):
    """Test listing versions of a recipe."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create a recipe
    create_response = recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Version Test Recipe",
            instructions="Instructions",
            ingredients=[],
        )
    )
    recipe_id = str(create_response.id)

    # Update it twice
    recipes_api.update_recipe(
        recipe_id,
        UpdateRecipeRequest(
            expected_version_id=current_version_id(recipes_api, recipe_id),
            title="Version 2",
        ),
    )
    recipes_api.update_recipe(
        recipe_id,
        UpdateRecipeRequest(
            expected_version_id=current_version_id(recipes_api, recipe_id),
            title="Version 3",
        ),
    )

    # List versions
    versions = recipes_api.list_versions(recipe_id)

    # Should have 3 versions
    assert len(versions.versions) == 3

    # Most recent should be first (newest first)
    assert versions.versions[0].title == "Version 3"
    assert versions.versions[0].is_current is True
    assert versions.versions[1].title == "Version 2"
    assert versions.versions[1].is_current is False
    assert versions.versions[2].title == "Version Test Recipe"
    assert versions.versions[2].is_current is False

    # All should have version_source
    for v in versions.versions:
        assert v.version_source == "user"


def test_get_specific_version(authed_api_client):
    """Test getting a specific version by version_id."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create a recipe
    create_response = recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Original Title",
            instructions="Original instructions",
            ingredients=[make_ingredient(item="original ingredient")],
        )
    )
    recipe_id = str(create_response.id)

    # Get original version ID
    original_recipe = recipes_api.get_recipe(recipe_id)
    original_version_id = str(original_recipe.version_id)

    # Update the recipe
    recipes_api.update_recipe(
        recipe_id,
        UpdateRecipeRequest(
            expected_version_id=original_recipe.version_id,
            title="Updated Title",
            ingredients=[make_ingredient(item="new ingredient")],
        ),
    )

    # Get current version (default)
    current = recipes_api.get_recipe(recipe_id)
    assert current.title == "Updated Title"
    assert current.ingredients[0].item == "new ingredient"

    # Get original version by version_id
    original = recipes_api.get_recipe(recipe_id, version_id=original_version_id)
    assert original.title == "Original Title"
    assert original.ingredients[0].item == "original ingredient"


def test_list_versions_requires_auth(unauthed_api_client):
    """Test that listing versions requires authentication."""
    recipes_api = RecipesApi(unauthed_api_client)

    with pytest.raises(ApiException) as exc_info:
        recipes_api.list_versions("00000000-0000-0000-0000-000000000000")

    assert exc_info.value.status == 401


def test_list_versions_not_found(authed_api_client):
    """Test that listing versions of non-existent recipe returns 404."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    with pytest.raises(ApiException) as exc_info:
        recipes_api.list_versions("00000000-0000-0000-0000-000000000000")

    assert exc_info.value.status == 404


def test_get_version_not_found(authed_api_client):
    """Test that getting non-existent version returns 404."""
    client, user_id = authed_api_client
    recipes_api = RecipesApi(client)

    # Create a recipe
    create_response = recipes_api.create_recipe(
        CreateRecipeRequest(
            title="Test Recipe",
            instructions="Instructions",
            ingredients=[],
        )
    )
    recipe_id = str(create_response.id)

    # Try to get with a fake version ID
    with pytest.raises(ApiException) as exc_info:
        recipes_api.get_recipe(
            recipe_id, version_id="00000000-0000-0000-0000-000000000000"
        )

    assert exc_info.value.status == 404


def test_cannot_access_other_users_versions(
    authed_api_client, second_authed_api_client
):
    """Test that users cannot access versions of other users' recipes."""
    client1, user1_id = authed_api_client
    client2, user2_id = second_authed_api_client
    recipes_api1 = RecipesApi(client1)
    recipes_api2 = RecipesApi(client2)

    # User 1 creates a recipe
    create_response = recipes_api1.create_recipe(
        CreateRecipeRequest(
            title="User 1 Recipe",
            instructions="Instructions",
            ingredients=[],
        )
    )
    recipe_id = str(create_response.id)

    # User 2 should not be able to list versions
    with pytest.raises(ApiException) as exc_info:
        recipes_api2.list_versions(recipe_id)
    assert exc_info.value.status == 404
