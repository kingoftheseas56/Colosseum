"""Fresh-profile onboarding and Home readiness shared by the two smoke checks."""
from harness.runtime import LanistaError


def home_ready(app):
    app.wait_for("bootSplash", "visible", False, timeout=60)
    # A fresh profile can expose either local continuation route.
    for target in ("accountWelcomeContinueLocal", "accountSignInContinueLocal"):
        try:
            visible = app.ask("qml-get", {"object": target, "props": ["visible"]})
        except LanistaError as exc:
            if exc.code != "NO_SUCH_ITEM":
                raise
            continue
        if visible["props"]["visible"]:
            app.click(target)
    app.wait_for("accountHost", "visible", False, timeout=30)
    app.wait_for("homePageFlickable", "visible", True)
    app.wait_for("homeWidgetCarousel", "visible", True)
    return app.snapshot()
