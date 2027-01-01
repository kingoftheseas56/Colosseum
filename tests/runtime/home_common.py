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
            # Offscreen Qt can report an active window with no active focus
            # chain. Restore the isolated test window before sending keys.
            if not app.desktop:
                app.ask("window-set-state", {"state": "minimized"})
                app.ask("window-set-state", {"state": "normal"})
            app.ask("ui-text-input", {"target": target, "text": ""})
            app.wait_for(target, "activeFocus", True)
            app.ask("ui-keypress", {"key": "Enter"})
            break
    app.wait_for("accountHost", "visible", False, timeout=30)
    app.wait_for("homePageFlickable", "visible", True)
    app.wait_for("homeWidgetCarousel", "visible", True)
    return app.snapshot()
