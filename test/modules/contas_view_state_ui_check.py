"""Delayed native view saves, visible alignment controls and left-aligned notes."""
import json
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
html = (ROOT/'assets/contas/editor.html').read_text(encoding='utf-8').replace(
    '/*ENGINE*/', (ROOT/'assets/contas/engine.js').read_text(encoding='utf-8'))
with sync_playwright() as p:
    browser = p.chromium.launch(channel='msedge', headless=True)
    page = browser.new_page(viewport={'width':1280, 'height':950})
    errors = []
    page.on('pageerror', lambda error: errors.append(str(error)))
    page.set_content(html.replace('<html lang="pt-BR">', '<html lang="pt-BR" data-contas-native-toolbar>', 1))
    page.evaluate(r"""()=>{
      const s=Contas.Book.emptySheet('2027');s.cells={B4:{v:'-'},C4:{v:'Despesas'}};
      s.dimension='A1:AM304';s.panelRowsEnsured=true;s.panelVisibilityMigrated=true;
      s.freezeRows=3;s.freezeCols=4;s.collapsed=[4];s.merges=[];
      const note=Array.from({length:30},(_,i)=>'-1.00 - 01/01 - Item '+i+' - 01/01').join('\n');
      for(let r=5;r<=304;r++){
        s.cells['C'+r]={v:'Conta '+r};
        for(let m=0;m<12;m++)s.cells[Contas.ref(r,5+3*m)]={v:-30,note,custom:{align:'right'}};
      }
      loadBook({sheets:[s,{...s,name:'2026'}],styles:[{}],active:0,settings:{}});
      window.messages=[];window.chrome={webview:{postMessage(message){messages.push(JSON.parse(JSON.stringify(message)));}}};
      window.original=JSON.stringify(book.sheet.cells);
      setContasAppVersion('1.1.143','144');
    }""")
    assert page.locator('#contasAppVersion').inner_text() == 'v1.1.143 (144)'
    # Include the 200ms save timer and repeated real button clicks, not only render().
    for _ in range(13):
        page.locator('[data-r="4"][data-c="2"] .card-toggle').click()
        page.wait_for_timeout(260)
    messages = page.evaluate('messages')
    assert len(messages) == 13
    assert all(message['type'] == 'saveView' for message in messages)
    assert max(len(json.dumps(message)) for message in messages) < 2000
    assert page.evaluate('JSON.stringify(book.sheet.cells)===original')
    assert page.locator('#formulaBar').is_hidden()
    for action in ['alignLeft', 'alignCenter', 'alignRight']:
        assert page.locator(f'[data-action="{action}"]').is_visible()
    # Formatting and selection actions share one row and the same collapse control.
    page.evaluate('runContasToolbarAction("inspectorButton")')
    assert page.locator('#formulaBar [data-action="alignLeft"]').is_visible()
    formula = page.locator('#formulaBar').bounding_box()
    actions = page.locator('#workspaceControls').bounding_box()
    assert abs(formula['y'] + formula['height']/2 - actions['y'] - actions['height']/2) < 2
    for button in page.locator('#workspaceControls button:visible').all():
        assert button.locator('svg').count() == 1
        assert button.get_attribute('aria-label')
        assert button.get_attribute('data-tooltip')
        assert button.evaluate('(el)=>[...el.childNodes].filter(n=>n.nodeType===Node.TEXT_NODE).every(n=>!n.textContent.trim())')
    page.locator('#contextButton').hover()
    page.locator('#hoverTooltip').wait_for(state='visible')
    assert 'Shift+F10' in page.locator('#hoverTooltip').inner_text()
    page.evaluate('window.keptToolbar=$("workspaceActionBar");window.keptFormula=$("formula");window.keptBarSelection=JSON.stringify(selection);runContasToolbarAction("toggleWorkspaceActions")')
    assert page.locator('#workspaceActionBar').is_hidden()
    assert page.locator('#formulaBar').is_hidden()
    assert page.locator('#workspaceControls').is_hidden()
    page.evaluate('runContasToolbarAction("toggleWorkspaceActions")')
    assert page.locator('#formulaBar').is_visible()
    assert page.locator('#workspaceControls').is_visible()
    assert page.evaluate('$("workspaceActionBar")===keptToolbar&&$("formula")===keptFormula&&JSON.stringify(selection)===keptBarSelection')
    page.screenshot(path=str(ROOT/'build/contas-unified-action-bar.png'))
    page.set_viewport_size({'width':390, 'height':844})
    assert page.locator('#workspaceActionBar').evaluate('(el)=>el.getBoundingClientRect().right<=innerWidth')
    page.locator('#workspaceControls [data-action="collapse"]').click()
    assert page.evaluate('book.sheet.collapsed.includes(4)')
    page.locator('#workspaceControls [data-action="expand"]').click()
    assert page.evaluate('!book.sheet.collapsed.includes(4)')
    page.set_viewport_size({'width':1280, 'height':950})
    page.evaluate('runContasToolbarAction("inspectorButton")')
    page.evaluate('select(5,5);revealCell(5,5)')
    for action, alignment in [('alignLeft','left'), ('alignCenter','center'), ('alignRight','right')]:
        page.locator(f'[data-action="{action}"]').click()
        assert page.locator('[data-r="5"][data-c="5"]').evaluate('(td)=>getComputedStyle(td).textAlign') == alignment
    page.evaluate('select(5,3)')
    page.locator('[data-action="alignCenter"]').click()
    assert page.locator('[data-r="5"][data-c="3"]').evaluate('(td)=>getComputedStyle(td).textAlign') == 'center'
    page.locator('[data-r="5"][data-c="5"]').hover()
    page.locator('#cellNoteTooltip').wait_for(state='visible')
    assert page.locator('#cellNoteTooltip > div').evaluate_all('(nodes)=>nodes.every(n=>getComputedStyle(n).textAlign==="left")')
    page.evaluate('openCellNotes(5,5)')
    panel = page.locator('.cell-notes-panel')
    assert panel.locator('[data-note-field=value]').first.evaluate('(el)=>getComputedStyle(el).textAlign') == 'left'
    assert panel.locator('[data-note-field=description]').first.evaluate('(el)=>getComputedStyle(el).textAlign') == 'left'
    panel.get_by_role('group', name='Alinhamento da célula').get_by_role('radio', name='Centralizado').locator('..').click()
    assert panel.locator('[data-note-field=description]').first.evaluate('(el)=>getComputedStyle(el).textAlign') == 'left'
    assert page.evaluate('messages.some(m=>m.type==="save")')  # Edits still save the financial snapshot.
    mobile = browser.new_page(viewport={'width':412, 'height':900})
    mobile.set_content(html.replace('<html lang="pt-BR">', '<html lang="pt-BR" data-contas-view>', 1).replace('<script>', '<script type="application/json" id="contasSnapshot">null</script><script>', 1))
    assert mobile.locator('.alignment-tools').is_hidden()
    assert not errors, errors
    browser.close()
print('PASS: repeated compact view saves, visible value/text alignment, left notes, runtime version and read-only consultation')
