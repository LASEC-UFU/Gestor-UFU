"""Monthly item descriptions stay linked to their technical notes (synthetic data)."""
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
html = (ROOT / 'assets/contas/editor.html').read_text(encoding='utf-8').replace(
    '/*ENGINE*/', (ROOT / 'assets/contas/engine.js').read_text(encoding='utf-8'))
fixture = {'version': 1, 'name': 'Teste', 'active': 0, 'styles': [{}],
    'rules': [], 'pending': [], 'seen': [], 'settings': {}, 'sheets': [{
        'name': '2026', 'dimension': 'A1:AM10', 'panelRowsEnsured': True,
        'panelVisibilityMigrated': True, 'collapsed': [], 'panelEnds': {'4': 7},
        'panelParents': {}, 'merges': [], 'rows': {
            '5': {'entryLayout': 'description-value', 'entryArea': 'actual'}},
        'cells': {'B4': {'v': '-', 'entryLayout': 'description-value',
                         'presentationColumns': 'both', 'presentationHeaderColumns': 'actual'},
            'C4': {'v': 'Crédito'}, 'F4': {'v': '', 'f': 'SUM(F5:F6)'},
            'E5': {'v': 'Material'}, 'F5': {'v': -15,
                'note': '-15.00 - 04/01 - Material - 01/02 - banco - credito - occurrence-a'},
            'H5': {'v': 'Outro mês'}, 'I5': {'v': -20,
                'note': '-20.00 - 04/02 - Outro mês - 01/01 - banco - credito - occurrence-b'}}}]}

with sync_playwright() as p:
    browser = p.chromium.launch(channel='msedge', headless=True)
    page = browser.new_page(viewport={'width': 1400, 'height': 950})
    errors = []
    page.on('pageerror', lambda error: errors.append(str(error)))
    page.set_content(html)
    page.evaluate('(data)=>loadBook(data)', fixture)
    february = page.evaluate('JSON.stringify([book.cell(5,8),book.cell(5,9)])')
    page.locator('[data-r="5"][data-c="5"]').dblclick()
    page.locator('[data-note-cell-content]').fill('Material de aula')
    page.locator('.cell-notes-panel').get_by_role('button', name='Salvar', exact=True).click()
    assert page.evaluate('book.parseNotes(book.cell(5,6).note)[0].description') == 'Material de aula'
    page.locator('[data-r="5"][data-c="6"]').dblclick()
    page.locator('[data-note-field="description"]').fill('Descrição escolhida')
    page.locator('.cell-notes-panel').get_by_role('button', name='Salvar', exact=True).click()
    assert page.locator('[data-r="5"][data-c="5"]').inner_text() == 'Descrição escolhida'
    assert page.evaluate('book.parseNotes(book.cell(5,6).note)[0].id') == 'occurrence-a'
    assert page.evaluate('book.parseNotes(book.cell(5,6).note)[0].total') == 2
    assert page.evaluate('book.value(5,6)') == -15
    assert page.evaluate('JSON.stringify([book.cell(5,8),book.cell(5,9)])') == february
    page.evaluate('loadBook(JSON.parse(JSON.stringify(book.data)))')
    assert page.locator('[data-r="5"][data-c="5"]').inner_text() == 'Descrição escolhida'
    assert not errors, errors
    browser.close()
print('PASS: descrição mensal sincronizada com nota, identidade, parcela e outros meses preservados.')
