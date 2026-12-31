"""Open the contextual financial workspace controls before using an action."""


def click_action(page, name):
    if name in {'panel', 'deletePanel', 'sheet', 'merge', 'unmerge'}:
        page.locator('#editMode').click()
    button = page.locator(f'[data-action="{name}"]').first
    if not button.is_visible():
        if button.evaluate('(el)=>Boolean(el.closest("#contextCommands"))'):
            labels = {
                'newValue': 'Valor novo',
                'copyPrevious': 'Copiar mês anterior',
                'copyPreviousEdit': 'Copiar e editar',
                'clearSelected': 'Apagar valores e notas selecionados',
                'panel': 'Novo card…',
                'deletePanel': 'Excluir card inteiro',
                'insert': 'Inserir lançamento',
                'note': 'Abrir anotações',
                'recalc': 'Recalcular anotação e parcelas',
            }
            page.locator('#contextButton').click()
            item = page.get_by_role('menuitem', name=labels[name], exact=True)
            if not item.is_visible():
                page.get_by_role('menuitem', name='Mais ações da célula', exact=True).click()
            item.click()
            return
        elif button.evaluate('(el)=>Boolean(el.closest("#commandPanel"))'):
            page.locator('#toolsButton').click()
        elif button.evaluate('(el)=>Boolean(el.closest("#formulaBar"))'):
            page.locator('#inspectorButton').click()
    button.click()
    if name == 'new' and not page.locator('#formulaBar').is_visible():
        # These legacy interaction checks exercise advanced editing as well.
        page.locator('#inspectorButton').click()
