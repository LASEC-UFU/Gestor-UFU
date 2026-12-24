"""Alignment toolbar and physical row removal, synthetic workbook only."""
from pathlib import Path
from playwright.sync_api import sync_playwright
ROOT=Path(__file__).resolve().parents[2]
html=(ROOT/'assets/contas/editor.html').read_text(encoding='utf-8').replace('/*ENGINE*/',(ROOT/'assets/contas/engine.js').read_text(encoding='utf-8'))
with sync_playwright() as p:
    browser=p.chromium.launch(channel='msedge',headless=True)
    page=browser.new_page(viewport={'width':1500,'height':1000})
    errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
    page.set_content(html);page.locator('[data-action=new]').click()
    row=page.evaluate("""()=>{const r=book.addPanel('Teste',['Conta','Outra'],'#fff','#172033')+1;window.r=r;book.edit(r,5,100,'100.00 - 01/03 - Compra - 03/10',{bg:'#aabbcc'});book.edit(r,6,'=E'+r+'*2');book.edit(r,8,33);render();return r;}""")
    def cell(r=row,c=5):return page.locator(f'[data-r="{r}"][data-c="{c}"]')
    def align(key):page.locator(f'[data-action={key}]').click()
    cell().click()
    for action,value in [('alignLeft','left'),('alignCenter','center'),('alignRight','right')]:
        align(action)
        assert cell().evaluate('(el)=>getComputedStyle(el).textAlign')==value
        assert page.locator(f'[data-action={action}]').get_attribute('aria-pressed')=='true'
        assert page.evaluate('book.value(r,5)')==100
        assert page.evaluate('book.cell(r,5).note')=='100.00 - 01/03 - Compra - 03/10'
        assert page.evaluate('book.cell(r,5).custom.bg')=='#aabbcc'
    cell().click();cell(row+1,6).click(modifiers=['Shift'])
    align('alignCenter')
    for rr in [row,row+1]:
        for cc in [5,6]:assert cell(rr,cc).evaluate('(el)=>getComputedStyle(el).textAlign')=='center'
    assert page.evaluate('book.value(r,6)')==200
    assert page.evaluate('book.cell(r,8).custom?.align') is None
    page.locator('[data-action=undo]').click()
    assert cell().evaluate('(el)=>getComputedStyle(el).textAlign')=='right'
    page.locator('[data-action=redo]').click()
    assert cell().evaluate('(el)=>getComputedStyle(el).textAlign')=='center'
    # Formatting preserves an in-progress inline draft and its save revision.
    cell().dblclick();page.locator('[data-note-field=description]').fill('Rascunho')
    align('alignLeft')
    assert page.locator('[data-note-field=description]').input_value()=='Rascunho'
    page.locator('[data-note-field=description]').press('Control+Enter')
    assert page.evaluate('book.parseNotes(book.cell(r,5).note)[0].description')=='Rascunho'
    page.locator('[data-note-field=description]').press('Escape')
    cell().click();page.locator('#formula').fill('=1+2');align('alignRight')
    assert page.locator('#formula').input_value()=='=1+2'
    page.locator('#formula').press('Enter');assert page.evaluate('book.value(r,5)')==3
    page.locator(f'[data-row-index="{row}"]').click();align('alignCenter')
    assert cell(row,3).evaluate('(el)=>getComputedStyle(el).textAlign')=='center'
    saved=page.evaluate('JSON.parse(JSON.stringify(book.data))');page.evaluate('data=>loadBook(data)',saved)
    assert cell().evaluate('(el)=>getComputedStyle(el).textAlign')=='center'
    # Last account row is truly removed, not replaced by another empty row.
    header=page.evaluate("()=>{const h=book.addPanel('Último',['Única'],'#fff','#172033');render();return h}")
    before=page.evaluate('book.sheet.dimension')
    number=page.locator(f'[data-row-index="{header+1}"]');number.scroll_into_view_if_needed();number.click(button='right')
    assert page.get_by_role('menuitem',name='Limpar última linha',exact=True).count()==0
    page.get_by_role('menuitem',name='Apagar esta linha',exact=True).click()
    assert page.evaluate('(h)=>book.panelLineRows(book.panelRange(h)).length',header)==0
    assert page.locator(f'[data-row-index="{header+1}"]').count()==0
    assert page.evaluate('book.sheet.dimension')!=before
    page.locator('[data-action=undo]').click();assert page.locator(f'[data-row-index="{header+1}"]').count()==1
    page.locator('[data-action=redo]').click()
    page.locator(f'[data-row-index="{header}"]').click(button='right')
    page.get_by_role('menuitem',name='Inserir linha abaixo',exact=True).click()
    assert page.locator(f'[data-row-index="{header+1}"]').count()==1
    assert not errors,errors
    browser.close()
    print('PASS: alinhamento de célula/intervalo/linha, estado dos botões, rascunhos, reload e apagar última linha.')
