"""Named interactions shared by the smoke tests for installed desktop packages."""

import time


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
    if not query(call, 'accountHost').get('visible'):
        return
    wait_for(call, 'accountWelcomeContinueLocal', ready_to_click)
    call('ui-click', {'target': 'accountWelcomeContinueLocal'})
    wait_for(call, 'accountHost', lambda state: not state.get('visible'))


def open_vinyl(call):
    continue_local(call)
    wait_for(call, 'modePill_Vinyl', ready_to_click)
    call('ui-click', {'target': 'modePill_Vinyl'})
    wait_for(call, 'vinylRuntime', ready_to_click, timeout=90)
    return call('qml-get', {'object': 'vinylRuntime', 'props': ['page', 'activeTab']})['props']
