"""
Tests for the recipe-view scale control: scaling ingredient amounts and
the Serves: line, plus the integration with the Add to Shopping List flow.
"""

import uuid
from typing import List

import pytest
from playwright.sync_api import Page, expect

from ramekin_client import ApiClient, Configuration
from ramekin_client.api import AuthApi, RecipesApi, SyncApi
from ramekin_client.models import (
    SyncShoppingListRequest,
    CreateRecipeRequest,
    Ingredient,
    Measurement,
    SignupRequest,
    UpdateRecipeRequest,
)


# Each ingredient covers one representative amount shape. Order matters because
# the test asserts on the rendered list by index.
SCALE_TEST_INGREDIENTS: List[Ingredient] = [
    Ingredient(item="flour", measurements=[Measurement(amount="2", unit="cups")]),
    Ingredient(item="sugar", measurements=[Measurement(amount="1/2", unit="cup")]),
    Ingredient(
        item="butter", measurements=[Measurement(amount="1 1/2", unit="sticks")]
    ),
    Ingredient(item="milk", measurements=[Measurement(amount="2.5", unit="cups")]),
    Ingredient(item="eggs", measurements=[Measurement(amount="3", unit=None)]),
    Ingredient(item="salt", measurements=[Measurement(amount="to taste", unit=None)]),
    # Counted in pods, which the catalog's estimated weights never cover, so
    # past the trace limit it stays uncounted.
    Ingredient(item="cardamom", measurements=[Measurement(amount="6-8", unit="pods")]),
]

# Every line is known: flour (910 kcal), sugar (387), milk (372.1), 1 1/2
# sticks of butter (169.5 g, 1215.3), 3 large eggs (150 g, 214.5), and salt to
# taste and a few cardamom pods (negligible) sum to 3098.9 kcal, 774.7 per serving
# of 4. At 2x, 12-16 pods are past the trace limit, so they become
# uncounted and the figures become lower bounds.
SCALE_TEST_HEADLINE_1X = "~770 kcal per serving"
SCALE_TEST_TOTAL_1X = "~3,100 kcal for the whole recipe"
SCALE_TEST_HEADLINE_2X = "At least ~770 kcal per serving"
SCALE_TEST_TOTAL_2X = "At least ~6,190 kcal for the whole recipe"


def _estimate_json(headline: str, resolving: bool = False) -> dict:
    """A stubbed estimate response."""
    return {
        "status": "complete",
        "headline": headline,
        "not_counted": [],
        "lines": [],
        "resolving": resolving,
    }


def _sign_up(api_url: str) -> tuple[str, str, str]:
    """Sign up a fresh user and return (username, password, token)."""
    username = f"scale_{uuid.uuid4().hex[:8]}"
    password = "testpass123"
    config = Configuration(host=api_url)
    with ApiClient(config) as client:
        auth_api = AuthApi(client)
        signup = auth_api.signup(SignupRequest(username=username, password=password))
    return username, password, signup.token


def _authed_client(api_url: str, token: str) -> ApiClient:
    config = Configuration(host=api_url)
    config.access_token = token
    return ApiClient(config)


@pytest.fixture
def scale_recipe(api_url: str, ui_url: str, page: Page):
    """Create a user with a known scale-test recipe and log the page in.

    Yields (recipe_id, token) so tests can hit the API directly.
    """
    username, password, token = _sign_up(api_url)
    with _authed_client(api_url, token) as client:
        recipes_api = RecipesApi(client)
        recipe = recipes_api.create_recipe(
            CreateRecipeRequest(
                title="Scale Test Recipe",
                instructions="Mix and bake.",
                ingredients=SCALE_TEST_INGREDIENTS,
                servings="4",
            )
        )

    page.goto(ui_url)
    page.wait_for_selector("input[type='text']")
    page.fill("input[type='text']", username)
    page.fill("input[type='password']", password)
    page.click("button[type='submit']")
    page.wait_for_selector(".recipe-card")

    page.goto(f"{ui_url.rstrip('/')}/recipes/{recipe.id}")
    page.wait_for_selector(".ingredients-list")

    yield recipe.id, token


