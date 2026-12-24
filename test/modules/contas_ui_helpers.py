"""Open the contextual financial workspace controls before using an action."""


def click_action(page, name):
    button = page.locator(f'[data-action="{name}"]')
    if not button.is_visible():
        if button.evaluate('(el)=>Boolean(el.closest("#commandPanel"))'):
            page.locator('#toolsButton').click()
        elif button.evaluate('(el)=>Boolean(el.closest("#formulaBar"))'):
            page.locator('#inspectorButton').click()
    button.click()
    if name == 'new' and not page.locator('#formulaBar').is_visible():
        # These legacy interaction checks exercise advanced editing as well.
        page.locator('#inspectorButton').click()
