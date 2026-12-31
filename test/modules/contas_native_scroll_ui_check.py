"""Flutter wheel payloads and the collapsible action row, using synthetic data."""
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
HTML = (ROOT / 'assets/contas/editor.html').read_text(encoding='utf-8').replace(
    '/*ENGINE*/', (ROOT / 'assets/contas/engine.js').read_text(encoding='utf-8'))

with sync_playwright() as p:
    browser = p.chromium.launch(channel='msedge', headless=True)
    page = browser.new_page(viewport={'width':1400, 'height':850})
    errors = []
    page.on('pageerror', lambda error: errors.append(str(error)))
    page.set_content(HTML.replace('<html lang="pt-BR">', '<html lang="pt-BR" data-contas-native-toolbar>', 1))
    page.evaluate("""()=>{
      window.messages=[];window.chrome={webview:{postMessage:m=>messages.push(m)}};
      window.contasNativePointerBridge=true;
      const s=Contas.Book.emptySheet('2027');s.cells={B4:{v:'-'},C4:{v:'Contas'}};
      s.dimension='A1:AM244';s.panelEnds={4:245};s.panelRowsEnsured=true;s.panelVisibilityMigrated=true;
      s.freezeRows=3;s.freezeCols=4;
      for(let r=5;r<=244;r++){
        s.cells['C'+r]={v:'Conta '+r};
        for(let m=0;m<12;m++)s.cells[Contas.ref(r,5+3*m)]={v:-r};
      }
      s.cells.E5.note='-5.00 - 01/01 - Teste - 01/01';
      loadBook({version:1,sheets:[s],styles:[{}],active:0,settings:{}});
      select(5,5);openCellNotes(5,5);
    }""")
    field = page.locator('[data-note-field=value]').first
    field.fill('-123,45')
    original = page.evaluate('JSON.stringify(book.data)')

    def position():
        page.wait_for_function('()=>wheelMotion===null')
        return page.evaluate('[$("grid").scrollLeft,$("grid").scrollTop]')

    def reset():
        page.evaluate('stopWheelMotion();$("grid").scrollTop=0;$("grid").scrollLeft=0')

    def wheel(dx=0, dy=120, alt=False, shift=False, ctrl=False, meta=False, target=None, scale=1):
        rect = (target or page.locator('#grid')).bounding_box()
        point = {'x':(rect['x']+rect['width']*.5)*scale,
                 'y':(rect['y']+min(140,rect['height']*.5))*scale,
                 'width':1400*scale,'height':850*scale,
                 'deltaX':dx,'deltaY':dy,'altKey':alt,'shiftKey':shift,
                 'ctrlKey':ctrl,'metaKey':meta}
        return page.evaluate('point=>window.contasWheel(point)', point)

    reset()
    assert wheel()
    assert position()==[0,120]
    assert wheel(dy=-120)
    assert position()==[0,0]
    assert wheel(alt=True)
    assert position()==[120,0]
    # Native key state wins over an Alt keyup that never reached the document.
    page.evaluate('wheelAltPressed=true')
    assert wheel()
    assert position()==[120,120]
    assert wheel(dy=-120,alt=True)
    assert position()==[0,120]
    assert wheel(dy=90,shift=True)
    assert position()==[0,210]
    assert wheel(dx=100,dy=0)
    assert position()==[100,210]
    assert not wheel(meta=True)
    assert position()==[100,210]
    reset()
    assert wheel(scale=2)
    assert position()==[0,120]
    assert field.input_value()=='-123,45'

    # Hiding the action row changes only the available viewport, never the table or draft.
    before_height = page.locator('#grid').evaluate('(grid)=>grid.clientHeight')
    page.evaluate('window.keptTable=$("grid").querySelector("table");window.keptField=document.querySelector("[data-note-field=value]");window.keptSelection=JSON.stringify(selection)')
    page.evaluate('window.runContasToolbarAction("toggleWorkspaceActions")')
    assert page.locator('#workspaceControls').is_hidden()
    assert page.locator('#toggleWorkspaceActions').get_attribute('aria-expanded')=='false'
    page.wait_for_function('(height)=>$("grid").clientHeight>height', arg=before_height)
    assert page.evaluate('$("grid").querySelector("table")===keptTable&&document.querySelector("[data-note-field=value]")===keptField')
    assert page.evaluate('JSON.stringify(selection)===keptSelection')
    assert page.evaluate('messages.filter(m=>m.type==="workspaceControls").at(-1).data.visible') is False
    reset()
    assert wheel(dy=75)
    assert position()==[0,75]
    page.evaluate('window.runContasToolbarAction("toggleWorkspaceActions")')
    assert page.locator('#workspaceControls').is_visible()
    page.wait_for_function('(height)=>$("grid").clientHeight===height', arg=before_height)
    assert field.input_value()=='-123,45'

    # Popup scrolling must stay inside the popup, without moving the underlying data.
    page.evaluate('showPanelRowMenu(5,500,250,5)')
    page.get_by_role('menuitem',name='Mais ações da célula',exact=True).click()
    menu = page.locator('.row-context-menu')
    menu.evaluate('(menu)=>{menu.style.maxHeight="160px";menu.scrollTop=0}')
    before_popup = position()
    assert wheel(dy=80,target=menu)
    assert menu.evaluate('(menu)=>menu.scrollTop')>0
    assert position()==before_popup
    page.keyboard.press('Escape')

    page.evaluate("""()=>{
      const d=document.createElement('dialog');d.id='nativeWheelTest';
      const area=document.createElement('div');area.id='nativeWheelArea';area.style.cssText='height:80px;overflow:auto';
      for(let i=0;i<30;i++){const line=document.createElement('p');line.textContent='Linha '+i;area.append(line);}
      d.append(area);document.body.append(d);d.showModal();
    }""")
    assert wheel(dy=60,target=page.locator('#nativeWheelArea'))
    assert page.locator('#nativeWheelArea').evaluate('(area)=>area.scrollTop')>0
    assert position()==before_popup
    page.evaluate('$("nativeWheelTest").close();$("nativeWheelTest").remove()')
    reset()
    field.scroll_into_view_if_needed()
    assert wheel(dy=45,target=field)
    assert position()[1]>0
    assert field.input_value()=='-123,45'
    assert page.evaluate('JSON.stringify(book.data)')==original
    page.evaluate('messages=[]')
    assert wheel(ctrl=True,dy=-120)
    page.wait_for_function('()=>sheetZoom()===110')
    assert wheel(ctrl=True,dy=120)
    page.wait_for_function('()=>sheetZoom()===100')
    assert field.input_value()=='-123,45'
    page.wait_for_timeout(250)
    assert page.evaluate('messages.length>0&&messages.every(m=>m.type==="saveView")')
    # Keyboard from the native toolbar and DOM focus share one sheet zoom.
    page.evaluate('runContasToolbarAction("zoomIn")')
    assert page.evaluate('sheetZoom()')==110
    page.evaluate('runContasToolbarAction("zoomOut")')
    assert page.evaluate('sheetZoom()')==100
    page.keyboard.press('Control+=')
    assert page.evaluate('sheetZoom()')==110
    page.keyboard.press('Control+-')
    assert page.evaluate('sheetZoom()')==100
    assert not errors, errors
    browser.close()
    print('PASS: native vertical/Alt wheel, stale Alt release, both directions, DPI, action row, popups and drafts')