def _amount_texts(page: Page) -> List[str]:
    """Return the visible primary-amount text for each rendered ingredient row."""
    return page.locator(".ingredients-list li .amount").all_text_contents()


def _alternative_texts(page: Page) -> List[str]:
    """Return the parenthesized alternatives for each ingredient row that has them."""
    return [
        text.strip()
        for text in page.locator(
            ".ingredients-list li .alt-measurement"
        ).all_text_contents()
    ]


def test_calorie_estimates_follow_recipe_and_scale(
    scale_recipe, page: Page, api_url: str
):
    recipe_id, token = scale_recipe
    section = page.get_by_role("region", name="Estimated calories", exact=True)
    expect(section).to_contain_text(SCALE_TEST_TOTAL_1X)
    with _authed_client(api_url, token) as client:
        api = RecipesApi(client)
        original = api.get_recipe(recipe_id)
        api.update_recipe(
            recipe_id,
            UpdateRecipeRequest(
                expected_version_id=original.version_id,
                ingredients=[
                    Ingredient(
                        item="granulated sugar",
                        measurements=[Measurement(amount="100–200", unit="g")],
                    ),
                    # The mock model answers "unknown" for it, so it stays
                    # uncounted even after the estimate queues it.
                    Ingredient(
                        item="unknowable yogurt",
                        measurements=[Measurement(amount="100", unit="g")],
                    ),
                ],
                nutritional_info="Imported nutrition: 123 calories",
                servings="Servings: 4",
            ),
        )
    page.reload()
    # One uncounted ingredient: the figures are lower bounds, and the reason is
    # behind the breakdown disclosure.
    expect(section).to_contain_text("At least ~96 kcal per serving")
    expect(section).to_contain_text("At least ~380 kcal for the whole recipe")
    expect(section).to_contain_text("Not counted: unknowable yogurt")
    breakdown_line = section.locator(
        ".calorie-breakdown li", has_text="unknowable yogurt"
    )
    expect(breakdown_line).to_be_hidden()
    section.get_by_text("How is this calculated?").click()
    expect(breakdown_line).to_contain_text("Not recognized")
    sugar_line = section.locator(".calorie-breakdown li", has_text="granulated sugar")
    expect(sugar_line).to_contain_text("100–200 g granulated sugar")
    expect(sugar_line).to_contain_text("~380–780 kcal")
    expect(page.get_by_text("Imported nutrition: 123 calories")).to_be_visible()
    page.locator(".scale-preset", has_text="2×").click()
    expect(section).to_contain_text("At least ~770 kcal for the whole recipe")
    expect(page.locator(".ingredients-list")).to_contain_text("200–400")
    expect(sugar_line).to_contain_text("200–400 g granulated sugar")
    expect(page.locator(".recipe-metadata")).to_contain_text("Servings: 8")
    expect(section).to_contain_text("At least ~96 kcal per serving")

    # Switching to the earlier version must not retain the current estimate.
    page.goto(f"{page.url.split('?')[0]}?version_id={original.version_id}")
    expect(section).to_contain_text(SCALE_TEST_HEADLINE_1X)
    expect(section).to_contain_text(SCALE_TEST_TOTAL_1X)
    expect(section).not_to_contain_text("Not counted")

    with _authed_client(api_url, token) as client:
        api = RecipesApi(client)
        current = api.get_recipe(recipe_id)
        api.update_recipe(
            recipe_id,
            UpdateRecipeRequest(
                expected_version_id=current.version_id,
                ingredients=[
                    Ingredient(
                        item="granulated sugar",
                        measurements=[Measurement(amount="100", unit="g")],
                    )
                ],
            ),
        )
    page.goto(page.url.split("?")[0])
    expect(section).to_contain_text("~97 kcal per serving")
    expect(section).to_contain_text("~390 kcal for the whole recipe")
    expect(section).not_to_contain_text("At least")


