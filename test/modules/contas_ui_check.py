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
    original_cell = page.locator('[data-r="7"][data-c="5"]').bounding_box()
    original_bar = page.locator('#formulaBar').bounding_box()
    page.keyboard.press('Control+Equal')
    assert page.locator('#zoomIndicator').inner_text() == '110%'
    enlarged_cell = page.locator('[data-r="7"][data-c="5"]').bounding_box()
    assert enlarged_cell['width'] > original_cell['width'] * 1.08
    assert enlarged_cell['height'] > original_cell['height'] * 1.08
    assert page.locator('#formulaBar').bounding_box()['height'] == original_bar['height']
    page.keyboard.press('Control+-')
    assert page.locator('#zoomIndicator').inner_text() == '100%'
    page.locator('#formula').focus()
    page.locator('#formula').fill('=1+2')
    page.keyboard.press('Control+Shift+Equal')
    assert page.locator('#zoomIndicator').inner_text() == '110%'
    assert page.locator('#formula').input_value() == '=1+2'
    zoom_state = page.evaluate('JSON.parse(JSON.stringify(book.data))')
    page.evaluate('(data)=>window.loadBook(data)', zoom_state)
    assert page.locator('#zoomIndicator').inner_text() == '110%'
    page.keyboard.press('Control+0')
    assert page.locator('#zoomIndicator').inner_text() == '100%'
    page.locator('[data-ui="zoomOut"]').click()
    assert page.locator('#zoomIndicator').inner_text() == '90%'
    page.locator('[data-ui="zoomReset"]').click()
    assert page.locator('#zoomIndicator').inner_text() == '100%'
    commands = page.locator('#commandPanel [data-action], #commandPanel [data-host], #formulaBar [data-action]')
    for button in commands.all():
        assert button.get_attribute('title')
        assert button.get_attribute('aria-label')
        assert button.locator('svg').count() == 1
    expanded_width = page.locator('#grid').bounding_box()['width']
    toggle = page.locator('#formulaBar [data-ui="toggleCommands"]')
    toggle.click()
    assert not page.locator('#commandPanel').is_visible()
    assert page.locator('#formulaBar').is_visible()
    assert page.locator('#formula').is_visible()
    assert page.locator('#grid').bounding_box()['width'] > expanded_width + 150
    assert toggle.get_attribute('aria-expanded') == 'false'
    hidden_state = page.evaluate('JSON.parse(JSON.stringify(book.data))')
    page.evaluate('(data)=>window.loadBook(data)', hidden_state)
    assert not page.locator('#commandPanel').is_visible()
    page.keyboard.press('Control+F1')
    assert page.locator('#commandPanel').is_visible()
    assert toggle.get_attribute('aria-expanded') == 'true'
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
    page.locator(f'[data-r="{row}"][data-c="8"]').click()
    page.locator('[data-action="copyPrevious"]').click()
    assert page.locator(f'[data-r="{row}"][data-c="8"]').inner_text() == '-12,99'
    page.locator('[data-action="copyPreviousEdit"]').click()
    page.locator('#fields input').fill('-20,50')
    page.locator('#submit').click()
    assert page.locator(f'[data-r="{row}"][data-c="8"]').inner_text() == '-20,50'
    assert page.locator(f'[data-r="{row}"][data-c="5"]').inner_text() == '-12,99'
    page.locator(f'[data-r="{row}"][data-c="11"]').dblclick()
    page.locator('#fields select').select_option('previous')
    assert page.locator('#fields input').input_value() == '-20.5'
    assert page.locator('#fields input').get_attribute('readonly') is not None
    page.locator('#fields select').select_option('previousEdit')
    page.locator('#fields input').fill('1.234,56')
    page.locator('#submit').click()
    assert page.locator(f'[data-r="{row}"][data-c="11"]').inner_text() == '1.234,56'
    page.locator('[data-action="newValue"]').click()
    assert page.locator('#fields input').input_value() == ''
    page.locator('#fields input').fill('-9')
    page.locator('#submit').click()
    assert page.locator(f'[data-r="{row}"][data-c="11"]').inner_text() == '-9,00'
    page.locator('[data-action="settings"]').click()
    assert page.locator('#dialogTitle').inner_text() == 'Configurações do banco de dados'
    page.get_by_role('button', name='Adicionar classificação automática', exact=True).click()
    page.locator('#fields fieldset input').fill('MERCADO*')
    page.locator('#submit').click()
    assert page.evaluate('book.data.rules[0].pattern') == 'MERCADO*'
    page.locator('[data-action="settings"]').click()
    assert page.locator('#fields fieldset input').input_value() == 'MERCADO*'
    page.locator('#cancel').click()
    before = page.locator('[data-r="2"][data-c="5"]').bounding_box()['y']
    page.locator('#grid').evaluate('(el)=>{el.scrollTop=100;el.scrollLeft=500;}')
    after = page.locator('[data-r="2"][data-c="5"]').bounding_box()['y']
    assert abs(before - after) < 1, (before, after)
    saved = page.evaluate('JSON.parse(JSON.stringify(book.data))')
    page.evaluate('(data)=>window.loadBook(data)', saved)
    assert page.locator(f'[data-r="{row}"][data-c="5"]').get_attribute('title') == 'Anotação livre preservada'
    source_year = page.evaluate('book.sheet.name')
    page.evaluate('()=>{book.edit(4,38,1000);book.edit(4,39,900);render();}')
    page.locator('[data-action="sheet"]').click()
    assert page.locator('#fields input').input_value() == str(int(source_year) + 1)
    page.locator('#submit').click()
    assert page.evaluate('book.sheet.name') == str(int(source_year) + 1)
    assert abs(page.evaluate('book.value(4,5)') - 987.01) < .001
    assert page.locator(f'[data-r="{row}"][data-c="5"]').get_attribute('title') == 'Anotação livre preservada'
    page.evaluate('(row)=>{book.edit(Number(row),6,7,"Nota de teste");render();}', row)
    page.locator('#grid').evaluate('(el)=>{el.scrollTop=0;el.scrollLeft=0;}')
    first = page.locator(f'[data-r="{row}"][data-c="5"]').bounding_box()
    last = page.locator(f'[data-r="{row}"][data-c="6"]').bounding_box()
    page.mouse.move(first['x'] + first['width']/2, first['y'] + first['height']/2)
    page.mouse.down()
    page.mouse.move(last['x'] + last['width']/2, last['y'] + last['height']/2, steps=5)
    page.mouse.up()
    assert page.evaluate('({anchor,selection})') == {'anchor':[int(row),5], 'selection':[int(row),6]}
    page.locator('[data-action="clearSelected"]').click()
    assert page.evaluate('(r)=>book.value(Number(r),5)', row) == ''
    assert page.evaluate('(r)=>book.value(Number(r),6)', row) == ''
    assert page.evaluate('(r)=>book.cell(Number(r),5).note', row) == ''
    page.locator('[data-action="undo"]').click()
    assert page.evaluate('(r)=>book.value(Number(r),6)', row) == 7
    assert page.locator(f'[data-r="{row}"][data-c="5"]').get_attribute('title') == 'Anotação livre preservada'
    assert not errors, errors
    page.locator('#formulaBar [data-ui="toggleCommands"]').click()
    page.keyboard.press('Control+z')
    assert page.evaluate('book.data.settings.commandsCollapsed') is True
    assert not page.locator('#commandPanel').is_visible()
    browser.close()
    print('Interface: painéis, parcelas, saldos, notas, congelamento e restauração passaram.')
