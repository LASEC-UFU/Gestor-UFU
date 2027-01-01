"""Direct section-header configuration, using synthetic financial data only."""
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
HTML = (ROOT / 'assets/contas/editor.html').read_text(encoding='utf-8').replace(
    '/*ENGINE*/', (ROOT / 'assets/contas/engine.js').read_text(encoding='utf-8'))

with sync_playwright() as p:
    browser = p.chromium.launch(channel='msedge', headless=True)
    page = browser.new_page(viewport={'width':1440, 'height':950})
    errors = []
    page.on('pageerror', lambda error: errors.append(str(error)))
    page.set_content(HTML.replace('<html lang="pt-BR">', '<html lang="pt-BR" data-contas-native-toolbar>', 1))
    page.evaluate("""()=>{
      const s=Contas.Book.emptySheet('2027');s.cells={
        B4:{v:'-'},C4:{v:'Casa'},E4:{f:'SUM(E5:E6)'},F4:{f:'SUM(F5:F6)'},
        C5:{v:'Aluguel'},E5:{v:-100},C6:{v:'Internet'},E6:{v:-20}};
      s.dimension='A1:AM6';s.panelRowsEnsured=true;s.panelVisibilityMigrated=true;
      s.panelEnds={4:7};s.collapsed=[];
      loadBook({version:1,sheets:[s],styles:[{}],active:0,settings:{}});
    }""")

    def open_menu():
        page.get_by_role('button', name='Opções da seção Casa', exact=True).click()
        return page.get_by_role('menu', name='Opções da seção Casa', exact=True)

    def choose(group, label):
        open_menu().get_by_role('group', name=group, exact=True).get_by_role(
            'menuitemradio', name=label, exact=True).click()

    assert page.locator('#viewMode').get_attribute('aria-pressed') == 'true'
    menu = open_menu()
    assert menu.get_by_role('group', name='Valores no cabeçalho por mês').is_visible()
    assert menu.get_by_role('group', name='Tipo da seção').get_by_role(
        'menuitemradio', name='Única — todas as linhas juntas').get_attribute('aria-checked') == 'true'
    page.keyboard.press('Escape')
    assert page.locator('#cardHeaderMenu').count() == 0
    assert page.get_by_role('button', name='Opções da seção Casa').get_attribute('aria-expanded') == 'false'
    choose('Tipo da seção', 'Previsto / Realizado — áreas separadas')
    assert page.evaluate('book.cardModel(4).type') == 'dual'
    assert page.locator('#editMode').get_attribute('aria-pressed') == 'true'
    page.evaluate("""()=>{
      const row=book.directCardRows(4).find(r=>book.cardArea(r,4)==='actual');
      book.edit(row,6,-80);book.reset();render();
      window.totalsBefore=[book.value(4,5),book.value(4,6)];
    }""")
    choose('Área visível', 'Realizado')
    assert page.evaluate('book.cardModel(4).view') == 'actual'
    assert open_menu().get_by_role('group', name='Área visível').get_by_role(
        'menuitemradio', name='Realizado', exact=True).get_attribute('aria-checked') == 'true'
    page.keyboard.press('Escape')
    choose('Área visível', 'Previsto')
    assert page.evaluate('book.cardModel(4).view') == 'planned'
    choose('Valores no cabeçalho por mês', 'Dois valores — Previsto e Realizado')
    assert page.evaluate('book.cell(4,2).presentationHeaderColumns') == 'both'
    choose('Valores dos itens por mês', 'Um valor — Previsto')
    assert page.evaluate('book.cell(4,2).presentationColumns') == 'planned'
    assert page.locator('[data-r="4"][data-c="5"]').is_visible()
    assert page.locator('[data-r="4"][data-c="6"]').is_visible()
    choose('Valores no cabeçalho por mês', 'Um valor — área aberta')
    assert page.evaluate('book.cell(4,2).presentationHeaderColumns') == 'active'
    assert page.evaluate('JSON.stringify([book.value(4,5),book.value(4,6)])===JSON.stringify(totalsBefore)')
    choose('Valores no cabeçalho por mês', 'Um valor — Realizado')
    page.evaluate('undoBook()')
    assert page.evaluate('book.cell(4,2).presentationHeaderColumns') == 'active'
    # A separate, discoverable reference can be pasted into an ordinary account.
    page.evaluate("""()=>{
      book.now=()=>new Date(2027,0,15);select(5,5);
      window.contasNativeClipboardBridge=true;window.referenceClipboard='';
      window.chrome={webview:{postMessage(message){
        if(message.type==='clipboardWrite')referenceClipboard=message.data.text;
        if(message.type==='clipboardRead')queueMicrotask(()=>receiveContasClipboard({id:message.data.id,text:referenceClipboard}));
      }}};
    }""")
    open_menu().get_by_role('menuitem', name='Copiar referência automática de Janeiro', exact=True).click()
    assert page.evaluate('referenceClipboard') == "='2027'!casa.janeiro.automatico"
    page.evaluate('select(5,8);requestNativeClipboard()')
    page.wait_for_function('()=>book.cell(5,8).f?.includes("AUTOMATICO")')
    assert page.evaluate('book.value(5,8)') == -120
    page.evaluate('window.tableBeforeCalendar=$("grid").querySelector("table");book.now=()=>new Date(2027,1,1);refreshContasAutomaticReferences()')
    assert page.evaluate('book.value(5,8)') == -80
    assert '80,00' in page.locator('[data-r="5"][data-c="8"]').inner_text()
    assert page.evaluate('$("grid").querySelector("table")===tableBeforeCalendar')
    assert page.evaluate('JSON.stringify([book.value(4,5),book.value(4,6)])===JSON.stringify(totalsBefore)')
    page.locator('[data-r="4"] .card-header-options').focus()
    page.keyboard.press('Enter')
    assert page.locator('#cardHeaderMenu').is_visible()
    page.keyboard.press('ArrowDown')
    assert page.evaluate('document.activeElement.getAttribute("role")') == 'menuitemradio'
    page.keyboard.press('Escape')
    page.locator('[data-r="4"][data-c="2"]').click()
    assert page.locator('[data-row-index="5"]').count() == 0
    page.locator('[data-r="4"][data-c="2"]').click()
    assert page.locator('[data-row-index="5"]').is_visible()
    page.evaluate('setStructureMode(false)')
    menu = open_menu()
    menu.screenshot(path=str(ROOT / 'build/contas-section-header-menu.png'))
    assert page.evaluate("""()=>{const r=document.querySelector('.card-header-options').getBoundingClientRect();return openContasCellEditorAt({x:r.left+r.width/2,y:r.top+r.height/2,width:innerWidth,height:innerHeight});}""") is False
    page.keyboard.press('Escape')
    page.evaluate('openCellNotes(5,5)')
    field = page.locator('[data-note-field=value]').first
    field.fill('-999')
    choose('Valores no cabeçalho por mês', 'Dois valores — Previsto e Realizado')
    assert page.locator('#notesDecision').is_visible()
    page.locator('#notesDecision').get_by_role('button', name='Cancelar', exact=True).click()
    assert page.evaluate('book.cell(4,2).presentationHeaderColumns') == 'active'
    assert field.input_value() == '-999'
    assert page.locator('#notesDecision[open]').count() == 0
    assert not errors, errors
    browser.close()
    print('PASS: section header menu, areas, one/two values, current state, undo and keyboard')
