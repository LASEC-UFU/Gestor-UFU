"""Large-sheet scrolling, editor drafts and navigation, with synthetic data only."""
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
html = (ROOT / 'assets/contas/editor.html').read_text(encoding='utf-8').replace(
    '/*ENGINE*/', (ROOT / 'assets/contas/engine.js').read_text(encoding='utf-8'))

with sync_playwright() as p:
    browser = p.chromium.launch(channel='msedge', headless=True)
    page = browser.new_page(viewport={'width': 1400, 'height': 900})
    errors = []
    page.on('pageerror', lambda e: errors.append(str(e)))
    page.set_content(html)
    page.evaluate("""()=>{
      const s=Contas.Book.emptySheet('2027');s.cells={B4:{v:'-'},C4:{v:'Despesas'}};
      s.dimension='A1:AM240';s.panelEnds={4:241};s.panelRowsEnsured=true;s.panelVisibilityMigrated=true;s.freezeRows=4;s.freezeCols=4;
      for(let r=5;r<=240;r++){
        s.cells['C'+r]={v:'Conta '+r};
        for(let m=0;m<12;m++)s.cells[Contas.ref(r,5+3*m)]={v:-r,note:'-'+r+'.00 - 01/01 - Conta '+r+' - 01/01'};
      }
      s.rows[55]={height:60};s.cells.C56.custom={wrap:true};s.cells.C56.v='Descrição longa '.repeat(20);
      loadBook({sheets:[s],styles:[{}],settings:{},active:0});
    }""")
    assert page.evaluate('rowWindow!==null')
    assert page.locator('#grid td[data-r]').count() < 2000
    original = page.evaluate('JSON.stringify(book.data)')
    page.evaluate("""()=>{window.saveCount=0;window.chrome={webview:{postMessage(m){if(m.type==='save')saveCount++;}}};window.topHeight=document.getElementById('grid').scrollHeight;}""")
    # Scrollbar jump renders the destination without changing the overall height.
    page.evaluate("const g=document.getElementById('grid');g.scrollTop=g.scrollHeight")
    page.wait_for_function("()=>gridRowHeaders.get(240)?.isConnected")
    assert page.evaluate("document.getElementById('grid').scrollHeight===topHeight")
    assert page.locator('#grid td[data-r]').count() < 2000
    assert page.evaluate('gridRowHeaders.get(4).isConnected')  # Frozen row stays mounted.
    # Jump, arrow navigation and copy can reach rows outside the current window.
    page.evaluate("select(50,5);revealCell(50,5);document.getElementById('grid').focus()")
    page.keyboard.press('ArrowDown')
    assert page.evaluate('selection[0]') == 51
    assert page.evaluate('gridCells.get("E51").isConnected')
    page.evaluate("""()=>{select(51,5);const data=new DataTransfer();document.getElementById('grid').dispatchEvent(new ClipboardEvent('copy',{bubbles:true,cancelable:true,clipboardData:data}));window.clip=data;select(220,5);revealCell(220,5);document.getElementById('grid').dispatchEvent(new ClipboardEvent('paste',{bubbles:true,cancelable:true,clipboardData:data}));}""")
    assert page.evaluate('book.cell(220,5).note') == '-51.00 - 01/01 - Conta 51 - 01/01'
    page.keyboard.press('Control+z')
    assert page.evaluate('JSON.stringify(book.data.sheets)') == page.evaluate('data=>JSON.stringify(JSON.parse(data).sheets)', original)
    original = page.evaluate('JSON.stringify(book.data)')
    # Dirty editor remains mounted and focused while rows on both sides unload.
    page.evaluate('select(10,5);revealCell(10,5);openCellNotes(10,5)')
    field = page.locator('[data-note-field=value]').first
    field.fill('-123,45')
    page.evaluate("window.draftInput=document.activeElement;window.saveCount=0;document.getElementById('grid').scrollTop=6000")
    page.wait_for_function('()=>gridRowHeaders.get(180)?.isConnected')
    assert field.input_value() == '-123,45'
    assert page.evaluate('document.activeElement===draftInput && draftInput.isConnected')
    assert page.evaluate('saveCount') == 0
    assert page.evaluate('JSON.stringify(book.data)') == original
    # Horizontal tracking translates the panel without changing table layout.
    page.evaluate("document.getElementById('grid').scrollLeft=900")
    page.wait_for_timeout(80)
    assert page.evaluate("getComputedStyle(document.querySelector('.cell-notes-panel')).transform!=='none'")
    assert field.input_value() == '-123,45'
    # Changing font height remeasures rows without disconnecting the draft input.
    page.evaluate('applyStyle({size:24})')
    assert field.input_value() == '-123,45'
    assert page.evaluate('document.activeElement===draftInput && draftInput.isConnected')
    assert page.evaluate('book.cell(10,5).v') == -10
    # Vertical merges stay in the window as complete blocks, including overlaps.
    page.evaluate('cellNotes=null;renderCellEditor();book.sheet.merges.push("E30:E31");render()')
    assert page.evaluate('rowWindow!==null')
    assert page.locator('#grid td[data-r]').count() < 2000
    page.evaluate('revealCell(31,3)')
    assert page.evaluate('gridRowHeaders.get(30).isConnected&&gridRowHeaders.get(31).isConnected')
    assert page.locator('[data-r="30"][data-c="5"]').get_attribute('rowspan')=='2'
    page.evaluate('book.sheet.merges.push("F31:F34");render();revealCell(33,3)')
    assert page.evaluate('[30,31,32,33,34].every(r=>gridRowHeaders.get(r).isConnected)')
    page.evaluate('revealCell(230,3)')
    assert page.evaluate('[30,31,32,33,34].every(r=>!gridRowHeaders.get(r).isConnected)')
    page.evaluate('book.sheet.merges=[];render();book.toggle(4);render(true)')
    assert page.evaluate('rowWindow===null')
    page.evaluate('book.toggle(4);render(true)')
    assert page.evaluate('rowWindow!==null')
    page.locator('#editMode').click()
    # Drag a mounted row far down the sheet, then undo the complete transfer.
    page.evaluate('revealCell(220,3)')
    before_drag = page.evaluate('JSON.stringify(book.data.sheets)')
    source = page.locator('[data-row-index="220"]').bounding_box()
    target = page.locator('[data-row-index="222"]').bounding_box()
    page.mouse.move(source['x']+source['width']/2, source['y']+source['height']/2)
    page.mouse.down()
    page.mouse.move(source['x']+source['width']/2+12, source['y']+source['height']/2, steps=3)
    page.mouse.move(target['x']+target['width']/2, target['y']+target['height']*.9, steps=6)
    page.mouse.up()
    assert page.evaluate('book.cell(222,3).v') == 'Conta 220'
    page.keyboard.press('Control+z')
    assert page.evaluate('JSON.stringify(book.data.sheets)') == before_drag
    assert not errors, errors
    # The shared mobile consultation uses the same window without writing data.
    mobile = browser.new_page(viewport={'width': 412, 'height': 900}, is_mobile=True, has_touch=True)
    mobile.on('pageerror', lambda e: errors.append(str(e)))
    mobile.set_content(html.replace('<html lang="pt-BR">', '<html lang="pt-BR" data-contas-view>', 1))
    mobile.evaluate('data=>loadBook(JSON.parse(data))', original)
    snapshot = mobile.evaluate('JSON.stringify(book.data)')
    assert mobile.evaluate('rowWindow!==null')
    mobile.evaluate("const g=document.getElementById('grid');g.scrollTop=g.scrollHeight")
    mobile.wait_for_function('()=>gridRowHeaders.get(240)?.isConnected')
    mobile.locator('#monthNavigator').select_option('11')
    assert mobile.locator('#monthNavigator').input_value() == '11'
    assert mobile.evaluate('JSON.stringify(book.data)') == snapshot
    assert not errors, errors
    browser.close()
    print('PASS: janela de linhas, altura estável, congelamento, navegação, clipboard, rascunho/foco e mesclagens.')
