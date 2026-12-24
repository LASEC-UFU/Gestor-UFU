"""Unified cell editor: synthetic browser interaction, never user workbook."""
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
html = (ROOT / 'assets/contas/editor.html').read_text(encoding='utf-8').replace(
    '/*ENGINE*/', (ROOT / 'assets/contas/engine.js').read_text(encoding='utf-8'))

with sync_playwright() as p:
    browser = p.chromium.launch(channel='msedge', headless=True)
    page = browser.new_page(viewport={'width':1500,'height':950})
    errors=[]
    page.on('pageerror',lambda e: errors.append(str(e)))
    page.set_content(html)
    page.locator('[data-action=new]').click()
    row=page.evaluate(r"""()=>{
      const r=book.addPanel('Teste',['Outros','Fórmula'],'#fff','#172033')+1;
      window.r=r;
      book.edit(r,8,37,'Anotação anterior');
      book.edit(r,11,150,'100.00 - 01/03 - Compra - 01/01\n50.00 - 01/03 - Outro - 01/01');
      book.edit(r+1,11,'=SUM(K'+r+')*2');render();return r;
    }""")
    def cell(c=11,r=row):
        el=page.locator(f'[data-r="{r}"][data-c="{c}"]')
        el.scroll_into_view_if_needed()
        return el
    def choose(action):
        page.locator(f'#notesDecision [data-note-decision={action}]').click()
    def save():
        page.locator('.cell-notes-panel').get_by_role('button',name='Salvar',exact=True).click()
    def at(c=11,r=row):
        assert page.evaluate('selection') == [r,c]
        if page.locator('.cell-notes-detail').count()==0: page.keyboard.press('F2')
        assert page.locator('.cell-notes-detail').get_attribute('data-note-cell') == page.evaluate('(p)=>Contas.ref(...p)',[r,c])
        assert not page.locator('#modal').evaluate('(el)=>el.open')
        page.locator('#grid').focus()

    cell(14).click();at(14)
    page.locator('[data-note-field=value]').fill(f'=K{row}*2')
    page.locator('[data-note-field=description]').fill('Fórmula em item')
    page.locator('[data-note-field=value]').press('Control+Enter')
    assert page.evaluate('book.value(r,14)') == 300
    assert page.evaluate('book.cell(r,14).f') == f'K{row}*2'
    page.locator('#grid').focus();page.keyboard.press('ArrowLeft');at(13)
    page.keyboard.press('ArrowLeft');at(12)
    assert page.locator('.cell-notes-panel input').count() > 0
    cell().click();at()
    assert page.locator('.cell-notes-panel').get_by_text('Valor ou fórmula',exact=True).count() == 1
    page.locator('[data-note-field=value]').first.fill(f'=H{row}+5')
    save()
    assert page.evaluate('book.value(r,11)') == 92
    assert page.evaluate('book.cell(r,11).f')
    page.evaluate('book.edit(r,8,80);render()')
    assert page.evaluate('book.value(r,11)') == 135
    original=page.evaluate('JSON.stringify(book.cell(r,11))')
    page.locator('[data-note-field=value]').first.fill(f'=K{row}+1')
    save()
    assert 'circular' in page.locator('#notice').inner_text().lower()
    assert page.evaluate('JSON.stringify(book.cell(r,11))') == original
    page.locator('[data-note-field=value]').first.press('Escape')
    assert page.locator('#notesDecision').is_visible()
    choose('save');at()
    assert page.evaluate('JSON.stringify(book.cell(r,11))') == original
    page.locator('[data-note-field=value]').first.press('Escape');choose('discard')
    assert page.locator('.cell-notes-detail').count() == 0
    page.locator('#grid').focus();page.keyboard.press('ArrowRight');at(12)
    page.keyboard.press('Escape')
    assert page.locator('.cell-notes-detail').count() == 0
    cell(12).click();at(12)
    page.locator('[data-note-field=value]').fill('123,45');save()
    assert page.evaluate('book.value(r,12)') == 123.45

    cell(14).click();at(14)
    page.locator('[data-note-field=value]').fill('7')
    page.locator('#grid').focus();page.keyboard.press('ArrowRight')
    assert page.locator('#notesDecision').is_visible()
    choose('cancel');at(14)
    assert page.evaluate('selection') == [row,14]
    assert page.locator('[data-note-field=value]').input_value() == '7'
    page.locator('[data-note-field=value]').press('Escape');choose('discard')
    cell(14).dblclick();page.locator('[data-note-field=value]').fill('8')
    cell(9).click();choose('save');at(9)
    assert page.evaluate('book.value(r,14)') == 8
    assert page.evaluate('book.cell(r,14).f') is None

    cell(3).click();at(3)
    page.locator('[data-note-cell-content]').fill('Conta atualizada')
    page.locator('[data-note-cell-content]').press('Escape');choose('save')
    assert page.evaluate('book.cell(r,3).v') == 'Conta atualizada'
    assert page.locator('.cell-notes-detail').count() == 0
    cell().dblclick();at()
    assert page.locator('#formula').evaluate('(el)=>el.readOnly')
    before_note=page.evaluate('book.cell(r,11).note')
    before_value=page.evaluate('book.value(r,11)')
    page.locator('[data-action=copyPrevious]').click()
    assert page.locator('[data-note-cell-override]').input_value() == '80'
    assert page.evaluate('book.value(r,11)') == before_value
    save()
    assert page.evaluate('book.value(r,11)') == 80
    assert page.evaluate('book.cell(r,11).note') == before_note
    assert page.locator('[data-note-cell-override]').input_value() == '80'
    page.locator('#grid').focus();page.keyboard.press('Escape')
    page.locator('[data-action=newValue]').click();at()
    page.locator('[data-note-cell-override]').fill('=H'+str(row)+'*3');save()
    assert page.evaluate('book.value(r,11)') == 240
    page.locator('#grid').focus();page.keyboard.press('ArrowDown');at(11,row+1)
    assert page.locator('[data-note-field=value]').input_value() == f'=SUM(K{row})*2'
    page.locator('[data-note-field=value]').fill(f'=SUM(K{row})*4');save()
    assert page.evaluate('book.value(r+1,11)') == 960
    page.locator('[data-note-field=value]').fill(f'=SUM(K{row})*5')
    page.locator('[data-note-field=value]').press('Escape');choose('save')
    assert page.locator('.cell-notes-detail').count() == 0
    assert page.evaluate('book.value(r+1,11)') == 1200
    cell(11,row+1).click();at(11,row+1)
    # Returning an input to its original contents leaves no unsaved change.
    input_value=page.locator('[data-note-field=value]').input_value()
    page.locator('[data-note-field=value]').fill('123')
    page.locator('[data-note-field=value]').fill(input_value)
    page.locator('[data-note-field=value]').press('Escape')
    assert not page.locator('#notesDecision').evaluate('(el)=>el.open')
    assert page.locator('.cell-notes-detail').count() == 0
    cell(2,row-1).click()
    cell(3,row-1).click();at(3,row-1)
    page.locator('#grid').focus();page.keyboard.press('ArrowDown');at(3,row-1)
    cell(2,row-1).click()
    cell(11,row+1).click();at(11,row+1)
    page.evaluate('book.sheet.cols[12]={hidden:true};render()')
    page.locator('#grid').focus();page.keyboard.press('ArrowRight');at(13,row+1)
    page.evaluate('delete book.sheet.cols[12];render()')
    cell(11,row+1).click();at(11,row+1)
    # A grid paste only stages a draft, never bypasses the inline save.
    before_paste=page.evaluate('JSON.stringify(book.data)')
    page.locator('#grid').focus()
    page.evaluate("""()=>{const d=new DataTransfer();d.setData('text/plain','12,50');document.getElementById('grid').dispatchEvent(new ClipboardEvent('paste',{bubbles:true,cancelable:true,clipboardData:d}));}""")
    assert page.evaluate('JSON.stringify(book.data)') == before_paste
    assert page.locator('[data-note-cell-override]').input_value() == '12,50'
    page.locator('[data-note-cell-override]').press('Escape');choose('discard')
    page.locator('#grid').focus()
    page.evaluate("""()=>{const d=new DataTransfer();d.setData('text/plain','1\\t2\\n3\\t4');document.getElementById('grid').dispatchEvent(new ClipboardEvent('paste',{bubbles:true,cancelable:true,clipboardData:d}));}""")
    assert page.evaluate('JSON.stringify(book.data)') == before_paste
    # Merged areas keep their spans and arrows move past their boundaries.
    page.locator('#grid').focus();page.keyboard.press('Escape')
    page.evaluate("book.sheet.merges.push('C2:D3');render()")
    cell(3,2).click();at(3,2)
    assert page.locator('.cell-notes-detail').evaluate('(el)=>el.previousElementSibling.querySelector("[data-r]").dataset.r') == '3'
    page.locator('#grid').focus();page.keyboard.press('ArrowRight');at(5,2)
    cell(11,row+1).click();at(11,row+1)
    assert page.locator('#modal').is_hidden()
    page.wait_for_timeout(50)
    assert page.locator('.cell-notes-panel').evaluate('(el)=>{const p=el.getBoundingClientRect(),g=document.getElementById("grid").getBoundingClientRect();return p.left>=g.left && p.right<=g.right;}')
    assert not errors,errors
    output=ROOT/'build/unified-editor-ui';output.mkdir(parents=True,exist_ok=True)
    page.mouse.move(10,5)
    page.screenshot(path=str(output/'editor-unificado.png'))
    browser.close()
    print('PASS: editor único, itens/fórmulas vivos, rollback, Esc, setas, cancelar/salvar, texto, cópia em rascunho e barra de consulta.')
