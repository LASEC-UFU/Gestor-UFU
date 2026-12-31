from contas_ui_helpers import click_action
"""Cards exclusivos e indicação de área, com dados sintéticos."""
from pathlib import Path
from playwright.sync_api import sync_playwright
ROOT=Path(__file__).resolve().parents[2]
html=(ROOT/'assets/contas/editor.html').read_text(encoding='utf-8').replace('/*ENGINE*/',(ROOT/'assets/contas/engine.js').read_text(encoding='utf-8'))
with sync_playwright() as p:
    browser=p.chromium.launch(channel='msedge',headless=True)
    page=browser.new_page(viewport={'width':1500,'height':1000})
    errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
    page.set_content(html);click_action(page, 'new')
    page.locator('#editMode').click()
    header=page.evaluate("""()=>{window.h=book.addPanel('Despesas do Mês',['Crédito','Débito'],'#000000','#ffffff');book.edit(h+1,5,-30);book.edit(h+2,5,-40);render();return h;}""")
    def cell(r,c):return page.locator(f'#grid [data-r="{r}"][data-c="{c}"]')
    def menu():cell(header,3).click(button='right')
    def radio(group, value):
        return page.locator('#modal').get_by_role('group',name=group,exact=True).locator(f'input[type=radio][value="{value}"]')
    def choose(group, value):
        option=radio(group,value)
        option.locator('..').click()
        assert option.is_checked()
    menu();page.get_by_role('menuitem',name='Tipo do card…',exact=True).click()
    assert page.locator('#modal select').count()==0
    page.evaluate('window.contasNativePointerBridge=true')
    radio('Organização das linhas','single').press('ArrowRight')
    assert radio('Organização das linhas','dual').is_checked()
    choose('Totais da linha principal','planned')
    choose('Colunas dos itens por mês','actual')
    page.get_by_role('button',name='Cancelar',exact=True).click()
    assert page.evaluate('book.cardModel(h)===undefined && book.cell(h,2).presentationColumns===undefined')
    menu();page.get_by_role('menuitem',name='Tipo do card…',exact=True).click()
    assert radio('Organização das linhas','single').is_checked()
    assert radio('Totais da linha principal','follow').is_checked()
    assert radio('Colunas dos itens por mês','original').is_checked()
    choose('Organização das linhas','dual');page.locator('#form button[type=submit]').click()
    page.evaluate('window.contasNativePointerBridge=false')
    assert page.evaluate('book.value(h,5)')==-70
    assert page.evaluate('book.value(h,6)')==0
    assert cell(header+1,3).is_visible()
    assert page.locator('#cardAreaMenu').count()==0
    assert page.evaluate('book.cardModel(h).view')=='planned'
    assert cell(header+1,3).inner_text()=='Crédito'
    assert cell(header+3,3).count()==0
    assert 'area-planned' in cell(header+1,5).get_attribute('class')
    assert 'area-planned' in cell(header+1,6).get_attribute('class')
    cell(header+1,6).click();assert page.locator('#formula').get_attribute('readonly') is None
    cell(header+1,5).click();assert 'area-planned' in page.locator('[data-col-index="5"]').get_attribute('class')
    menu();page.get_by_role('menuitem',name='Abrir Realizado',exact=True).click()
    actual=header+3
    assert cell(header+1,3).count()==0
    assert cell(actual,3).count()==1
    assert 'area-actual' in cell(actual,6).get_attribute('class')
    assert 'area-actual' in cell(actual,5).get_attribute('class')
    assert 'Realizado' in cell(header,3).inner_text()
    cell(actual,6).dblclick();page.locator('[data-note-field=value]').first.fill('-15,50');page.locator('.cell-notes-panel').get_by_role('button',name='Salvar',exact=True).click()
    assert page.evaluate('book.value(h,6)')==-15.5
    assert page.evaluate('book.value(h,5)')==-70
    cell(header,2).click();assert cell(actual,3).count()==0
    cell(header,2).click()
    assert cell(actual,3).count()==0
    cell(header+1,5).dblclick();page.locator('[data-note-field=value]').first.fill('-42')
    menu()
    assert page.locator('#notesDecision').is_visible()
    page.locator('#notesDecision').get_by_role('button',name='Cancelar',exact=True).click()
    assert page.evaluate('book.cardModel(h).view')=='planned'
    page.keyboard.press('Escape');page.locator('#notesDecision').get_by_role('button',name='Não salvar',exact=True).click()
    menu();page.get_by_role('menuitem',name='Tipo do card…',exact=True).click();choose('Organização das linhas','single');page.locator('#form button[type=submit]').click()
    assert page.evaluate('book.cardModel(h)===undefined')
    assert cell(actual,3).count()==1 and cell(header+1,3).count()==1
    assert page.evaluate('book.value(h,5)')==-70 and page.evaluate('book.value(h,6)')==-15.5
    click_action(page, 'undo');assert page.evaluate('book.cardModel(h).type')=='dual'
    click_action(page, 'expand')
    assert page.evaluate('book.cardModel(h).view')=='planned'
    cell(header,6).click()
    assert cell(actual,3).count()==1 and cell(header+1,3).count()==0
    page.evaluate('loadBook(JSON.parse(JSON.stringify(book.data)))')
    assert cell(actual,3).count()==1 and cell(header+1,3).count()==0
    out=ROOT/'build/contas-dual-cards-ui';out.mkdir(parents=True,exist_ok=True)
    page.screenshot(path=str(out/'realizado.png'))
    # Um card importado pode ter uma única célula mesclada por mês.
    legacy=page.evaluate("""()=> {
        const h=book.addPanel('Serviços',['Internet residencial'],'#000000','#ffffff');
        book.edit(h+1,5,120);
        book.mergeCells(h+1,5,h+1,6);
        book.edit(h+1,9,87,'Nota livre');
        render();
        return h;
    }""")
    def change_columns(layout):
        cell(legacy,3).click(button='right')
        page.get_by_role('menuitem',name='Tipo do card…',exact=True).click()
        choose('Colunas dos itens por mês',layout)
        page.get_by_role('button',name='Salvar',exact=True).click()
    assert cell(legacy+1,5).get_attribute('colspan')=='2'
    change_columns('planned')
    assert cell(legacy,5).get_attribute('colspan')=='2'
    assert cell(legacy+1,9).count()==0
    assert page.evaluate('(h)=>book.value(h+1,9)',legacy)==87
    change_columns('both')
    assert cell(legacy+1,6).count()==1
    assert cell(legacy+1,9).inner_text().endswith('87,00')
    click_action(page,'undo')
    assert cell(legacy+1,5).get_attribute('colspan')=='2'
    change_columns('actual')
    assert cell(legacy+1,9).get_attribute('colspan')=='2'
    cell(legacy+1,6).click()
    page.keyboard.press('ArrowRight')
    assert cell(legacy+1,9).evaluate("el=>el.classList.contains('selected')")
    assert page.locator('#address').input_value()=='internet_residencial.fevereiro.realizado'
    change_columns('both')
    cell(legacy+1,8).dblclick()
    page.locator('[data-note-field=value]').first.fill('=serviços.janeiro.previsto + internet_residencial.fevereiro.realizado')
    page.locator('.cell-notes-panel').get_by_role('button',name='Salvar',exact=True).click()
    assert cell(legacy+1,8).inner_text().endswith('207,00')
    assert 'serviços.janeiro.previsto' in page.locator('[data-note-field=value]').first.input_value()
    page.evaluate('loadBook(JSON.parse(JSON.stringify(book.data)))')
    assert cell(legacy+1,8).inner_text().endswith('207,00')
    imported=page.evaluate("""()=> {
        const h=book.addPanel('Descontos importados',['Só previsto','Nas duas áreas'],'#fff','#172033');
        book.edit(h+1,5,-120);
        book.mergeCells(h+1,5,h+1,6);
        book.edit(h+2,5,-200);book.edit(h+2,6,-185);
        render();
        return h;
    }""")
    def edit_imported():
        cell(imported,3).click(button='right')
        page.get_by_role('menuitem',name='Tipo do card…',exact=True).click()
    edit_imported()
    choose('Totais da linha principal','planned')
    page.locator('#submit').click()
    assert cell(imported,5).get_attribute('colspan')=='2'
    assert cell(imported,6).count()==0
    assert cell(imported+1,5).get_attribute('colspan')=='2'
    assert cell(imported+2,6).is_visible()
    edit_imported()
    choose('Organização das linhas','dual')
    choose('Totais da linha principal','active')
    page.locator('#submit').click()
    assert cell(imported,5).inner_text().endswith('320,00')
    assert cell(imported+1,3).is_visible()
    cell(imported,3).get_by_role('button',name='Realizado',exact=True).click()
    assert cell(imported,6).get_attribute('colspan')=='2'
    assert cell(imported,6).inner_text().endswith('185,00')
    assert cell(imported+1,3).count()==0
    assert cell(imported+2,3).is_visible()
    cell(imported,3).get_by_role('button',name='Previsto',exact=True).click()
    assert cell(imported,5).get_attribute('colspan')=='2'
    assert cell(imported+1,3).is_visible()
    edit_imported()
    choose('Organização das linhas','single')
    choose('Totais da linha principal','both')
    page.locator('#submit').click()
    assert cell(imported,6).is_visible()
    assert cell(imported+1,3).is_visible()
    assert cell(imported+1,5).get_attribute('colspan')=='2'
    assert not errors,errors
    browser.close()
print('PASS: conversão, escolha ao expandir, destaque, bloqueio, rascunhos, undo e persistência.')
