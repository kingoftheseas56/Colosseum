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


def click_windows(call, x, y):
    """Keep native input within the foreground window of this isolated app."""
    import ctypes
    from ctypes import wintypes

    user = ctypes.windll.user32
    user.GetForegroundWindow.restype = user.WindowFromPoint.restype = wintypes.HWND
    window = next(w for w in call('get-state', {})['windows'] if w['visible'] and w['active'])
    hwnd = wintypes.HWND(user.GetForegroundWindow())
    pid = wintypes.DWORD()
    if not user.GetWindowThreadProcessId(hwnd, ctypes.byref(pid)) or pid.value != call('ping', {})['pid']:
        raise RuntimeError('The foreground window does not belong to the installed app')
    if not (0 <= x < window['width'] and 0 <= y < window['height']):
        raise RuntimeError(f'Control outside the active window: {x}, {y}')
    # Qt reports logical scene coordinates. Map them to client coordinates
    # before converting to the screen space used by the native pointer.
    rect = wintypes.RECT()
    if not user.GetClientRect(hwnd, ctypes.byref(rect)):
        raise ctypes.WinError()
    point = wintypes.POINT(round(x * rect.right / window['width']), round(y * rect.bottom / window['height']))
    if not user.ClientToScreen(hwnd, ctypes.byref(point)):
        raise ctypes.WinError()
    if user.WindowFromPoint(point) != hwnd.value or not user.SetCursorPos(point.x, point.y):
        raise RuntimeError('The installed window is covered or the pointer is unavailable')
    if user.GetForegroundWindow() != hwnd.value or user.WindowFromPoint(point) != hwnd.value:
        raise RuntimeError('The installed app lost focus before the click')
    user.mouse_event(0x0002, 0, 0, 0, 0)  # MOUSEEVENTF_LEFTDOWN
    user.mouse_event(0x0004, 0, 0, 0, 0)  # MOUSEEVENTF_LEFTUP


def click_control(call, name, state):
    try:
        call('ui-click', {'target': name})
        return
    except RuntimeError as error:
        if 'TARGET_OBSTRUCTED' not in str(error) or sys.platform not in ('linux', 'darwin', 'win32'):
            raise
    # An actual native click still goes through every overlay and hit test.
    rect = state['rect']
    x, y = (round(rect[k] + rect[size] / 2) for k, size in [('x','width'), ('y','height')])
    if sys.platform == 'win32':
        click_windows(call, x, y)
    elif sys.platform == 'linux':
        window = subprocess.check_output(['xdotool', 'getwindowfocus'], text=True).strip()
        title = subprocess.check_output(['xdotool', 'getwindowname', window], text=True).strip()
        if 'colosseum' not in title.lower():
            raise RuntimeError(f'Unexpected focused window: {title}')
        subprocess.run(['xdotool', 'mousemove', '--window', window, str(x), str(y), 'click', '1'], check=True)
    else:
        window = next(w for w in call('get-state', {})['windows'] if w['visible'] and w['active'])
        subprocess.run(['cliclick', f"c:{round(window['x']+x)},{round(window['y']+y)}"], check=True)


def continue_local(call):
    choices = ('accountSignInContinueLocal', 'accountWelcomeContinueLocal')
    deadline = time.monotonic() + 60
    while time.monotonic() < deadline:
        if not query(call, 'accountHost').get('visible'):
            return
        for name in choices:
            state = query(call, name)
            if ready_to_click(state):
                click_control(call, name, state)
                wait_for(call, 'accountHost', lambda state: not state.get('visible'))
                return
        time.sleep(0.25)
    raise RuntimeError('The onboarding screen did not offer local mode')


def open_vinyl(call):
    continue_local(call)
    name = 'modePill_Vinyl'
    click_control(call, name, wait_for(call, name, ready_to_click))
    wait_for(call, 'vinylRuntime', ready_to_click, timeout=90)
    return call('qml-get', {'object': 'vinylRuntime', 'props': ['page', 'activeTab']})['props']