def test_calorie_request_failure_clears_previous_result(scale_recipe, page: Page):
    section = page.get_by_role("region", name="Estimated calories", exact=True)
    expect(section).to_contain_text(SCALE_TEST_TOTAL_1X)
    page.route("**/api/recipes/estimate-calories", lambda route: route.abort())
    page.locator(".scale-preset", has_text="2×").click()
    expect(section.get_by_role("alert")).to_contain_text("Could not estimate calories")
    expect(section).not_to_contain_text("kcal")


def test_excessive_scale_is_rejected_before_requesting_calories(
    scale_recipe, page: Page
):
    with page.expect_request("**/api/recipes/estimate-calories") as requested:
        page.goto(f"{page.url.split('?')[0]}?scale=1000001")
    assert requested.value.post_data_json["scale"] == 1
    expect(page.locator(".scale-preset", has_text="1×")).to_have_class(
        "scale-preset active"
    )
    section = page.get_by_role("region", name="Estimated calories", exact=True)
    expect(section).to_contain_text(SCALE_TEST_TOTAL_1X)
    expect(section.get_by_role("alert")).not_to_be_visible()
    page.locator(".scale-preset", has_text="2×").click()
    page.locator(".scale-custom-input").fill("1000001")
    page.locator(".scale-custom-input").press("Enter")
    expect(page.locator(".scale-preset", has_text="2×")).to_have_class(
        "scale-preset active"
    )
    expect(section).to_contain_text(SCALE_TEST_HEADLINE_2X)
    expect(section).to_contain_text(SCALE_TEST_TOTAL_2X)
    expect(section).to_contain_text("Not counted: cardamom")
    expect(section.get_by_role("alert")).not_to_be_visible()


def test_estimate_refreshes_quietly_while_names_resolve(scale_recipe, page: Page):
    responses = [
        _estimate_json("Waiting on names", resolving=True),
        _estimate_json("Still waiting", resolving=True),
        _estimate_json("All names recognized"),
    ]
    served = []

    def handle(route):
        served.append(route.request.post_data_json)
        route.fulfill(json=responses[min(len(served), len(responses)) - 1])

    page.route("**/api/recipes/estimate-calories", handle)
    page.reload()
    section = page.get_by_role("region", name="Estimated calories", exact=True)
    expect(section).to_contain_text("Waiting on names")
    # Polls keep the current estimate on screen rather than a spinner.
    expect(section.get_by_role("status")).not_to_be_visible()
    expect(section).to_contain_text("All names recognized", timeout=10000)
    page.wait_for_timeout(2500)
    assert len(served) == 3, "polling stops once no names are resolving"
    assert all(request == served[0] for request in served)


def test_unchanged_poll_results_keep_polling(scale_recipe, page: Page):
    # A poll that returns the same estimate isn't re-rendered, but polling must
    # still continue until the names are recognized.
    responses = [
        _estimate_json("Waiting on names", resolving=True),
        _estimate_json("Waiting on names", resolving=True),
        _estimate_json("Waiting on names", resolving=True),
        _estimate_json("All names recognized"),
    ]
    served = []

    def handle(route):
        served.append(route.request.post_data_json)
        route.fulfill(json=responses[min(len(served), len(responses)) - 1])

    page.route("**/api/recipes/estimate-calories", handle)
    page.reload()
    section = page.get_by_role("region", name="Estimated calories", exact=True)
    expect(section).to_contain_text("Waiting on names")
    expect(section).to_contain_text("All names recognized", timeout=15000)
    page.wait_for_timeout(2500)
    assert len(served) == 4, "polling stops once no names are resolving"


