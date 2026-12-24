from contas_ui_helpers import click_action
"""Keep the cell from the first click when removing a panel shifts the rows."""
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT=Path(__file__).resolve().parents[2]
html=(ROOT/'assets/contas/editor.html').read_text(encoding='utf-8').replace('/*ENGINE*/',(ROOT/'assets/contas/engine.js').read_text(encoding='utf-8'))
with sync_playwright() as p:
    browser=p.chromium.launch(channel='msedge',headless=True)
    page=browser.new_page(viewport={'width':1500,'height':950})
    errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
    page.set_content(html);click_action(page, 'new')
    page.evaluate("book.addPanel('Teste',Array.from({length:100},(_,i)=>'Conta '+i),'#fff','#172033');window.contasNativePointerBridge=true;render()")
    for zoom,row,column in [(100,20,8),(130,25,5),(80,18,11),(160,40,8),(100,99,5)]:
        page.evaluate('''p=>{cellNotes=null;renderCellEditor();setSheetZoom(p);openCellNotes(11,5);}''',zoom)
        cell=page.locator(f'[data-r="{row}"][data-c="{column}"]')
        cell.scroll_into_view_if_needed();page.evaluate('(p)=>revealCell(...p)',[row,column])
        box=cell.bounding_box();x=box['x']+box['width']/2;y=box['y']+box['height']/2
        assert page.evaluate('p=>{const e=document.elementFromPoint(p.x,p.y);return [Number(e.dataset.r),Number(e.dataset.c)]}',{'x':x,'y':y})==[row,column]
        page.mouse.click(x,y)
        page.evaluate("window.dispatchEvent(new Event('blur'))")
        page.mouse.click(x,y)
        assert page.evaluate('nativeCellPresses[0].r')==row
        assert page.evaluate('''p=>window.openContasCellEditorAt({...p,width:innerWidth,height:innerHeight,windowMs:500})''',{'x':x,'y':y})
        assert page.locator('.cell-notes-detail').get_attribute('data-note-cell')==page.evaluate('p=>Contas.ref(...p)',[row,column])
    assert not errors,errors
    browser.close()
    print('PASS: first-click target preserved across panel removal, zoom and scroll changes.')
