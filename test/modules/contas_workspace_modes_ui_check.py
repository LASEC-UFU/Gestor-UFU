"""Interaction and transition regression checks using synthetic financial data."""
import json
from pathlib import Path
from playwright.sync_api import sync_playwright, expect

ROOT = Path(__file__).resolve().parents[2]
HTML = (ROOT / 'assets/contas/editor.html').read_text(encoding='utf-8').replace(
    '/*ENGINE*/', (ROOT / 'assets/contas/engine.js').read_text(encoding='utf-8'))
FIXTURE = """()=>{
 const s=Contas.Book.emptySheet('2027');s.cells={};s.dimension='A1:AM264';
 s.panelRowsEnsured=true;s.panelVisibilityMigrated=true;s.freezeRows=3;s.freezeCols=4;
 s.panelEnds={4:84,40:60,84:265};s.panelParents={40:4};s.collapsed=[];
 for(let r=4;r<=264;r++){
  s.cells['C'+r]={v:'Conta '+r};
  for(let m=0;m<12;m++)s.cells[Contas.ref(r,5+3*m)]={v:-r};
 }
 for(const [r,name] of [[4,'Casa'],[40,'Serviços'],[84,'Planejamento']]){
  s.cells['B'+r]={v:'-',presentationColumns:'both'};s.cells['C'+r]={v:name};
 }
 s.cells.E5.note='-5.00 - 01/01 - Compra - 01/01';
 loadBook({version:1,sheets:[s],styles:[{}],active:0,settings:{}});
}"""

