"""Reproduce ambiguous names and a TapHandler over another control."""
from pathlib import Path
from lanista_live import LanistaPlayback, LanistaError


def run():
    scene = Path(__file__).with_name("lanista_targeting.qml").resolve()
    with LanistaPlayback(media_root=scene.parent, qml=scene) as app:
        def refused(target, code, command="ui-click", **payload):
            try:
                app._call(command, target=target, **payload)
            except LanistaError as error:
                assert error.code == code, error
            else:
                raise AssertionError(target)

        def observe(value):
            assert app._call("ui-wait-for", object="result", prop="text", value=value, timeout_ms=2000)["matched"]

        refused("duplicate", "AMBIGUOUS_TARGET")
        refused("under", "TARGET_OBSTRUCTED")
        refused("under", "TARGET_OBSTRUCTED", button="right")
        refused("cover", "BAD_BUTTON", button="other")
        refused("duplicate", "AMBIGUOUS_TARGET", "ui-hover")
        refused("under", "TARGET_OBSTRUCTED", "ui-hover")
        refused("cover", "BAD_BUTTON", "ui-hover", button="left")
        assert app._call("ui-hover", target="cover")["movedTo"] == "cover"
        assert app._call("ui-wait-for", object="hoverState", prop="text", value="inside", timeout_ms=2000)["matched"]
        observe("idle")
        app._call("ui-click", target="cover", button="right")
        observe("context")
        app._call("ui-click", target="under", button="middle")
        observe("middle")
        app._call("ui-click", target="cover")
        observe("cover")
        choices = [item["handle"] for item in app._call("ui-snapshot")["elements"]
                   if item["objectName"] == "duplicate"]
        assert len(choices) == 2
        app._call("ui-hover", target=choices[1])
        assert app._call("ui-wait-for", object="hoverState", prop="text", value="outside", timeout_ms=2000)["matched"]
        observe("cover")
        app._call("ui-click", target=choices[1])
        observe("picked")
        app._call("ui-snapshot")
        refused(choices[1], "NO_SUCH_ITEM")
    print("PASS ambiguity, coverage, handles and stale references")


if __name__ == "__main__":
    run()
