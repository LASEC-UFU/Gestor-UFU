"""Monthly value/note propagation with preview, cancellation and one-step undo."""
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
HTML = (ROOT / 'assets/contas/editor.html').read_text(encoding='utf-8').replace(
    '/*ENGINE*/', (ROOT / 'assets/contas/engine.js').read_text(encoding='utf-8'))

with sync_playwright() as p:
    browser = p.chromium.launch(channel='msedge', headless=True)
    page = browser.new_page(viewport={'width':1440, 'height':1000})
    errors = []
    page.on('pageerror', lambda error: errors.append(str(error)))
    page.set_content(HTML.replace('<html lang="pt-BR">', '<html lang="pt-BR" data-contas-native-toolbar>', 1))

    def fixture(notes=False, duplicate=False):
        page.evaluate("""([notes,duplicate])=>{
          const s=Contas.Book.emptySheet('2027');s.cells={C7:{v:'Conta'},C8:{v:'Base'},E7:{v:10},H7:{v:20},K7:{v:30},E8:{v:100},H8:{v:101},AL8:{v:111}};
          s.dimension='A1:AM9';s.panelRowsEnsured=true;s.panelVisibilityMigrated=true;s.collapsed=[];s.merges=[];
          loadBook({version:1,sheets:[s,{...JSON.parse(JSON.stringify(s)),name:'2028'}],styles:[{}],active:0,settings:{}});
          if(notes){book.applyAnnotatedValue(7,5,'10.00 - 01/01 - Internet - 01/01\\n5.00 - 01/01 - Outro - 01/01');
            book.applyAnnotatedValue(7,8,duplicate?'12.00 - 01/02 - Internet - 01/01\\n13.00 - 02/02 - Internet - 01/01':'12.00 - 03/02 - Internet - 01/01\\n99.00 - 08/02 - Outro - 01/01');
            book.applyAnnotatedValue(7,11,'7.00 - 01/03 - Outro - 01/01');render();}
          openCellNotes(7,5);window.snapshotBefore=JSON.stringify(book.data);
        }""", [notes, duplicate])

    def preview():
        page.get_by_role('button', name='Aplicar mudanças aos próximos meses', exact=True).click()

    fixture()
    field = page.locator('[data-note-field=value]').first
    field.fill('42')
    preview()
    modal = page.locator('#futureMonthsPreview')
    assert modal.is_visible()
    assert modal.locator('tbody tr').count() == 11
    assert page.evaluate('JSON.stringify(book.data)===snapshotBefore')
    modal.get_by_role('button', name='Cancelar', exact=True).click()
    assert field.input_value() == '42'
    assert page.evaluate('JSON.stringify(book.data)===snapshotBefore')
    preview()
    modal.screenshot(path=str(ROOT / 'build/contas-future-months-preview.png'))
    modal.get_by_role('button', name='Aplicar em 11 meses', exact=True).click()
    assert modal.is_hidden()
    assert page.evaluate('Array.from({length:12},(_,m)=>book.value(7,5+3*m)).every(v=>v===42)')
    assert page.evaluate('book.value(7,5,book.data.sheets[1])') == 10
    page.keyboard.press('Control+z')
    assert page.evaluate('JSON.stringify(book.data.sheets)===JSON.stringify(JSON.parse(snapshotBefore).sheets)')

    # A normal save and closing/reopening the editor retain the specific delta.
    fixture(notes=True)
    page.locator('[data-note-field=value]').first.fill('20')
    page.locator('.cell-notes-panel').get_by_role('button', name='Salvar', exact=True).click()
    assert page.evaluate('book.value(7,5)') == 25
    page.locator('.cell-notes-panel').get_by_role('button', name='Fechar', exact=True).click()
    page.evaluate('openCellNotes(7,5)')
    preview()
    assert 'inserida' in modal.inner_text()
    modal.get_by_role('button', name='Aplicar em 11 meses', exact=True).click()
    assert page.evaluate('book.value(7,8)') == 119
    assert page.evaluate('book.value(7,11)') == 27
    assert '99.00 - 08/02 - Outro' in page.evaluate('book.cell(7,8).note')
    assert '20.00 - 01/03 - Internet' in page.evaluate('book.cell(7,11).note')
    page.keyboard.press('Control+z')
    assert page.evaluate('book.value(7,5)') == 25
    assert page.evaluate('book.value(7,8)') == 111

    fixture(notes=True, duplicate=True)
    page.locator('[data-note-field=value]').first.fill('20')
    preview()
    assert modal.is_hidden()
    assert 'Mais de uma anotação' in page.locator('#notice').inner_text()
    assert page.evaluate('JSON.stringify(book.data)===snapshotBefore')

    fixture()
    page.locator('[data-note-field=value]').first.fill('=base.janeiro.previsto')
    preview()
    modal.get_by_role('button', name='Aplicar em 11 meses', exact=True).click()
    assert page.evaluate('book.value(7,8)') == 101
    assert page.evaluate('book.value(7,38)') == 111
    assert page.evaluate('book.displayNamedFormula(book.cell(7,38).f)') == 'base.dezembro.previsto'
    page.evaluate('cellNotes=null;renderCellEditor();openCellNotes(7,38)')
    assert page.get_by_role('button', name='Aplicar mudanças aos próximos meses', exact=True).is_disabled()
    assert not errors, errors
    browser.close()
    print('PASS: future months preview, cancel, dirty/save/reopen, selective notes, insertion, formulas, duplicate guard and undo')
