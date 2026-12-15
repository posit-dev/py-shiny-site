from pathlib import Path

from playwright.sync_api import Page, expect

from conftest import create_example_fixture
from shiny.playwright import controller
from shiny.run import ShinyAppProc

HERE = Path(__file__).parent

core_app = create_example_fixture(HERE / "app-core.py")
express_app = create_example_fixture(HERE / "app-express.py")
input_core_app = create_example_fixture(HERE / "app-variation-map-as-input-core.py")
input_express_app = create_example_fixture(
    HERE / "app-variation-map-as-input-express.py"
)


def _check_map_ipyleaflet_interaction(page: Page, app: ShinyAppProc) -> None:
    page.goto(app.url)

    m = page.locator("#map")
    expect(m).to_be_visible()


def test_map_ipyleaflet_core_interaction(page: Page, core_app: ShinyAppProc) -> None:
    _check_map_ipyleaflet_interaction(page, core_app)


def test_map_ipyleaflet_express_interaction(page: Page, express_app: ShinyAppProc) -> None:
    _check_map_ipyleaflet_interaction(page, express_app)


def _check_map_as_input(page: Page, app: ShinyAppProc) -> None:
    page.goto(app.url)

    tiles = page.locator("#map .leaflet-container")
    expect(tiles).to_be_visible()

    expect(page.locator("#view")).to_contain_text("Zoom: 4")
    click_info = controller.OutputCode(page, "click_info")
    click_info.expect_value("Click the map to see its coordinates.")

    page.locator("#map .leaflet-control-zoom-in").click()
    expect(page.locator("#view")).to_contain_text("Zoom: 5")

    box = tiles.bounding_box()
    assert box is not None
    page.mouse.click(box["x"] + box["width"] / 2, box["y"] + box["height"] / 2)
    expect(page.locator("#click_info")).to_contain_text("Latitude")


def test_map_as_input_core(page: Page, input_core_app: ShinyAppProc) -> None:
    _check_map_as_input(page, input_core_app)


def test_map_as_input_express(page: Page, input_express_app: ShinyAppProc) -> None:
    _check_map_as_input(page, input_express_app)
