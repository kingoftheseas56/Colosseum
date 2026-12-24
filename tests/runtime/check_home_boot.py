"""Boot a fresh profile and assert the Home viewport, widgets and World Map are rendered."""
from home_common import home_ready

MODE = "offscreen"
DOMAINS = ("page-home",)


def check(app):
    snapshot = home_ready(app)
    elements = {item["objectName"]: item for item in snapshot["elements"]}
    for name in ("homePageFlickable", "homeWidgetCarousel", "homeWorldMap", "homeUniverses"):
        item = elements[name]
        assert item["width"] > 0 and item["height"] > 0, item
    state = app.ask("get-state")
    assert any(w["visible"] and w["width"] > 0 and w["height"] > 0 for w in state["windows"]), state
    print("Home visible; named viewport, widgets, World Map and Universes have positive geometry")
