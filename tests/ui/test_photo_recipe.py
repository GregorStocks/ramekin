"""Cookbook pages can be uploaded in order and imported from New Recipe."""

import uuid
from pathlib import Path

from playwright.sync_api import expect


PAGE = Path(__file__).parents[2] / "cli" / "src" / "seed_images" / "bread.png"


def test_cookbook_photo_creates_recipe(logged_in_page, ui_url):
    page = logged_in_page
    page.goto(f"{ui_url}/recipes/new")
    with page.expect_file_chooser() as chooser:
        page.get_by_role("button", name="Choose photos").click()
    chooser.value.set_files(PAGE)
    page.get_by_role("button", name="Import photos").click()
    page.get_by_role("button", name="View Recipe →").click(timeout=30000)
    expect(page.get_by_role("heading", name="Photo Imported Recipe")).to_be_visible(
        timeout=30000
    )


def test_photo_import_keeps_uploaded_pages_on_retry(logged_in_page, ui_url):
    page = logged_in_page
    page.goto(f"{ui_url}/recipes/new")
    uploaded = []
    imported = []
    job_id = str(uuid.uuid4())

    def upload(route):
        photo_id = str(uuid.uuid4())
        uploaded.append(photo_id)
        route.fulfill(status=200, json={"id": photo_id})

    def start_import(route):
        imported.append(route.request.post_data_json["photo_ids"])
        if len(imported) == 1:
            route.fulfill(status=503, json={"error": "Try the import again."})
        else:
            route.fulfill(status=200, json={"job_id": job_id})

    page.route("**/api/photos", upload)
    page.route("**/api/import/photos", start_import)
    # Keep the destination independent of AI execution; API integration
    # coverage for extraction lives in test_photo_import.py.
    page.route("**/api/scrape/*", lambda route: route.abort())
    page.get_by_label("Import from photos", exact=True).set_input_files(
        [
            {
                "name": "page-1.png",
                "mimeType": "image/png",
                "buffer": PAGE.read_bytes(),
            },
            {
                "name": "page-2.png",
                "mimeType": "image/png",
                "buffer": PAGE.read_bytes(),
            },
        ]
    )
    button = page.get_by_role("button", name="Import photos", exact=True)
    button.click()
    expect(page.get_by_role("alert")).to_have_text("Try the import again.")
    expect(page.get_by_alt_text("page-1.png", exact=True)).to_be_visible()
    button.click()
    expect(page).to_have_url(f"{ui_url}/scrape/{job_id}")
    assert len(uploaded) == 2, "Retry should reuse photos already uploaded"
    assert imported == [uploaded, uploaded], "Preserve cookbook page order"


def test_scan_cookbook_uses_rear_camera_and_can_append_pages(logged_in_page, ui_url):
    page = logged_in_page
    page.goto(f"{ui_url}/recipes/new")
    for n in (1, 2):
        with page.expect_file_chooser() as chooser:
            page.get_by_role("button", name="Scan cookbook").click()
        assert chooser.value.element.get_attribute("capture") == "environment"
        chooser.value.set_files(PAGE)
        expect(page.locator(".photo-import-pages img")).to_have_count(n)
    page.get_by_role("button", name="Remove page 1").click()
    expect(page.locator(".photo-import-pages img")).to_have_count(1)
