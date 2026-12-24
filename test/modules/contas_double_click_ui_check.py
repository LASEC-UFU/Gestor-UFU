from contas_ui_helpers import click_action
"""Selection vs editing and single-item formula bar; synthetic data only."""
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT=Path(__file__).resolve().parents[2]
html=(ROOT/'assets/contas/editor.html').read_text(encoding='utf-8').replace('/*ENGINE*/',(ROOT/'assets/contas/engine.js').read_text(encoding='utf-8'))
with sync_playwright() as p:
    browser=p.chromium.launch(channel='msedge',headless=True)
    page=browser.new_page(viewport={'width':1500,'height':1000})
    errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
    page.set_content(html);click_action(page, 'new')
    row=page.evaluate("""()=>{const r=book.addPanel('Teste',['Conta','Outra'],'#fff','#172033')+1;window.r=r;
      book.edit(r,5,120,'120.00 - 01/03 - Compra - 03/10');
      book.edit(r,8,150,'100.00 - 01/03 - A - 01/01\\n50.00 - 01/03 - B - 01/01');
      render();return r;}""")
    def cell(c=5):
        el=page.locator(f'[data-r="{row}"][data-c="{c}"]');el.scroll_into_view_if_needed();return el
    def choose(action):page.locator(f'[data-note-decision={action}]').click()
    bar=page.locator('#formula')
    cell().click()
    assert page.locator('.cell-notes-panel').count()==0
    assert not bar.evaluate('(e)=>e.readOnly')
    assert not cell().evaluate('(e)=>e.classList.contains("note")')
    cell().hover();page.wait_for_timeout(400)
    assert not page.locator('#cellNoteTooltip').is_visible()
    bar.fill('=10*15');bar.press('Enter')
    assert page.evaluate('book.value(r,5)')==150
    item=page.evaluate('book.parseNotes(book.cell(r,5).note)[0]')
    assert item['description']=='Compra' and item['installment']==3 and item['total']==10
    assert item['formula']=='10*15'
    cell().click();bar.fill('175,50');bar.press('Tab')
    assert page.evaluate('book.value(r,5)')==175.5
    assert page.evaluate('book.parseNotes(book.cell(r,5).note)[0].amount')==17550
    cell().click();before=page.evaluate('JSON.stringify(book.cell(r,5))')
    bar.fill(f'=E{row}+1');bar.press('Enter')
    assert page.evaluate('JSON.stringify(book.cell(r,5))')==before
    assert 'circular' in page.locator('#notice').inner_text().lower()
    bar.press('Escape');assert bar.input_value()=='175.5'
    bar.fill('200');cell(6).click();choose('cancel')
    assert bar.input_value()=='200' and page.evaluate('selection')==[row,5]
    cell(6).click();choose('save')
    assert page.evaluate('book.value(r,5)')==200 and page.evaluate('selection')==[row,6]
    assert page.locator('.cell-notes-panel').count()==0
    bar.fill('99');cell(8).click();choose('discard')
    assert page.evaluate('book.value(r,6)')==''
    assert bar.evaluate('(e)=>e.readOnly')
    assert cell(8).evaluate('(e)=>e.classList.contains("note")')
    cell(8).hover();page.wait_for_timeout(400)
    assert page.locator('#cellNoteTooltip').is_visible()
    cell(8).dblclick()
    assert page.locator('.cell-notes-line').count()==2
    assert bar.evaluate('(e)=>e.readOnly')
    page.locator('#grid').focus();page.keyboard.press('ArrowRight')
    assert page.locator('.cell-notes-panel').count()==0
    assert page.evaluate('selection')==[row,9]
    cell().dblclick()
    assert page.locator('.cell-notes-panel').count()==1
    page.locator('[data-note-field=description]').fill('Nova descrição')
    cell(6).click();choose('cancel')
    assert page.locator('[data-note-field=description]').input_value()=='Nova descrição'
    cell(6).click();choose('save')
    assert page.locator('.cell-notes-panel').count()==0
    assert page.evaluate('book.parseNotes(book.cell(r,5).note)[0].description')=='Nova descrição'
    cell(6).dblclick();page.locator('[data-note-field=value]').fill('=2+3')
    page.locator('[data-note-field=value]').press('Control+Enter')
    assert page.evaluate('book.value(r,6)')==5
    page.locator('[data-note-field=value]').press('Escape')
    assert page.locator('.cell-notes-panel').count()==0
    # Native Flutter gesture reports a physical target independently of DOM's
    # stale selection and dblclick forwarding after focus loss.
    page.evaluate('window.contasNativePointerBridge=true;dragging=true;suppressClick=true;noteNavigationClick=true')
    cell().dispatch_event('dblclick')
    assert page.locator('.cell-notes-panel').count()==0
    def native_open(c):
        return page.evaluate("""([r,c])=>{
          const box=document.querySelector(`[data-r="${r}"][data-c="${c}"]`).getBoundingClientRect();
          return window.openContasCellEditorAt({x:box.x+box.width/2,y:box.y+box.height/2,width:innerWidth,height:innerHeight});
        }""",[row,c])
    page.evaluate("window.dispatchEvent(new Event('blur'))")
    assert native_open(5)
    assert page.locator('.cell-notes-detail').get_attribute('data-note-cell')==f'E{row}'
    assert page.evaluate('!dragging&&!suppressClick&&!noteNavigationClick')
    page.locator('[data-note-field=description]').fill('Rascunho nativo')
    assert native_open(5)  # Duplicate notification must not reset the draft.
    assert page.locator('[data-note-field=description]').input_value()=='Rascunho nativo'
    assert native_open(8);choose('cancel')
    assert page.locator('[data-note-field=description]').input_value()=='Rascunho nativo'
    assert native_open(8);choose('save')
    assert page.locator('.cell-notes-detail').get_attribute('data-note-cell')==f'H{row}'
    assert page.locator('.cell-notes-line').count()==2
    assert not page.evaluate('window.openContasCellEditorAt({x:-1,y:10,width:innerWidth,height:innerHeight})')
    assert not page.evaluate('window.openContasCellEditorAt({x:10,y:10,width:innerWidth,height:innerHeight})')
    assert not errors,errors
    browser.close()
    print('PASS: clique simples seleciona, duplo edita, item único sem prévia, barra/fórmulas/metadados e rascunhos seguros.')