def test_late_calorie_response_does_not_replace_new_scale(scale_recipe, page: Page):
    pending = []

    def handle(route):
        if route.request.post_data_json["scale"] == 1:
            pending.append(route)
        else:
            route.fulfill(json=_estimate_json("New estimate"))

    page.route("**/api/recipes/estimate-calories", handle)
    page.reload()
    section = page.get_by_role("region", name="Estimated calories", exact=True)
    expect(section.get_by_role("status")).to_contain_text("Calculating")
    page.locator(".scale-preset", has_text="2×").click()
    expect(section).to_contain_text("New estimate")
    assert len(pending) == 1
    pending[0].fulfill(json=_estimate_json("Old estimate"))
    # The request event provides a synchronization point for the late response.
    page.wait_for_load_state("networkidle")
    expect(section).to_contain_text("New estimate")
    expect(section).not_to_contain_text("Old estimate")


def test_recipe_loads_with_original_amounts(scale_recipe, page: Page):
    _recipe_id, _token = scale_recipe
    amounts = _amount_texts(page)
    assert "2" in amounts
    # Sugar leads with its derived grams; the stored 1/2 cup follows.
    assert "~100" in amounts
    assert "(1/2 cup)" in _alternative_texts(page)
    assert "1 1/2" in amounts
    assert "2.5" in amounts
    assert "3" in amounts
    expect(page.locator(".recipe-metadata")).to_contain_text("Serves:")
    expect(page.locator(".recipe-metadata")).to_contain_text("4")


def test_clicking_preset_updates_url_and_active_state(scale_recipe, page: Page):
    _recipe_id, _token = scale_recipe
    assert "scale=" not in page.url
    one_x = page.locator(".scale-preset", has_text="1×")
    expect(one_x).to_have_class("scale-preset active")

    page.locator(".scale-preset", has_text="2×").click()
    page.wait_for_url(lambda url: "scale=2" in url)
    expect(page.locator(".scale-preset", has_text="2×")).to_have_class(
        "scale-preset active"
    )
    expect(one_x).not_to_have_class("scale-preset active")

    one_x.click()
    page.wait_for_url(lambda url: "scale=" not in url)
    expect(one_x).to_have_class("scale-preset active")


def test_custom_input_overrides_presets(scale_recipe, page: Page):
    _recipe_id, _token = scale_recipe
    custom = page.locator(".scale-custom-input")
    custom.fill("1.5")
    custom.press("Enter")
    page.wait_for_url(lambda url: "scale=1.5" in url)
    for preset_label in ["¼×", "½×", "1×", "2×", "3×"]:
        expect(page.locator(".scale-preset", has_text=preset_label)).not_to_have_class(
            "scale-preset active"
        )


def test_invalid_custom_scale_explains_itself(scale_recipe, page: Page):
    _recipe_id, _token = scale_recipe
    custom = page.locator(".scale-custom-input")
    error = page.locator("#scale-custom-error")
    custom.fill("0")
    custom.press("Enter")
    expect(error).to_be_visible()
    expect(error).to_have_attribute("role", "alert")
    expect(custom).to_have_attribute("aria-invalid", "true")
    assert "scale=" not in page.url

    custom.fill("2")
    expect(error).to_have_count(0)


def test_scale_2x_doubles_amounts(scale_recipe, page: Page):
    _recipe_id, _token = scale_recipe
    page.locator(".scale-preset", has_text="2×").click()
    page.wait_for_url(lambda url: "scale=2" in url)

    amounts = _amount_texts(page)
    # 2 → 4, 1/2 → 1 (~100 g → ~200 g), 1 1/2 → 3, 2.5 → 5, 3 → 6
    assert "4" in amounts
    assert "~200" in amounts
    assert "(1 cup)" in _alternative_texts(page)
    assert "3" in amounts
    assert "5" in amounts
    assert "6" in amounts
    # Unparseable amounts pass through unchanged.
    page_text = page.locator(".ingredients-list").inner_text()
    assert "to taste" in page_text
    assert "12-16" in page_text
    # Serves: 4 → 8
    expect(page.locator(".recipe-metadata")).to_contain_text("8")
    # Badge is shown (one near Ingredients heading, one near Serves: line).
    assert page.locator(".scale-badge").count() == 2
    expect(page.locator(".scale-badge").first).to_contain_text("scaled 2×")


