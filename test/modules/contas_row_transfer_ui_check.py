from contas_ui_helpers import click_action
"""Row/card clipboard and nested card interaction, synthetic workbook only."""
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT=Path(__file__).resolve().parents[2]
html=(ROOT/'assets/contas/editor.html').read_text(encoding='utf-8').replace('/*ENGINE*/',(ROOT/'assets/contas/engine.js').read_text(encoding='utf-8'))
with sync_playwright() as p:
    browser=p.chromium.launch(channel='msedge',headless=True)
    page=browser.new_page(viewport={'width':1500,'height':1000})
    errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
    page.set_content(html)
    click_action(page, 'new')
    page.evaluate("""()=>{
      book.addPanel('Rendimentos UFU',['Rubrica 1','Rubrica 2'],'#fff','#172033');
      book.addPanel('Receita do Mês',['Remuneração','Outros'],'#fff','#172033');
      book.addPanel('Despesas do Mês',['Crédito','Débito'],'#fff','#172033');
      book.edit(11,5,60);book.edit(12,5,30);book.edit(15,5,90);book.edit(16,5,10);
      book.toggle(10);render();
    }""")
    def number(r):
        e=page.locator(f'[data-row-index="{r}"]');e.scroll_into_view_if_needed();return e
    def find(name):
        return page.evaluate('(name)=>Number(Object.entries(book.sheet.cells).find(([k,c])=>/^C\\d+$/.test(k)&&c.v===name)[0].slice(1))',name)
    number(10).click()
    assert page.evaluate('rowSelection.first')==10
    assert page.locator('[data-row-index="10"]').evaluate('(td)=>[...td.parentElement.cells].every(c=>c.classList.contains("row-band"))')
    page.keyboard.press('Control+x')
    assert page.evaluate('rowClipboard.cut')
    number(15).click();page.keyboard.press('Control+v')
    page.locator('[data-row-paste=cancel]').click()
    assert find('Rendimentos UFU')==10
    page.keyboard.press('Control+v');page.locator('[data-row-paste=replace]').click()
    parent=find('Receita do Mês');child=find('Rendimentos UFU')
    assert page.evaluate('(p)=>book.sheet.panelParents[p[0]]===p[1]',[child,parent])
    assert page.evaluate('(r)=>book.value(r,5)',parent)==100
    assert page.locator(f'[data-row-index="{child+1}"]').count()==0
    page.locator(f'[data-r="{child}"][data-c="2"]').click()
    assert page.locator(f'[data-row-index="{child+1}"]').count()==1
    page.locator(f'[data-r="{parent}"][data-c="2"]').click()
    assert page.locator(f'[data-row-index="{child}"]').count()==0
    page.locator(f'[data-r="{parent}"][data-c="2"]').click()
    assert page.locator(f'[data-row-index="{child+1}"]').count()==1
    # Copy a regular row with the context menu and insert before another.
    number(child+1).click(button='right')
    page.get_by_role('menuitem',name='Copiar linha/card',exact=True).click()
    target=find('Crédito');number(target).click(button='right')
    page.get_by_role('menuitem',name='Colar linha/card...',exact=True).click()
    page.locator('[data-row-paste=insert]').click()
    assert page.evaluate('(r)=>book.cell(r,3).v',target)=='Rubrica 1'
    assert page.evaluate('(r)=>book.cell(r+1,3).v',target)=='Crédito'
    assert page.evaluate('(r)=>book.value(r,5)',child)==90
    assert page.locator('[data-row-index="'+str(target)+'"]').evaluate('(td)=>getComputedStyle(td).boxShadow!="none"')
    page.keyboard.press('Control+z')
    assert page.evaluate('(r)=>book.cell(r,3).v',target)=='Crédito'
    page.keyboard.press('Control+y')
    assert page.evaluate('(r)=>book.cell(r,3).v',target)=='Rubrica 1'
    # Dirty editor must be settled before full-row selection.
    page.locator(f'[data-r="{target}"][data-c="5"]').dblclick()
    page.locator('[data-note-field=value]').first.fill('123,45')
    number(target+1).click()
    page.locator('[data-note-decision=cancel]').click()
    assert page.locator('[data-note-field=value]').first.input_value()=='123,45'
    number(target+1).click();page.locator('[data-note-decision=discard]').click()
    assert page.locator('.cell-notes-panel').count()==0
    assert page.evaluate('rowSelection.first')==target+1
    assert not errors,errors
    output=ROOT/'build/row-transfer-ui';output.mkdir(parents=True,exist_ok=True)
    page.screenshot(path=str(output/'linhas-cards.png'))
    browser.close()
    print('PASS: seleção com bordas, recortar/copiar, dois modos de colagem, expansão aninhada, atalhos, rascunho e undo/redo.')
