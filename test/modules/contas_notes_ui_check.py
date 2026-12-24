"""Synthetic Edge UI checks for cell-specific notes, without app/user data."""
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
html = (ROOT / 'assets/contas/editor.html').read_text(encoding='utf-8').replace(
    '/*ENGINE*/', (ROOT / 'assets/contas/engine.js').read_text(encoding='utf-8'))

with sync_playwright() as p:
    browser = p.chromium.launch(channel='msedge', headless=True)
    page = browser.new_page(viewport={'width': 1500, 'height': 900})
    errors = []
    page.on('pageerror', lambda e: errors.append(str(e)))
    page.set_content(html)
    page.locator('[data-action=new]').click()
    ROW = page.evaluate("""() => {
      const first = book.addPanel('Teste', ['Outros', 'Fórmula'], '#ffffff', '#172033')+1;window.noteTestRow=first;
      book.edit(first,11,150,'100,00 - 01/03 - Compra parcelada - 04/11\n50,00 - 01/03 - Avulso - 01/01');
      book.edit(first,14,77,'Outro mês');
      book.edit(first+1,11,'=SUM(K'+first+')*2','Nota da fórmula');render();return first;
    }""".replace("04/11\n50", "04/11\\n50"))
    output = ROOT / 'build/notes-ui'
    output.mkdir(parents=True, exist_ok=True)
    original_dimension = page.evaluate('book.sheet.dimension')
    original_rows = page.locator('#grid table tr').count()

    def cell(row=ROW, col=11):
        target = page.locator(f'[data-r="{row}"][data-c="{col}"]')
        target.scroll_into_view_if_needed()
        return target

    def open_notes(row=ROW, col=11):
        cell(row, col).dblclick()

    cell().hover()
    page.wait_for_timeout(400)
    tip = page.locator('#cellNoteTooltip')
    assert tip.is_visible()
    assert tip.locator('.cell-note-address').inner_text() == f'K{ROW}'
    assert tip.locator('.cell-note-address').evaluate('(el)=>getComputedStyle(el).textAlign') == 'center'
    assert 'Compra parcelada' in tip.inner_text()
    page.screenshot(path=str(output / 'caixa-anotacao.png'))
    assert cell().get_attribute('title') is None
    page.mouse.move(10, 5)
    assert not tip.is_visible()
    open_notes()
    if page.locator('.cell-notes-detail').count()==0: page.keyboard.press('F2')
    assert page.locator('.cell-notes-detail').get_attribute('data-note-cell') == f'K{ROW}'
    assert page.locator('#grid table tr').count() == original_rows + 1
    assert page.locator('.cell-notes-line').count() == 2
    for label in ['Valor ou fórmula', 'Descrição', 'Parcela', 'Total']:
        assert page.locator('.cell-notes-panel').get_by_text(label, exact=True).count() == 1
    assert page.locator('.cell-notes-panel input[data-note-field=installment]').first.input_value() == '4'
    assert page.locator('.cell-notes-panel input[data-note-field=total]').first.input_value() == '11'
    assert page.locator('.cell-notes-panel input[type=date]').count() == 0
    assert 'Outro mês' not in page.locator('.cell-notes-panel').inner_text()

    page.locator('[data-note-field=value]').first.fill('120,00')
    page.locator('.cell-notes-panel').get_by_role('button', name='Salvar', exact=True).click()
    assert page.evaluate('book.value(noteTestRow,11)') == 170
    assert page.evaluate('book.value(noteTestRow,14)') == 77
    assert page.evaluate('book.cell(noteTestRow+1,11).f') == f'SUM(K{ROW})*2'
    assert page.evaluate('book.sheet.dimension') == original_dimension
    assert page.evaluate('book.cell(noteTestRow,11).note').startswith('120.00 - 01/03')
    assert page.get_by_role('button', name='Salvar e somar nesta célula').count() == 0
    assert page.evaluate('book.value(noteTestRow,14)') == 77
    page.locator('[data-action=undo]').click()
    assert page.evaluate('book.value(noteTestRow,11)') == 150
    page.locator('[data-action=redo]').click()
    assert page.evaluate('book.value(noteTestRow,11)') == 170

    page.screenshot(path=str(output / 'anotacoes-inline.png'))
    # Selection closes the prior editor; F2 explicitly opens the selected note.
    cell(ROW,14).click()
    if page.locator('.cell-notes-detail').count()==0: page.keyboard.press('F2')
    assert page.locator('.cell-notes-detail').get_attribute('data-note-cell') == f'N{ROW}'
    assert page.locator('[data-note-field=raw]').input_value() == 'Outro mês'
    cell(ROW,12).click()
    if page.locator('.cell-notes-detail').count()==0: page.keyboard.press('F2')
    assert page.locator('.cell-notes-detail').get_attribute('data-note-cell') == f'L{ROW}'
    assert page.evaluate('selection') == [ROW,12]
    open_notes()
    cell(ROW-1,2).click()
    assert page.locator('.cell-notes-detail').count() == 0
    assert page.evaluate('book.sheet.collapsed.includes(noteTestRow-1)')
    cell(ROW-1,2).click()
    assert not page.evaluate('book.sheet.collapsed.includes(noteTestRow-1)')
    open_notes()
    page.locator('[data-note-field=description]').first.fill('Rascunho preservado')
    cell(ROW,14).click()
    assert page.locator('#notesDecision').is_visible()
    assert page.evaluate('selection') == [ROW,11]
    page.locator('#notesDecision [data-note-decision=cancel]').click()
    if page.locator('.cell-notes-detail').count()==0: page.keyboard.press('F2')
    assert page.locator('.cell-notes-detail').get_attribute('data-note-cell') == f'K{ROW}'
    assert page.locator('[data-note-field=description]').first.input_value() == 'Rascunho preservado'
    cell(ROW,14).click()
    page.locator('#notesDecision [data-note-decision=discard]').click()
    assert 'Rascunho preservado' not in page.evaluate('book.cell(noteTestRow,11).note')
    if page.locator('.cell-notes-detail').count()==0: page.keyboard.press('F2')
    assert page.locator('.cell-notes-detail').get_attribute('data-note-cell') == f'N{ROW}'
    # Save before selecting an empty cell, then save before another note.
    page.locator('[data-note-field=raw]').fill('Nota salva ao sair')
    cell(ROW,12).click()
    page.locator('#notesDecision [data-note-decision=save]').click()
    if page.locator('.cell-notes-detail').count()==0: page.keyboard.press('F2')
    assert page.locator('.cell-notes-detail').get_attribute('data-note-cell') == f'L{ROW}'
    assert page.evaluate('book.cell(noteTestRow,14).note').endswith('Nota salva ao sair')
    open_notes()
    page.locator('[data-note-field=description]').first.fill('Salvo ao trocar')
    cell(ROW,14).click()
    page.locator('#notesDecision [data-note-decision=save]').click()
    assert 'Salvo ao trocar' in page.evaluate('book.cell(noteTestRow,11).note')
    if page.locator('.cell-notes-detail').count()==0: page.keyboard.press('F2')
    assert page.locator('.cell-notes-detail').get_attribute('data-note-cell') == f'N{ROW}'
    page.locator('[data-note-field=raw]').fill('Descartar para célula vazia')
    cell(ROW,12).click()
    page.locator('#notesDecision [data-note-decision=discard]').click()
    if page.locator('.cell-notes-detail').count()==0: page.keyboard.press('F2')
    assert page.locator('.cell-notes-detail').get_attribute('data-note-cell') == f'L{ROW}'
    assert page.evaluate('book.cell(noteTestRow,14).note').endswith('Nota salva ao sair')
    open_notes()
    page.locator('[data-note-field=description]').first.fill('Não fechar')
    page.get_by_role('button', name='Fechar', exact=True).click()
    page.locator('#notesDecision [data-note-decision=discard]').click()

    open_notes(ROW,14)
    page.locator('[data-note-field=raw]').fill('<img src=x onerror="window.bad=1">\nObservação livre')
    page.locator('[data-note-field=raw]').press('Control+Enter')
    assert page.evaluate('book.value(noteTestRow,14)') == 77
    page.get_by_role('button', name='Fechar', exact=True).click()
    cell(ROW,14).hover()
    page.wait_for_timeout(400)
    assert tip.is_visible()
    assert '<img' in tip.inner_text()
    assert tip.locator('img').count() == 0
    assert page.evaluate('window.bad') is None
    bounds = tip.bounding_box()
    assert bounds['x'] >= 0 and bounds['x']+bounds['width'] <= 1500
    assert bounds['y'] >= 0 and bounds['y']+bounds['height'] <= 900

    open_notes(ROW+1,11)
    assert page.get_by_role('button', name='Salvar e somar nesta célula').count() == 0
    page.locator('[data-note-field=raw]').fill('Fórmula preservada')
    page.locator('[data-note-field=raw]').press('Control+Enter')
    assert page.evaluate('book.cell(noteTestRow+1,11).f') == f'SUM(K{ROW})*2'
    page.get_by_role('button', name='Fechar', exact=True).click()

    open_notes()
    page.locator('[data-note-field=total]').first.fill('2')
    cell(ROW,12).click()
    page.locator('#notesDecision [data-note-decision=save]').click()
    if page.locator('.cell-notes-detail').count()==0: page.keyboard.press('F2')
    assert page.locator('.cell-notes-detail').get_attribute('data-note-cell') == f'K{ROW}'
    assert page.evaluate('selection') == [ROW,11]
    assert 'Confira' in page.locator('#notice').inner_text()
    assert '04/11' in page.evaluate('book.cell(noteTestRow,11).note')
    page.locator('[data-note-field=total]').first.fill('11')
    page.locator('[data-note-field=description]').first.press('Enter')
    assert page.evaluate("document.activeElement.closest('.cell-notes-line').dataset.noteIndex") == '1'
    page.get_by_role('button', name='Adicionar linha', exact=True).click()
    page.locator('[data-note-field=value]').last.fill('10,00')
    page.locator('[data-note-field=description]').last.fill('Linha nova')
    before_save_count = page.locator('.cell-notes-line').count()
    page.locator('[data-note-field=description]').last.press('Control+Enter')
    assert page.locator('.cell-notes-line').count() == before_save_count
    assert page.locator('#notice').is_hidden()
    assert 'Linha nova' in page.evaluate('book.cell(noteTestRow,11).note')
    assert page.evaluate('book.value(noteTestRow,11)') == 180
    page.evaluate("mutate(()=>book.edit(noteTestRow,14,88))")
    page.locator('[data-note-field=description]').first.fill('Não sobrescrever')
    page.evaluate("mutate(()=>book.edit(noteTestRow,14,99))")
    page.locator('.cell-notes-panel').get_by_role('button', name='Salvar', exact=True).click()
    assert 'planilha mudou' in page.locator('#notice').inner_text().lower()
    assert 'Não sobrescrever' not in page.evaluate('book.cell(noteTestRow,11).note')
    before_delete=page.evaluate('JSON.stringify(book.data)')
    page.locator('[data-action=deletePanel]').click()
    assert 'Teste' in page.locator('#panelDeleteDialog').inner_text()
    page.locator('#panelDeleteDialog').get_by_role('button',name='Cancelar',exact=True).click()
    assert page.evaluate('JSON.stringify(book.data)') == before_delete
    page.locator('[data-action=deletePanel]').click()
    page.locator('#panelDeleteDialog').get_by_role('button',name='Excluir card inteiro',exact=True).click()
    assert not page.evaluate('Object.values(book.sheet.cells).some(c=>c.v==="Teste")')
    assert page.locator('.cell-notes-detail').count() == 0
    page.locator('[data-action=undo]').click()
    assert page.evaluate('JSON.stringify(book.data)') == before_delete
    assert not errors, errors
    output = ROOT / 'build/notes-ui'
    output.mkdir(parents=True, exist_ok=True)
    page.screenshot(path=str(output / 'conflito-protegido.png'))
    # Preview evaluates formulas without changing the saved note or showing the expression.
    page.evaluate(r'''() => {
      window.previewRow = book.addPanel('Resumo', ['Componentes'], '#ffffff', '#172033')+1;
      book.edit(previewRow,5,-10);book.edit(previewRow+1,5,-20);
      window.previewNote = '=SUM(E'+previewRow+':E'+(previewRow+1)+') - 01/01 - Descontos UFU - 01/01\n'
        +'=SUMIF(E'+previewRow+':E'+(previewRow+1)+',"<0",E'+previewRow+':E'+(previewRow+1)+') - 01/01 - Despesas Crédito - 01/01\n'
        +'-30.00 - 01/01 - Despesas Débito - 01/01\n-40.00 - 01/01 - Jayne - 02/03';
      book.edit(previewRow,8,'=-110',previewNote);render();
    }''')
    preview_row = page.evaluate('previewRow')
    cell(preview_row,8).hover()
    page.wait_for_timeout(400)
    preview = tip.inner_text().replace('\u00a0', ' ')
    assert preview.splitlines() == [f'H{preview_row}', '-R$ 30,00 — Descontos UFU',
        '-R$ 30,00 — Despesas Crédito', '-R$ 30,00 — Despesas Débito', '-R$ 40,00 — Jayne · 2/3']
    assert 'SUMIF' not in preview and '01/01' not in preview
    assert tip.bounding_box()['height'] < 160
    assert page.evaluate('book.cell(previewRow,8).note===previewNote')
    page.screenshot(path=str(output / 'previa-resumo-formulas.png'))
    page.mouse.move(10,5)
    page.evaluate('book.edit(previewRow,5,-15);render()')
    cell(preview_row,8).hover()
    page.wait_for_timeout(400)
    assert '-R$ 35,00' in tip.inner_text().replace('\u00a0', ' ')
    assert page.evaluate('book.cell(previewRow,8).note===previewNote')
    assert not errors, errors
    browser.close()
    print('PASS: hover, menu, edição inline, isolamento, fórmulas, soma explícita, undo/redo, teclado, rascunho, conflito e texto seguro.')
