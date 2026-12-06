"""Drive the real Home Flickable and observe its content position change."""
from home_common import home_ready

MODE = "offscreen"
DOMAINS = ("page-home",)


def check(app):
    home_ready(app)
    target = "homePageFlickable"

    def position():
        return app.ask("qml-get", {"object": target, "props": ["contentY", "contentHeight", "height"]})["props"]

    before = position()
    assert before["contentHeight"] > before["height"], before
    app.scroll(target, dy=-720, xFraction=0.9, yFraction=0.8)
    after = app.wait_until(lambda: (p if (p := position())["contentY"] > before["contentY"] + 1 else None),
                           timeout=10, description="Home scroll position to increase")
    print(f"Home contentY: {before['contentY']} -> {after['contentY']}")