def test_scale_half_halves_amounts(scale_recipe, page: Page):
    _recipe_id, _token = scale_recipe
    page.locator(".scale-preset", has_text="½×").click()
    page.wait_for_url(lambda url: "scale=0.5" in url)

    amounts = _amount_texts(page)
    # 2 → 1, 1/2 → 1/4 (~100 g → ~50 g), 1 1/2 → 0.75, 2.5 → 1.25, 3 → 1.5
    assert "1" in amounts
    assert "~50" in amounts
    assert "(1/4 cup)" in _alternative_texts(page)
    assert "0.75" in amounts
    assert "1.25" in amounts
    assert "1.5" in amounts


def test_clicking_1x_clears_badge(scale_recipe, page: Page):
    _recipe_id, _token = scale_recipe
    page.locator(".scale-preset", has_text="2×").click()
    page.wait_for_url(lambda url: "scale=2" in url)
    assert page.locator(".scale-badge").count() == 2

    page.locator(".scale-preset", has_text="1×").click()
    page.wait_for_url(lambda url: "scale=" not in url)
    expect(page.locator(".scale-badge")).to_have_count(0)


def test_shopping_list_uses_scaled_amounts(scale_recipe, api_url, page: Page):
    _recipe_id, token = scale_recipe

    page.locator(".scale-preset", has_text="2×").click()
    page.wait_for_url(lambda url: "scale=2" in url)
    page.get_by_role("button", name="Add to Shopping List").click()
    page.wait_for_selector(".add-shopping-modal")

    modal_text = page.locator(".add-shopping-modal").inner_text()
    assert "4 cups flour" in modal_text  # 2 → 4
    assert "1 cup sugar" in modal_text  # 1/2 → 1

    page.locator(".modal-actions button.btn-primary").click()
    page.wait_for_selector(".add-shopping-success")

    config = Configuration(host=api_url)
    config.access_token = token
    with ApiClient(config) as client:
        items = SyncApi(client).sync_shopping_list(SyncShoppingListRequest()).changes

    by_item = {it.item: it.amount for it in items}
    assert by_item["flour"] == "4 cups"
    assert by_item["sugar"] == "1 cup"
    assert by_item["butter"] == "3 sticks"
    assert by_item["milk"] == "5 cups"
    assert by_item["eggs"] == "6"
    assert by_item["salt"] == "to taste"
    assert by_item["cardamom"] == "12-16 pods"


def test_cancel_and_back_preserve_scale(scale_recipe, page: Page):
    page.locator(".scale-preset", has_text="2×").click()
    scaled = page.url
    page.locator(".recipe-more-actions summary").click()
    page.get_by_role("link", name="Edit", exact=True).click()
    page.get_by_role("button", name="Cancel", exact=True).click()
    expect(page).to_have_url(scaled)
    expect(page.locator(".scale-preset.active")).to_have_text("2×")
    page.locator(".back-link").click()
    expect(page.locator(".cookbook-page")).to_be_visible()


def test_cooking_view_preserves_checkmarks_and_scale(scale_recipe, page: Page):
    page.set_viewport_size({"width": 320, "height": 600})
    page.locator(".scale-preset", has_text="2×").click()
    cook = page.get_by_role("button", name="Cook", exact=True)
    cook.click()
    dialog = page.get_by_role("dialog")
    flour = dialog.get_by_role("checkbox", name="4 cups flour")
    flour.check()
    dialog.get_by_role("button", name="Steps").click()
    expect(dialog.locator("[aria-current=step]")).to_contain_text("Mix and bake.")
    dialog.get_by_role("button", name="Close").click()
    page.reload()
    cook.click()
    dialog.get_by_role("button", name="Ingredients").click()
    expect(flour).to_be_checked()
    dialog.get_by_role("button", name="Reset").click()
    expect(flour).not_to_be_checked()
    expect(dialog.get_by_role("button", name="Close")).to_be_in_viewport()


