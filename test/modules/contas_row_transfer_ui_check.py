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
    page.locator('#editMode').click()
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
    number(target).click(button='right')
    page.get_by_role('menuitem',name='Mover para baixo',exact=True).click()
    assert page.evaluate('(r)=>book.cell(r,3).v',target)=='Crédito'
    assert page.evaluate('(r)=>book.cell(r+1,3).v',target)=='Rubrica 1'
    assert page.evaluate('selection[0]')==target+1
    number(target+1).click(button='right')
    page.get_by_role('menuitem',name='Mover para cima',exact=True).click()
    assert page.evaluate('(r)=>book.cell(r,3).v',target)=='Rubrica 1'
    page.keyboard.press('Control+z')
    assert page.evaluate('(r)=>book.cell(r+1,3).v',target)=='Rubrica 1'
    # Move an expanded card from the left handle without cutting or replacing a line.
    child=find('Rendimentos UFU')
    number(child).click()
    page.get_by_role('menuitem',name='Mover card…',exact=True).click()
    modal=page.locator('#modal')
    modal.get_by_role('radio',name='Dentro do card de destino',exact=True).locator('..').click()
    modal.get_by_role('radio',name='Despesas do Mês',exact=True).locator('..').click()
    modal.get_by_role('button',name='Mover',exact=True).click()
    child=find('Rendimentos UFU')
    expenses=find('Despesas do Mês')
    assert page.evaluate('([c,p])=>book.sheet.panelParents[c]===p',[child,expenses])
    assert page.evaluate('(r)=>book.value(r,5)',child)==90
    assert number(child+1).is_visible()
    number(child).press('Enter')
    page.get_by_role('menuitem',name='Retirar do card pai',exact=True).click()
    child=find('Rendimentos UFU')
    assert page.evaluate('(r)=>book.panelBounds(r)===null',child)
    assert page.evaluate('(r)=>book.value(r,5)',child)==90
    page.keyboard.press('Control+z')
    child=find('Rendimentos UFU')
    assert page.evaluate('([c,p])=>book.sheet.panelParents[c]===p',[child,expenses])
    # Move with a real pointer gesture, using the top, middle and bottom of a card.
    page.evaluate('window.contasNativePointerBridge=true')
    def drag_card(origin,destination,fraction,release=True):
        handle=number(find(origin))
        label=page.locator(f'[data-r="{find(destination)}"][data-c="3"]')
        label.scroll_into_view_if_needed()
        start=handle.bounding_box()
        finish=label.bounding_box()
        page.mouse.move(start['x']+start['width']/2,start['y']+start['height']/2)
        page.mouse.down()
        page.mouse.move(finish['x']+finish['width']/2,finish['y']+finish['height']*fraction,steps=10)
        if release:
            page.mouse.up()
    drag_card('Rendimentos UFU','Despesas do Mês',0.87,False)
    assert page.locator('#cardDropLabel').inner_text()=='Depois de Despesas do Mês'
    page.mouse.up()
    child=find('Rendimentos UFU')
    assert page.evaluate('(r)=>book.panelBounds(r)===null',child)
    assert page.evaluate('(r)=>book.value(r,5)',child)==90
    drag_card('Rendimentos UFU','Receita do Mês',0.14)
    assert find('Rendimentos UFU') < find('Receita do Mês')
    drag_card('Rendimentos UFU','Receita do Mês',0.5)
    child=find('Rendimentos UFU')
    parent=find('Receita do Mês')
    assert page.evaluate('([c,p])=>book.sheet.panelParents[c]===p',[child,parent])
    drag_card('Rendimentos UFU','Despesas do Mês',0.5,False)
    assert page.locator('#cardDropLabel').inner_text()=='Dentro de Despesas do Mês'
    page.keyboard.press('Escape')
    page.mouse.up()
    assert page.locator('#cardDropLabel').count()==0
    assert page.evaluate('([c,p])=>book.sheet.panelParents[c]===p',[child,parent])
    page.keyboard.press('Control+z')
    assert page.evaluate('(r)=>book.panelBounds(r)===null',find('Rendimentos UFU'))
    # The grid follows the pointer near the edge while it is held down.
    page.locator('#grid').evaluate("(grid)=>grid.style.maxHeight='240px'")
    handle=number(find('Rendimentos UFU')).bounding_box()
    grid=page.locator('#grid').bounding_box()
    initial_scroll=page.locator('#grid').evaluate('(grid)=>grid.scrollTop')
    page.mouse.move(handle['x']+handle['width']/2,handle['y']+handle['height']/2)
    page.mouse.down()
    page.mouse.move(grid['x']+140,grid['y']+grid['height']-7,steps=5)
    page.wait_for_function("(top)=>document.getElementById('grid').scrollTop>top",arg=initial_scroll)
    page.keyboard.press('Escape')
    page.mouse.up()
    assert page.locator('#cardDropLabel').count()==0
    # The Windows relay keeps the drag active even if WebView sends a move
    # without the pressed-button flag or loses DOM focus.
    page.evaluate("""()=> {
      document.documentElement.setAttribute('data-contas-native-toolbar','');
      document.getElementById('grid').style.maxHeight='';
      document.body.classList.remove('inspector-open');
      window.runContasToolbarAction('inspectorButton');
    }""")
    assert page.locator('.finance-navigation').is_hidden()
    assert page.locator('#formulaBar').is_visible()
    page.evaluate("window.runContasToolbarAction('inspectorButton')")
    child=find('Rendimentos UFU');expenses=find('Despesas do Mês')
    start=number(child).bounding_box()
    end=page.locator(f'[data-r="{expenses}"][data-c="3"]').bounding_box()
    def native_pointer(phase,box):
        point=[phase,box['x']+box['width']/2,box['y']+box['height']/2]
        page.evaluate("([phase,x,y])=>window.contasCardPointer({phase,x,y,width:innerWidth,height:innerHeight})",point)
    native_pointer('down',start)
    native_pointer('move',end)
    page.evaluate("window.dispatchEvent(new MouseEvent('mousemove',{buttons:0}));window.dispatchEvent(new Event('blur'))")
    assert page.locator('#cardDropLabel').inner_text()=='Dentro de Despesas do Mês'
    native_pointer('up',end)
    child=find('Rendimentos UFU');expenses=find('Despesas do Mês')
    assert page.evaluate('([c,p])=>book.sheet.panelParents[c]===p',[child,expenses])
    def native_drag_row(name,target,fraction,preview):
        origin=number(find(name)).bounding_box()
        target_cell=page.locator(f'[data-r="{find(target)}"][data-c="3"]')
        target_cell.scroll_into_view_if_needed()
        destination=target_cell.bounding_box()
        destination['y']+=destination['height']*(fraction-0.5)
        native_pointer('down',origin)
        native_pointer('move',destination)
        assert page.locator('#cardDropLabel').inner_text()==preview
        native_pointer('up',destination)
        return find(name)
    debit=native_drag_row('Débito','Rendimentos UFU',0.5,'Dentro de Rendimentos UFU')
    assert page.evaluate('([r,p])=>book.panelBounds(r).start===p',[debit,find('Rendimentos UFU')])
    debit=native_drag_row('Débito','Rendimentos UFU',0.87,'Depois de Rendimentos UFU')
    assert page.evaluate('([r,p])=>book.panelBounds(r).start===p',[debit,find('Despesas do Mês')])
    debit=native_drag_row('Débito','Despesas do Mês',0.87,'Depois de Despesas do Mês')
    assert page.evaluate('(r)=>book.panelBounds(r)===null',debit)
    debit=native_drag_row('Débito','Crédito',0.25,'Antes de Crédito')
    assert debit+1==find('Crédito')
    assert page.evaluate('([r,p])=>book.panelBounds(r).start===p',[debit,find('Despesas do Mês')])
    # A regular WebView press still works if Flutter cancels its relay.
    handle=number(debit)
    end_cell=page.locator('#grid tr.finance-row').last
    end_cell.scroll_into_view_if_needed()
    start=handle.bounding_box()
    grid=page.locator('#grid').bounding_box()
    end=end_cell.bounding_box()
    outside_y=end['y']+end['height']+12
    assert outside_y<grid['y']+grid['height']
    page.mouse.move(start['x']+start['width']/2,start['y']+start['height']/2)
    page.mouse.down()
    page.evaluate("window.contasCardPointer({phase:'cancel'})")
    page.mouse.move(grid['x']+220,outside_y,steps=10)
    assert page.locator('#cardDropLabel').inner_text()=='Fora dos cards'
    page.mouse.up()
    assert page.evaluate('(r)=>book.panelBounds(r)===null',find('Débito'))
    balances = ['Balanço Geral', 'Balanço do Mês']
    opening_totals = [page.evaluate('(r)=>book.value(r,5)', find(name)) for name in balances]
    monthly = native_drag_row(balances[1], 'Rendimentos UFU', 0.5, 'Dentro de Rendimentos UFU')
    assert page.evaluate('(r)=>book.panelBounds(r).start', monthly) == find('Rendimentos UFU')
    general = native_drag_row(balances[0], 'Despesas do Mês', 0.87, 'Depois de Despesas do Mês')
    assert page.evaluate('(r)=>book.panelBounds(r)', general) is None
    monthly = native_drag_row(balances[1], balances[0], 0.75, 'Depois de Balanço Geral')
    assert monthly == find(balances[0]) + 1
    assert page.evaluate('(r)=>book.panelBounds(r)', monthly) is None
    assert [page.evaluate('(r)=>book.value(r,5)', find(name)) for name in balances] == opening_totals
    assert page.locator('[data-balance-role="general"]').count() == 1
    assert page.locator('[data-balance-role="monthly"]').count() == 1
    assert not errors,errors
    output=ROOT/'build/row-transfer-ui';output.mkdir(parents=True,exist_ok=True)
    page.screenshot(path=str(output/'linhas-cards.png'))
    browser.close()
    print('PASS: seleção com bordas, recortar/copiar, dois modos de colagem, expansão aninhada, atalhos, rascunho e undo/redo.')
