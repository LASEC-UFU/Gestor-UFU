"""Teste de interface local: python test/modules/contas_ui_check.py.

Requer playwright (Python) e usa o Microsoft Edge instalado, sem dados pessoais.
"""
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
html = (ROOT / 'assets/contas/editor.html').read_text(encoding='utf-8').replace(
    '/*ENGINE*/', (ROOT / 'assets/contas/engine.js').read_text(encoding='utf-8'))

with sync_playwright() as p:
    browser = p.chromium.launch(channel='msedge', headless=True)
    page = browser.new_page(viewport={'width': 1500, 'height': 900})
    errors = []
    page.on('pageerror', lambda error: errors.append(str(error)))
    page.set_content(html)
    page.locator('[data-action="new"]').click()
    page.locator('[data-action="panel"]').click()
    page.locator('#fields input').nth(0).fill('Despesas de teste')
    page.locator('#fields textarea').fill('Mercado\nTransporte')
    page.locator('#submit').click()
    assert page.locator('td').filter(has_text='Despesas de teste').count() == 1
    page.locator('[data-action="collapse"]').click()
    assert page.locator('td').filter(has_text='Mercado').count() == 0
    page.locator('[data-action="expand"]').click()
    assert page.locator('td').filter(has_text='Mercado').count() == 1
    page.locator('[data-action="undo"]').click()
    assert page.locator('td').filter(has_text='Mercado').count() == 0
    page.locator('[data-action="redo"]').click()
    assert page.locator('td').filter(has_text='Mercado').count() == 1
    account = page.locator('td').filter(has_text='Mercado')
    row = account.get_attribute('data-r')
    page.locator(f'[data-r="{row}"][data-c="5"]').click()
    page.locator('[data-action="insert"]').click()
    inputs = page.locator('#fields input')
    inputs.nth(0).fill('-12,99')
    inputs.nth(2).fill('Compra de teste')
    inputs.nth(4).fill('3')
    page.locator('#submit').click()
    assert page.locator(f'[data-r="{row}"][data-c="5"]').inner_text() == '-12,99'
    assert page.locator(f'[data-r="{row}"][data-c="8"]').inner_text() == '-12,99'
    assert page.locator('[data-r="5"][data-c="5"]').inner_text() == '-12,99'
    assert 'Compra de teste' in page.locator(f'[data-r="{row}"][data-c="5"]').get_attribute('title')
    page.locator('[data-action="note"]').click()
    page.locator('#fields textarea').fill('Anotação livre preservada')
    page.locator('#submit').click()
    assert page.locator(f'[data-r="{row}"][data-c="5"]').get_attribute('title') == 'Anotação livre preservada'
    before = page.locator('[data-r="2"][data-c="5"]').bounding_box()['y']
    page.locator('#grid').evaluate('(el)=>{el.scrollTop=100;el.scrollLeft=500;}')
    after = page.locator('[data-r="2"][data-c="5"]').bounding_box()['y']
    assert abs(before - after) < 1, (before, after)
    saved = page.evaluate('JSON.parse(JSON.stringify(book.data))')
    page.evaluate('(data)=>window.loadBook(data)', saved)
    assert page.locator(f'[data-r="{row}"][data-c="5"]').get_attribute('title') == 'Anotação livre preservada'
    assert not errors, errors
    browser.close()
    print('Interface: painéis, parcelas, saldos, notas, congelamento e restauração passaram.')
