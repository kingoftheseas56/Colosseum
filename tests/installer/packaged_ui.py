"""Named interactions shared by the smoke tests for installed desktop packages."""

import time
import sys
import subprocess


def query(call, name):
    try:
        return call('ui-query', {'object': name})
    except RuntimeError as error:
        if 'NO_SUCH_ITEM' not in str(error):
            raise
        return {}


def wait_for(call, name, predicate, timeout=60):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        state = query(call, name)
        if predicate(state):
            return state
        time.sleep(0.25)
    raise RuntimeError(f'Timed out waiting for {name}: {state}')


def ready_to_click(state):
    return state.get('visible') is True and state.get('enabled') is True


def continue_local(call):
    native_attempted = False
    choices = ('accountSignInContinueLocal', 'accountWelcomeContinueLocal')
    deadline = time.monotonic() + 60
    while time.monotonic() < deadline:
        if not query(call, 'accountHost').get('visible'):
            return
        for name in choices:
            state = query(call, name)
            if ready_to_click(state):
                try:
                    call('ui-click', {'target': name})
                except RuntimeError as error:
                    if 'TARGET_OBSTRUCTED' not in str(error):
                        raise
                    region = query(call, 'accountPageFrameScrollRegion').get('rect', {})
                    if region and state.get('rect'):
                        y = state['rect']['y'] + state['rect']['height'] / 2
                        if y >= region['y'] + region['height'] or y < region['y']:
                            call('ui-scroll', {'target': 'accountPageFrameScrollRegion',
                                               'dy': -240 if y > region['y'] else 240})
                        elif sys.platform == 'linux' and not native_attempted:
                            # Check through X11 delivery as well as the named-item hit test.
                            # smoke tests run on a dedicated Xvfb display with one app.
                            window = subprocess.check_output(['xdotool', 'getwindowfocus'], text=True).strip()
                            title = subprocess.check_output(['xdotool', 'getwindowname', window], text=True).strip()
                            if 'colosseum' in title.lower():
                                rect = state['rect']
                                x = round(rect['x'] + rect['width'] / 2)
                                subprocess.run(['xdotool', 'mousemove', '--window', window,
                                                str(x), str(round(y)), 'click', '1'], check=True)
                                native_attempted = True
                                print('Sent X11 click to local-mode control', name, title, flush=True)
                    if not native_attempted:
                        print('Waiting for local-mode button:', name, state.get('rect'), region, flush=True)
                    continue
                wait_for(call, 'accountHost', lambda state: not state.get('visible'))
                return
        time.sleep(0.25)
    route = call('qml-get', {'object': 'accountOnboardingSurface', 'props': ['routeName']})
    raise RuntimeError(f'The onboarding screen did not offer local mode: {route["props"]}')


def open_vinyl(call):
    continue_local(call)
    wait_for(call, 'modePill_Vinyl', ready_to_click)
    call('ui-click', {'target': 'modePill_Vinyl'})
    wait_for(call, 'vinylRuntime', ready_to_click, timeout=90)
    return call('qml-get', {'object': 'vinylRuntime', 'props': ['page', 'activeTab']})['props']
