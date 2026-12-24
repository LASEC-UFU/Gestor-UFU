"""Cards exclusivos e indicação de área, com dados sintéticos."""
from pathlib import Path
from playwright.sync_api import sync_playwright
ROOT=Path(__file__).resolve().parents[2]
html=(ROOT/'assets/contas/editor.html').read_text(encoding='utf-8').replace('/*ENGINE*/',(ROOT/'assets/contas/engine.js').read_text(encoding='utf-8'))
with sync_playwright() as p:
    browser=p.chromium.launch(channel='msedge',headless=True)
    page=browser.new_page(viewport={'width':1500,'height':1000})
    errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
    page.set_content(html);page.locator('[data-action=new]').click()
    header=page.evaluate("""()=>{window.h=book.addPanel('Despesas do Mês',['Crédito','Débito'],'#000000','#ffffff');book.edit(h+1,5,-30);book.edit(h+2,5,-40);render();return h;}""")
    def cell(r,c):return page.locator(f'#grid [data-r="{r}"][data-c="{c}"]')
    def menu():cell(header,3).click(button='right')
    menu();page.get_by_role('menuitem',name='Tipo do card…',exact=True).click()
    page.locator('#fields select').select_option('dual');page.locator('#form button[type=submit]').click()
    assert page.evaluate('book.value(h,5)')==-70
    assert page.evaluate('book.value(h,6)')==0
    assert cell(header+1,3).count()==0
    cell(header,2).click()
    assert page.locator('#cardAreaDialog').is_visible()
    page.locator('#cardAreaDialog').get_by_role('button',name='Cancelar',exact=True).click()
    assert cell(header+1,3).count()==0
    cell(header,2).click();page.locator('#cardAreaDialog').get_by_role('button',name='Previsto',exact=True).click()
    assert cell(header+1,3).inner_text()=='Crédito'
    assert cell(header+3,3).count()==0
    assert 'area-planned' in cell(header+1,5).get_attribute('class')
    assert cell(header+1,6).get_attribute('aria-disabled')=='true'
    cell(header+1,6).dblclick();assert page.locator('.cell-notes-panel').count()==0
    cell(header+1,6).click();assert page.locator('#formula').get_attribute('readonly') is not None
    cell(header+1,5).click();assert 'area-planned' in cell(3,5).get_attribute('class')
    menu();page.get_by_role('menuitem',name='Abrir Realizado',exact=True).click()
    actual=header+3
    assert cell(header+1,3).count()==0
    assert cell(actual,3).count()==1
    assert 'area-actual' in cell(actual,6).get_attribute('class')
    assert cell(actual,5).get_attribute('aria-disabled')=='true'
    assert 'Realizado' in cell(header,3).inner_text()
    cell(actual,6).dblclick();page.locator('[data-note-field=value]').first.fill('-15,50');page.locator('.cell-notes-panel').get_by_role('button',name='Salvar',exact=True).click()
    assert page.evaluate('book.value(h,6)')==-15.5
    assert page.evaluate('book.value(h,5)')==-70
    cell(header,2).click();assert cell(actual,3).count()==0
    cell(header,2).click();page.locator('#cardAreaDialog').get_by_role('button',name='Previsto',exact=True).click()
    assert cell(actual,3).count()==0
    cell(header+1,5).dblclick();page.locator('[data-note-field=value]').first.fill('-42')
    menu()
    assert page.locator('#notesDecision').is_visible()
    page.locator('#notesDecision').get_by_role('button',name='Cancelar',exact=True).click()
    assert page.evaluate('book.cardModel(h).view')=='planned'
    page.keyboard.press('Escape');page.locator('#notesDecision').get_by_role('button',name='Não salvar',exact=True).click()
    menu();page.get_by_role('menuitem',name='Tipo do card…',exact=True).click();page.locator('#fields select').select_option('single');page.locator('#form button[type=submit]').click()
    assert page.evaluate('book.cardModel(h)===undefined')
    assert cell(actual,3).count()==1 and cell(header+1,3).count()==1
    assert page.evaluate('book.value(h,5)')==-70 and page.evaluate('book.value(h,6)')==-15.5
    page.locator('[data-action=undo]').click();assert page.evaluate('book.cardModel(h).type')=='dual'
    page.locator('[data-action=expand]').click();assert page.locator('#cardAreaDialog').is_visible();page.locator('#cardAreaDialog').get_by_role('button',name='Realizado',exact=True).click()
    assert cell(actual,3).count()==1 and cell(header+1,3).count()==0
    page.evaluate('loadBook(JSON.parse(JSON.stringify(book.data)))')
    assert cell(actual,3).count()==1 and cell(header+1,3).count()==0
    out=ROOT/'build/contas-dual-cards-ui';out.mkdir(parents=True,exist_ok=True)
    page.screenshot(path=str(out/'realizado.png'))
    assert not errors,errors
    browser.close()
print('PASS: conversão, escolha ao expandir, destaque, bloqueio, rascunhos, undo e persistência.')