def test_cook_restores_checks_without_steps(scale_recipe, page: Page):
    recipe_id, _token = scale_recipe

    # The editor requires instructions, so simulate an imported recipe.
    def without_steps(route):
        response = route.fetch()
        route.fulfill(
            response=response, json={**response.json(), "instructions": "  \n "}
        )

    page.route(f"**/api/recipes/{recipe_id}", without_steps)
    page.reload()
    cook = page.get_by_role("button", name="Cook", exact=True)
    cook.click()
    dialog = page.get_by_role("dialog")
    ingredient = dialog.get_by_role("checkbox").first
    ingredient.check()
    dialog.get_by_role("button", name="Steps").click()
    expect(dialog.get_by_text("No instructions saved.")).to_be_visible()
    dialog.get_by_role("button", name="Close").click()
    cook.click()
    dialog.get_by_role("button", name="Ingredients").click()
    expect(ingredient).to_be_checked()


def test_recipe_batch_undo(scale_recipe, page: Page, ui_url):
    page.get_by_role("button", name="Add to Shopping List").click()
    page.locator(".modal-actions button.btn-primary").click()
    page.get_by_role("button", name="Undo").click()
    expect(page.locator(".shopping-undo-toast")).not_to_be_visible()
    page.goto(f"{ui_url}/shopping-list")
    expect(page.get_by_text("Your shopping list is empty.")).to_be_visible()


def test_recipe_section_jumps(scale_recipe, page: Page):
    page.set_viewport_size({"width": 390, "height": 600})
    length = page.evaluate("history.length")
    page.get_by_role("button", name="Steps ↓").click()
    expect(page.locator("#recipe-steps")).to_be_focused()
    page.get_by_role("button", name="Ingredients ↑").click()
    expect(page.locator("#recipe-ingredients")).to_be_focused()
    assert page.evaluate("history.length") == length


def test_saving_edits_returns_to_scaled_recipe(scale_recipe, page: Page):
    page.locator(".scale-preset", has_text="2×").click()
    page.wait_for_url(lambda url: "scale=2" in url)
    scaled = page.url
    page.locator(".recipe-more-actions summary").click()
    page.get_by_role("link", name="Edit", exact=True).click()
    page.locator("#title").fill("Revised recipe")
    page.get_by_role("button", name="Save Changes").click()
    expect(page).to_have_url(scaled)
    expect(page.locator(".view-recipe-page h2")).to_have_text("Revised recipe")
    page.get_by_role("button", name="Add to Shopping List").click()
    expect(page.locator(".add-shopping-modal")).to_contain_text("4 cups flour")
    page.keyboard.press("Escape")
    page.go_back()
    expect(page.locator(".cookbook-page")).to_be_visible()


def test_cook_keeps_screen_awake_only_while_open(scale_recipe, page: Page):
    page.evaluate("""() => {
        window.wakeEvents = [];
        Object.defineProperty(navigator, "wakeLock", {value: {
            request: async type => {
                wakeEvents.push(type);
                const lock = new EventTarget();
                lock.release = async () => {
                    wakeEvents.push("release");
                    lock.dispatchEvent(new Event("release"));
                };
                return lock;
            }
        }});
    }""")
    page.get_by_role("button", name="Cook", exact=True).click()
    expect(page.locator(".cook-status")).to_contain_text("Screen stays on")
    page.keyboard.press("Escape")
    expect(page.get_by_role("dialog")).not_to_be_visible()
    assert page.evaluate("wakeEvents") == ["screen", "release"]