with sync_playwright() as p:
    browser=p.chromium.launch(channel='msedge',headless=True)
    page=browser.new_page(viewport={'width':1440,'height':960})
    errors=[]
    page.on('pageerror',lambda e:errors.append(str(e)))
    page.set_content(HTML)
    page.evaluate(FIXTURE)
    assert page.locator('[data-finance-month]').count()==12
    assert page.locator('.month-index').first.inner_text()=='01'
    assert page.locator('[data-col-index="6"]').inner_text()=='Realizado'
    assert page.evaluate('[...rowDomCache.values()].filter(tr=>tr.querySelector(".section-icon")).length')==3
    expect(page.locator('#viewMode')).to_have_attribute('aria-pressed','true')
    assert page.locator('[data-move-handle]').count()==0
    assert page.locator('.finance-card-menu').count()==0
    assert page.locator('#createCard').is_hidden()
    before=page.evaluate('JSON.stringify(book.data)')
    # Block direct, native and keyboard structural paths in the default mode.
    page.evaluate('startCardDrag(5,100,100);startSheetDrag(book.sheet,100,100);moveDraggedEntry(5,84,"inside");actions.panel()')
    assert page.evaluate('cardDrag===null&&sheetDrag===null')
    assert page.evaluate('JSON.stringify(book.data)')==before
    assert not page.locator('#modal').evaluate('(e)=>e.open')
    page.evaluate('select(5,5)')
    page.locator('#contextButton').click()
    assert page.get_by_role('menuitem',name='Editar valor',exact=True).is_visible()
    assert page.get_by_role('menuitem',name='Mover para baixo',exact=True).count()==0
    assert page.get_by_role('menuitem',name='Editar valor',exact=True).locator('kbd').inner_text()=='F2'
    assert page.get_by_role('menuitem',name='Propriedades',exact=True).is_visible()
    page.get_by_role('menuitem',name='Mais ações da célula',exact=True).click()
    assert page.get_by_role('menuitem',name='Copiar mês anterior',exact=True).is_visible()
    page.keyboard.press('End')
    assert page.evaluate('document.activeElement===[...document.querySelectorAll(".row-context-menu button")].filter(el=>el.getClientRects().length).at(-1)')
    page.keyboard.press('Escape')
    assert page.locator('.row-context-menu').count()==0
    page.keyboard.press('Shift+F10')
    assert page.locator('.row-context-menu').count()==1
    page.keyboard.press('ArrowDown')
    assert page.evaluate('document.activeElement.getAttribute("role")==="menuitem"')
    page.keyboard.press('Escape')
    # Both modes retain the data, selection and the exact editor DOM/draft.
    page.evaluate('openCellNotes(5,5)')
    field=page.locator('[data-note-field=value]').first
    field.fill('-123,45')
    page.evaluate('window.draftInput=document.activeElement;window.tableNode=document.querySelector("#grid table");window.rowNode=gridRowHeaders.get(84).parentElement;window.draftRevision=notesRevision')
    page.locator('#editMode').click()
    assert page.locator('[data-move-handle]').count()>0
    assert field.input_value()=='-123,45'
    assert page.evaluate('draftInput.isConnected&&document.querySelector("#grid table")===tableNode')
    page.locator('#viewMode').click()
    assert field.input_value()=='-123,45'
    # Collapsing even the edited row's parent retains the draft, without modal prompts.
    page.locator('[data-r="4"][data-c="2"]').click()
    assert page.locator('#notesDecision[open]').count()==0
    assert page.evaluate('cellNotes.dirty&&cellNotes.lines[0].value==="-123,45"&&notesRevision===draftRevision')
    assert page.evaluate('document.querySelector("#grid table")===tableNode&&gridRowHeaders.get(84).parentElement===rowNode')
    page.locator('[data-r="4"][data-c="2"]').click()
    assert field.input_value()=='-123,45'
    assert page.evaluate('draftInput===document.querySelector("[data-note-field=value]")')
    page.locator('#workspaceControls [data-action=collapse]').click()
    assert page.locator('[data-row-index="5"]').count()==0
    page.locator('#workspaceControls [data-action=expand]').click()
    assert field.input_value()=='-123,45'
    assert page.evaluate('draftInput===document.querySelector("[data-note-field=value]")')
    field.press('Control+Enter')
    assert page.evaluate('book.value(5,5)')==-123.45
    page.evaluate('cellNotes=null;renderCellEditor();select(5,5)')
    # The context menu uses the native rich clipboard bridge in the desktop host.
    page.evaluate("""()=>{window.contasNativeClipboardBridge=true;window.clip=null;
      window.chrome={webview:{postMessage(m){if(m.type==='clipboardWrite')window.clip=m.data;
      if(m.type==='clipboardRead')queueMicrotask(()=>receiveContasClipboard({id:m.data.id,text:clip.text,block:clip.block}));}}};}""")
    page.locator('#contextButton').click()
    page.get_by_role('menuitem',name='Copiar valor',exact=True).click()
    page.evaluate('select(6,8)')
    page.locator('#contextButton').click()
    page.get_by_role('menuitem',name='Colar valor',exact=True).click()
    assert page.evaluate('book.value(6,8)')==-123.45
    assert page.evaluate('book.cell(6,8).note===book.cell(5,5).note')
    page.evaluate('select(5,5);document.getElementById("grid").focus()')
    page.keyboard.press('Control+z')
    assert page.evaluate('book.value(6,8)')==-6, page.evaluate('({value:book.value(6,8),focus:document.activeElement.outerHTML,notice:document.getElementById("notice").textContent})')
    # Genuine drag operation is available only after entering Edição.
    page.locator('#editMode').click()
    original=page.evaluate('JSON.stringify(book.data.sheets)')
    source=page.locator('[data-row-index="5"]').bounding_box()
    target=page.locator('[data-row-index="7"]').bounding_box()
    page.mouse.move(source['x']+source['width']/2,source['y']+source['height']/2)
    page.mouse.down()
    page.mouse.move(source['x']+source['width']/2+15,source['y']+source['height']/2,steps=3)
    page.mouse.move(target['x']+target['width']/2,target['y']+target['height']*.9,steps=5)
    assert page.locator('#cardDropLabel').is_visible()
    page.mouse.up()
    assert page.evaluate('book.cell(7,3).v')=='Conta 5'
    page.keyboard.press('Control+z')
    assert page.evaluate('JSON.stringify(book.data.sheets)')==original
    # Context creation can insert a subsection directly, with hierarchy preserved by the engine.
    page.evaluate('select(4,3)')
    page.locator('#contextButton').click()
    page.get_by_role('menuitem',name='Mais ações da célula',exact=True).click()
    page.get_by_role('menuitem',name='Nova subseção…',exact=True).click()
    page.locator('#fields input[name="name"]').fill('Nova categoria')
    page.locator('#submit').click()
    assert page.evaluate('book.structure().headers.some(r=>book.cell(r,3).v==="Nova categoria"&&book.sheet.panelParents[r]===4)')
    page.evaluate('undoBook()')
    page.locator('#viewMode').click()
    # Time repeated transitions, and ensure stable table/unaffected row identity.
    result=page.evaluate("""()=>{const times=[];const table=document.querySelector('#grid table');
      for(let i=0;i<12;i++){const t=performance.now();toggleCard(4);times.push(performance.now()-t);}
      return {transitions:times.length,medianMs:times.sort((a,b)=>a-b)[6],maxMs:Math.max(...times),
        tableRetained:table===document.querySelector('#grid table'),virtualized:rowWindow!==null,
        mountedCells:document.querySelectorAll('#grid td[data-r]').length};}""")
    assert result['tableRetained'] and result['virtualized']
    assert result['mountedCells']<2200
    page.screenshot(path=str(ROOT/'build/contas-redesign-desktop.png'))
    # Same editing UX and accessible context command with a touch viewport.
    mobile=browser.new_page(viewport={'width':412,'height':900},is_mobile=True,has_touch=True)
    mobile.on('pageerror',lambda e:errors.append(str(e)))
    mobile.set_content(HTML)
    mobile.evaluate(FIXTURE)
    assert mobile.locator('#viewMode').is_visible()
    assert mobile.locator('#contextButton').is_visible()
    assert mobile.evaluate('document.documentElement.scrollWidth<=innerWidth')
    mobile.locator('#contextButton').tap()
    assert mobile.locator('.row-context-menu').is_visible()
    mobile.screenshot(path=str(ROOT/'build/contas-redesign-touch.png'))
    consultation=browser.new_page(viewport={'width':412,'height':900},is_mobile=True,has_touch=True)
    consultation.on('pageerror',lambda e:errors.append(str(e)))
    consultation.set_content(HTML.replace('<html lang="pt-BR">','<html lang="pt-BR" data-contas-view>',1).replace('<script>', '<script type="application/json" id="contasSnapshot">null</script><script>',1))
    consultation.evaluate(FIXTURE)
    snapshot=consultation.evaluate('JSON.stringify(book.data)')
    assert consultation.locator('[data-finance-month]').count()==1
    assert consultation.locator('[data-finance-month="0"]').is_visible()
    consultation.locator('#monthNavigator').select_option('11')
    assert consultation.locator('[data-finance-month]').count()==1
    assert consultation.locator('[data-finance-month="11"]').is_visible()
    assert consultation.locator('[data-finance-month="0"]').count()==0
    consultation.locator('#previousMonth').tap()
    assert consultation.locator('[data-finance-month="10"]').is_visible()
    assert consultation.evaluate('JSON.stringify(book.data)')==snapshot
    # Flutter owns the single native heading and drives the hidden HTML commands.
    native=browser.new_page(viewport={'width':1280,'height':800})
    native.on('pageerror',lambda e:errors.append(str(e)))
    native.set_content(HTML.replace('<html lang="pt-BR">','<html lang="pt-BR" data-contas-native-toolbar>',1))
    native.evaluate(FIXTURE)
    assert native.locator('#viewMode').is_hidden()
    assert native.locator('.finance-navigation').is_hidden()
    native.evaluate('window.modeMessages=[];window.chrome={webview:{postMessage(m){if(m.type==="structureMode")modeMessages.push(m.data.editing);}}}')
    native.evaluate('window.runContasToolbarAction("editMode")')
    assert native.evaluate('modeMessages')==[True]
    assert native.locator('[data-move-handle]').count()>0
    native.evaluate('window.runContasToolbarAction("viewMode")')
    assert native.evaluate('modeMessages')==[True,False]
    assert native.locator('[data-move-handle]').count()==0
    native.evaluate('window.runContasToolbarAction("editMode")')
    native.locator('#createCard').click()
    assert native.locator('#modal').is_visible()
    assert not errors,errors
    print(json.dumps(result))
    print('PASS: modes, contexts, rich clipboard, drafts, drag, annual desktop, monthly Android and native header')
    browser.close()
