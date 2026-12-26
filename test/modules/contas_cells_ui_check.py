from contas_ui_helpers import click_action
"""Fluxos de seleção, clipboard nativo, dropdown, duas colunas e mesclagem."""
from pathlib import Path
from playwright.sync_api import sync_playwright
ROOT=Path(__file__).resolve().parents[2]
html=(ROOT/'assets/contas/editor.html').read_text(encoding='utf-8').replace('/*ENGINE*/',(ROOT/'assets/contas/engine.js').read_text(encoding='utf-8'))
with sync_playwright() as p:
    browser=p.chromium.launch(channel='msedge',headless=True)
    page=browser.new_page(viewport={'width':1500,'height':1000})
    errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
    page.set_content(html);click_action(page, 'new')
    h=page.evaluate("""()=>{window.h=book.addPanel('Despesas',['A','B','C','D'],'#fff','#172033');book.edit(h+1,5,10,'10.00 - 01/01 - Compra - 01/02');book.edit(h+2,5,'=E'+(h+1)+'*2');render();return h;}""")
    def cell(r,c):return page.locator(f'#grid [data-r="{r}"][data-c="{c}"]')
    page.evaluate("""()=>{window.clipText='';window.clipBlock=null;window.delayPaste=false;window.messages=[];window.contasNativeClipboardBridge=true;window.chrome={webview:{postMessage(message){messages.push(message);if(message.type==='clipboardWrite'){clipText=message.data.text;clipBlock=structuredClone(message.data.block);}if(message.type==='clipboardRead'){const payload={id:message.data.id,text:clipText,block:clipBlock};if(delayPaste)window.delayed=payload;else queueMicrotask(()=>receiveContasClipboard(payload));}}}};}""")
    cell(h+1,5).click();cell(h+2,5).click(modifiers=['Shift'])
    assert page.locator('#selectionSum').inner_text().endswith('30,00')
    box=page.locator('#selectionSum').bounding_box();tabs=page.locator('#tabs').bounding_box()
    assert abs(box['y']-tabs['y'])<10 and box['x']>tabs['x']
    page.keyboard.press('Control+c');assert cell(h+1,5).get_attribute('class').find('cell-copy')>=0
    cell(h+1,8).click();page.keyboard.press('Control+v')
    assert page.evaluate('book.cell(h+1,8).v')==10
    assert page.evaluate('book.cell(h+1,8).note')=='10.00 - 01/01 - Compra - 01/02'
    assert page.evaluate('book.cell(h+2,8).f')==f'H{h+1}*2'
    page.keyboard.press('Control+z');assert page.evaluate('book.cell(h+1,8).v')==0
    cell(h+1,5).click();page.keyboard.press('Control+x');assert page.evaluate('book.cell(h+1,5).v')==10
    cell(h+3,5).click();page.keyboard.press('Control+v');assert page.evaluate('book.cell(h+1,5).v')==''
    assert page.evaluate('book.cell(h+3,5).v')==10
    page.keyboard.press('Control+z')
    # Race: clipboard read cannot paste into a newly selected cell.
    cell(h+1,5).click();page.keyboard.press('Control+c');cell(h+3,5).click()
    page.evaluate('delayPaste=true');page.keyboard.press('Control+v');cell(h+4,5).click()
    page.evaluate('receiveContasClipboard(delayed);delayPaste=false')
    assert page.evaluate('book.cell(h+3,5).v')==0
    # Full native contents survive rebuilding the editor, including precise values,
    # multiple notes, formula references and formatting (not just displayed text).
    note='1234567890.75 - 01/01 - Compra - 01/02\nObservação livre'
    page.evaluate("""note=>{book.edit(h+1,5,1234567890.75,note,{color:'#123456',fontSize:9.75});render();} """,note)
    cell(h+1,5).click();cell(h+2,5).click(modifiers=['Shift']);page.keyboard.press('Control+c')
    page.evaluate('loadBook(structuredClone(book.data))')
    cell(h+1,8).click();page.keyboard.press('Control+v')
    assert page.evaluate('book.cell(h+1,8).v')==1234567890.75
    assert page.evaluate('book.cell(h+1,8).note')==note
    assert page.evaluate('book.cell(h+1,8).custom.color')=='#123456'
    assert page.evaluate('book.cell(h+1,8).custom.fontSize')==9.75
    assert page.evaluate('book.cell(h+2,8).f')==f'H{h+1}*2'
    page.keyboard.press('Control+z')
    # Browser custom MIME also contains full cells and works without local memory.
    page.evaluate("""()=>{window.contasNativeClipboardBridge=false;select(h+1,5);const data=new DataTransfer();document.getElementById('grid').dispatchEvent(new ClipboardEvent('copy',{bubbles:true,cancelable:true,clipboardData:data}));window.copiedData=data;loadBook(structuredClone(book.data));select(h+3,8);document.getElementById('grid').dispatchEvent(new ClipboardEvent('paste',{bubbles:true,cancelable:true,clipboardData:copiedData}));}""")
    assert page.evaluate('book.cell(h+3,8).note')==note
    page.keyboard.press('Control+z')
    # External text must never inherit notes from a previous identical copy.
    page.evaluate("""()=>{window.contasNativeClipboardBridge=true;clipText='35';select(h+3,8);document.getElementById('grid').focus();}""")
    page.keyboard.press('Control+v')
    assert page.evaluate('book.cell(h+3,8).v')==35
    assert not page.evaluate('book.cell(h+3,8).note')
    page.keyboard.press('Control+z')
    page.evaluate('book.edit(h+1,5,10,"10.00 - 01/01 - Compra - 01/02");render()')
    page.evaluate("book.setCardType(h,'dual',{plannedOnly:true});render()")
    cell(h,2).click()
    assert page.locator('#cardAreaMenu').count()==0
    assert page.evaluate('book.cardModel(h).view')=='planned'
    cell(h+1,6).click();page.locator('#formula').fill('17,50');page.locator('#formula').press('Enter')
    assert page.evaluate('book.value(h,5)')==47.5
    # Existing numeric cell can become a description through the unified editor.
    cell(h+3,5).dblclick();page.locator('[data-note-field=value]').first.fill('Deve Nubank')
    page.locator('.cell-notes-panel').get_by_role('button',name='Salvar',exact=True).click()
    assert page.evaluate('book.cell(h+3,5).v')=='Deve Nubank'
    page.locator('.cell-notes-panel').get_by_role('button',name='Fechar',exact=True).click()
    cell(h+1,5).click();cell(h+1,6).click(modifiers=['Shift']);page.keyboard.press('Control+c')
    cell(h,6).click();assert page.evaluate('book.cardModel(h).view')=='actual'
    assert 'card-area-current' in cell(h,6).get_attribute('class')
    assert cell(h+1,5).count()==0 and cell(h+5,5).count()==1
    cell(h+5,5).click();page.keyboard.press('Control+v')
    assert page.evaluate('book.value(h,6)')==27.5
    assert page.evaluate('book.value(h,5)')==47.5
    assert 'area-actual' in cell(h+5,5).get_attribute('class') and 'area-actual' in cell(h+5,6).get_attribute('class')
    cell(h+5,5).click();cell(h+5,6).click(modifiers=['Shift']);click_action(page, 'merge')
    assert page.locator('#mergeDecision').is_visible()
    page.locator('#mergeDecision').get_by_role('button',name='Cancelar',exact=True).click()
    assert page.evaluate('book.value(h,6)')==27.5
    page.evaluate("book.edit(h+5,5,27.5);book.edit(h+5,6,0,'');render()")
    cell(h+5,5).click();cell(h+5,6).click(modifiers=['Shift']);click_action(page, 'merge')
    assert cell(h+5,5).get_attribute('colspan')=='2' and cell(h+5,6).count()==0
    assert page.evaluate('book.value(h,6)')==27.5
    click_action(page, 'unmerge');assert cell(h+5,6).count()==1
    cell(h,5).click();assert page.evaluate('book.cardModel(h).view')=='planned'
    assert 'card-area-current' in cell(h,5).get_attribute('class')
    cell(h,6).click();assert page.evaluate('book.cardModel(h).view')=='actual'
    cell(h,2).click();cell(h,2).click()
    assert page.evaluate('book.cardModel(h).view')=='planned'
    assert page.locator('dialog[open]').count()==0
    assert not errors,errors
    out=ROOT/'build/contas-cells-ui';out.mkdir(parents=True,exist_ok=True);page.screenshot(path=str(out/'selection.png'))
    browser.close()
print('PASS: soma, clipboard, destino protegido, expansão direta no Previsto, duas colunas, troca por cabeçalho, colagem entre áreas e mesclagem.')
