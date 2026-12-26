"""Financial workspace: synthetic 2027 composition, no personal workbook data."""
from copy import deepcopy
import json
from pathlib import Path
from playwright.sync_api import expect, sync_playwright

ROOT = Path(__file__).resolve().parents[2]
HTML = (ROOT / 'assets/contas/editor.html').read_text(encoding='utf-8').replace(
    '/*ENGINE*/', (ROOT / 'assets/contas/engine.js').read_text(encoding='utf-8'))


def fixture():
    names = {4:'Balanço Geral',5:'Balanço do Mês',6:'Receita do Mês',7:'Rendimentos UFU',
        8:'Vencimento Básico',9:'Auxílio-Alimentação',17:'Outros',19:'Despesas do Mês',
        20:'Descontos UFU',21:'Contribuição',32:'Rend./Desc. Eventuais',33:'Eventuais Crédito',
        34:'Eventuais Débito',35:'Jayne',36:'Alimentação/Higiene',37:'Supermercado',
        42:'Transporte',43:'Combustível',48:'Saúde',49:'Plano de Saúde',52:'Moradia',
        53:'Energia',58:'Serviços',59:'Assinaturas',63:'Filhos',64:'Atividades',
        69:'Outros',70:'Compromissos',78:'Descritivo do Cartão',79:'Cartão principal',
        113:'Saldo Restante',114:'Contas do Posto',115:'Contas da Jayne'}
    headers = [6,7,19,20,32,36,42,48,52,58,63,69,78,113]
    cells = {f'C{row}':{'v':name,'s':0} for row,name in names.items()}
    for row in (4,5):
        cells[f'C{row}']['custom'] = {'fg':'#ffffff'}
    for row in headers:
        cells[f'B{row}'] = {'v':'+','s':0}
    identity = '26e565da-2bd0-4a74-ad76-e7a974feac7b'
    for row,marker in [(33,'C'),(34,' d '),(35,'J')]:
        cells[f'B{row}'] = {'v':marker,'s':0}
    cells['B19']['cardModel'] = {'id':identity,'type':'dual','view':'planned',
        'preservePlanned':[True]*12,'preserveActual':[False]*12}
    rows = {str(r):{'cardAreas':{identity:'planned' if r<78 else 'actual'}} for r in range(20,113)}
    rows['112'] = {'cardAreas':{identity:'actual'}}
    col = lambda n: chr(64+n) if n<=26 else 'A'+chr(64+n-26)
    for month in range(12):
        a,b = col(5+month*3),col(6+month*3)
        for row in names:
            if row>=4:
                cells[f'{a}{row}'] = {'v':(100+month)*(-1 if row>=19 else 1),'s':0}
                cells[f'{b}{row}'] = {'v':0,'s':0}
        cells[f'{a}19']['f'] = f'SUM({a}20,{a}33:{a}35)'
        cells[f'{a}19']['note'] = '\n'.join(f'={a}{r} - 01/{month+1:02} - {names[r]} - 01/01' for r in [20,33,34,35])
    sheet = {'name':'2027','cells':cells,'rows':rows,'cols':{},'dimension':'A1:AM116',
        'merges':[],'cf':[],'freezeRows':3,'freezeCols':4,'panelRowsEnsured':True,
        'panelVisibilityMigrated':True,'panelEmptyRows':[112],
        'collapsed':[6,7,20,32,36,42,48,52,58,63,69,78,113],
        'panelParents':{str(r):19 for r in headers if 20<=r<=78},
        'panelEnds':{'6':19,'7':17,'19':113,'20':32,'32':36,'36':42,'42':48,
            '48':52,'52':58,'58':63,'63':69,'69':78,'78':112}}
    sheet['panelParents']['7'] = 6
    previous = deepcopy(sheet)
    previous['name'] = '2026'
    return {'version':1,'name':'Modelo sintético','active':1,'styles':[{'bg':'#ffff00','fg':'#ff0000'}],
        'sheets':[previous,sheet],'rules':[],'pending':[],'seen':[],'settings':{'zoomPercent':100}}


with sync_playwright() as p:
    browser = p.chromium.launch(channel='msedge', headless=True)
    page = browser.new_page(viewport={'width':1500,'height':980})
    errors = []
    page.on('pageerror', lambda e: errors.append(str(e)))
    page.set_content(HTML)
    page.evaluate('(data)=>loadBook(data)', fixture())
    before = page.evaluate('JSON.stringify(book.data.sheets[0])')
    assert page.locator('#commandPanel').is_hidden()
    assert page.locator('#formulaBar').is_hidden()
    assert page.locator('.finance-heading').is_hidden()
    assert page.locator('.month-navigation').is_hidden()
    assert page.locator('#statusBar').is_hidden()
    assert page.locator('#sheetFooter').is_visible()
    toolbar = page.locator('.finance-navigation')
    search_box = toolbar.locator('#search').bounding_box()
    for button in toolbar.locator('.finance-actions button').all():
        box = button.bounding_box()
        assert abs((box['y'] + box['height']/2) - (search_box['y'] + search_box['height']/2)) < 3

    assert page.locator('[data-finance-month]').count() == 12
    assert page.locator('[data-col-index="5"]').inner_text() == 'Previsto'
    assert page.locator('[data-row-index="19"]').inner_text() == '⋮'
    assert page.locator('tr.finance-card[data-finance-kind="income"]').count() >= 1
    assert page.locator('tr.finance-card[data-finance-kind="expense"]').count() >= 1
    header = page.locator('[data-r="19"][data-c="3"]')
    def color(locator, property_name='color'):
        return locator.evaluate('(el, prop)=>getComputedStyle(el)[prop]', property_name)

    def cell(row, col):
        return page.locator(f'[data-r="{row}"][data-c="{col}"]')

    red, green, neutral = 'rgb(175, 35, 58)', 'rgb(8, 103, 71)', 'rgb(83, 99, 122)'
    assert color(cell(4,3)) == color(cell(5,3)) == color(cell(113,3)) == 'rgb(62, 56, 128)'
    assert color(header, 'backgroundColor') == 'rgb(255, 255, 255)'
    assert color(header, 'borderBottomWidth') == '1px'
    assert color(header, 'borderTopWidth') == '0px'
    assert header.bounding_box()['height'] < 55
    assert color(cell(19,6), 'backgroundImage') == 'none'
    january = page.locator('[data-finance-month="0"]')
    february = page.locator('[data-finance-month="1"]')
    categories = page.locator('.account-heading')
    assert all(color(el, 'backgroundImage') == 'none' for el in [january, february, categories])
    assert all(color(el, 'backgroundColor') == 'rgb(74, 77, 83)' and color(el) == 'rgb(255, 255, 255)'
               for el in page.locator('.finance-month-head > td').all())
    bands = page.locator('.account-band').all()
    assert len(bands) == 3
    assert len({color(el, 'backgroundColor') for el in bands}) == 1
    assert len({color(el, 'boxShadow') for el in bands}) == 1
    assert float(color(categories, 'fontSize')[:-2]) > float(color(cell(6,5), 'fontSize')[:-2])
    balance_values = page.locator('tr[data-balance-role="general"] > td[data-finance-period]').all()
    assert len(balance_values) == 24
    assert all(color(el, 'fontSize') == '13px' for el in balance_values)  # 9.75pt at 100% zoom
    assert float(color(cell(6,3).locator('.finance-card-name'), 'fontSize')[:-2]) > float(color(cell(6,5), 'fontSize')[:-2])
    assert all(color(el, 'backgroundColor') == 'rgb(98, 102, 110)' and color(el) == 'rgb(255, 255, 255)'
               for el in page.locator('.finance-period-head > td').all())
    assert color(cell(19,5)) == red  # formula total
    assert color(cell(20,5)) == red  # literal value
    assert color(cell(5,5)) == green
    assert color(cell(5,6)) == neutral
    assert color(cell(19,5), 'backgroundColor') == 'rgb(240, 243, 251)'
    cell(19,5).hover()
    assert color(cell(19,5)) == red
    output = ROOT / 'build/contas-finance-ui'
    output.mkdir(parents=True, exist_ok=True)
    page.screenshot(path=str(output / 'painel-financeiro.png'))

    # The desktop scrolls between months with the account column pinned.
    grid = page.locator('#grid')
    grid.evaluate('(el)=>el.scrollLeft=1700')
    assert grid.evaluate('(el)=>el.scrollLeft') > 1000
    assert categories.bounding_box()['x'] < 150
    grid.evaluate('(el)=>el.scrollLeft=0')
    toolbar.locator('#search').fill('Conta de teste inexistente')
    toolbar.locator('#search').press('Enter')
    assert page.get_by_text('Nenhuma ocorrência.', exact=True).is_visible()
    toolbar.locator('#search').clear()
    page.locator('[data-r="19"][data-c="6"]').click()
    assert page.evaluate('book.cardModel(19).view') == 'actual'
    assert color(cell(19,6), 'backgroundColor') == 'rgb(237, 246, 244)'
    assert color(cell(19,6)) == red
    assert page.locator('[data-account-marker]').count() == 0  # the planned rows are hidden
    assert cell(78,5).get_attribute('data-finance-period') == 'actual'
    assert 'Descritivo do Cartão' in page.locator('#grid').inner_text()
    assert page.locator('[data-r="20"][data-c="3"]').count() == 0
    page.locator('[data-r="19"][data-c="5"]').click()
    assert page.evaluate('book.cardModel(19).view') == 'planned'
    assert page.locator('[data-r="20"][data-c="3"]').count() == 1
    cell(32,2).click()
    for row,marker,label in [(33,'C','Crédito'),(34,'D','Débito'),(35,'J','Jayne')]:
        account_marker = cell(row,2)
        assert account_marker.inner_text() == marker
        assert account_marker.get_attribute('aria-label') == f'{marker} · {label}'
        assert account_marker.get_attribute('data-tooltip') == label
    cell(32,2).click()

    # Context menu is reachable directly, visual identity is independent from card organization.
    page.get_by_role('button', name='Opções de Despesas do Mês', exact=True).click()
    page.get_by_role('menuitem', name='Categoria visual…', exact=True).click()
    page.locator('#fields select').select_option('reserve')
    page.locator('#submit').click()
    assert page.evaluate('book.cell(19,2).presentationKind') == 'reserve'
    assert page.evaluate('book.cardModel(19).type') == 'dual'
    page.locator('#toolsButton').click()
    assert page.locator('#commandPanel').is_visible()
    page.keyboard.press('Escape')
    assert page.locator('#commandPanel').is_hidden()

    # Existing inline editing and spreadsheet shortcuts still work behind the new presentation.
    page.locator('[data-r="20"][data-c="2"]').click()
    value = page.locator('[data-r="21"][data-c="5"]')
    value.dblclick()
    assert page.locator('.cell-notes-panel').is_visible()
    page.keyboard.press('Escape')
    page.locator('#inspectorButton').click()
    assert page.locator('#formulaBar').is_visible()
    page.locator('#formula').fill('=-25')
    page.locator('#formula').press('Enter')
    assert page.evaluate('book.value(21,5)') == -25
    assert color(value) == red
    assert color(page.locator('#selectionSum')) == red
    page.locator('#formula').fill('=25')
    page.locator('#formula').press('Enter')
    assert color(value) == green
    page.locator('#formula').fill('=-25')
    page.locator('#formula').press('Enter')
    page.locator('#inspectorButton').click()
    assert page.locator('#formulaBar').is_hidden()
    value.click()
    page.keyboard.press('Control+c')
    assert page.evaluate('Boolean(cellClipboard)')
    page.locator('[data-r="19"][data-c="6"]').click()
    assert page.evaluate('Boolean(cellClipboard)')
    page.locator('[data-r="78"][data-c="2"]').click()
    page.locator('[data-r="79"][data-c="5"]').click()
    page.keyboard.press('Control+v')
    assert page.evaluate('book.value(79,5)') == -25
    page.locator('[data-r="19"][data-c="5"]').click()

    # Card creation and deletion through modern entry points, with undo and persistence.
    page.locator('#newCardButton').click()
    page.locator('#fields input').first.fill('Reserva de emergência')
    selects = page.locator('#fields select')
    selects.nth(0).select_option('dual')
    selects.nth(1).select_option('reserve')
    page.locator('#fields textarea').fill('Aportes')
    page.locator('#submit').click()
    added = page.evaluate('book.structure().headers.find(r=>book.cell(r,3).v==="Reserva de emergência")')
    assert added
    assert page.evaluate(f'book.cardModel({added}).type') == 'dual'
    page.get_by_role('button', name='Opções de Reserva de emergência', exact=True).click()
    page.get_by_role('menuitem', name='Excluir card inteiro', exact=True).click()
    page.locator('#panelDeleteDialog').get_by_role('button',name='Excluir card inteiro',exact=True).click()
    assert not page.evaluate('Object.values(book.sheet.cells).some(c=>c.v==="Reserva de emergência")')
    page.keyboard.press('Control+z')
    assert page.evaluate('Object.values(book.sheet.cells).some(c=>c.v==="Reserva de emergência")')
    saved = page.evaluate('JSON.parse(JSON.stringify(book.data))')
    page.evaluate('(data)=>loadBook(data)', saved)
    assert page.evaluate(f'book.cardModel({added}).type') == 'dual'
    assert page.evaluate('JSON.stringify(book.data.sheets[0])') == before
    # Navigation, search and responsive presentation don't mutate financial content.
    page.locator('#search').fill('Cartão principal')
    page.locator('#search').press('Enter')
    assert page.evaluate('book.cardModel(19).view') == 'actual'
    assert page.locator('[data-r="79"][data-c="3"]').is_visible()
    page.evaluate('setSheetZoom(130)')
    month_head = page.locator('[data-finance-month="0"]').bounding_box()
    sub_head = page.locator('[data-col-index="5"]').bounding_box()
    assert sub_head['y'] >= month_head['y'] + month_head['height'] - 1
    page.evaluate('setSheetZoom(100)')
    page.set_viewport_size({'width':390,'height':844})
    assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
    assert page.locator('[data-r="19"][data-c="3"]').bounding_box()['width'] < 180
    page.locator('#toolsButton').click()
    assert page.locator('#commandPanel').bounding_box()['x'] >= 0
    page.keyboard.press('Escape')
    page.screenshot(path=str(output / 'painel-compacto.png'))
    # Three nested levels indent handles and labels together, keeping months aligned.
    nested = fixture()
    active = nested['sheets'][1]
    active['panelParents']['36'] = 32
    active['panelEnds']['32'] = 42
    active['collapsed'] = [r for r in active['collapsed'] if r not in [19,32,36]]
    page.set_viewport_size({'width':1500,'height':980})
    page.evaluate('(data)=>loadBook(data)', nested)
    untouched = page.evaluate('JSON.stringify(book.data)')
    for zoom in [100,130]:
        page.evaluate('(zoom)=>setSheetZoom(zoom)', zoom)
        handles = []
        months = []
        for row,depth in [(19,0),(32,1),(36,2),(37,3)]:
            label = page.locator(f'[data-r="{row}"][data-c="3"]')
            assert label.evaluate('(el)=>Number(el.parentElement.dataset.hierarchyDepth)') == depth
            padding = label.evaluate('(el)=>parseFloat(getComputedStyle(el).paddingLeft)')
            assert abs(padding-(12+depth*14)*zoom/100) < 0.1
            handles.append(page.locator(f'[data-row-index="{row}"]').bounding_box()['x'])
            months.append(page.locator(f'[data-r="{row}"][data-c="5"]').bounding_box()['x'])
        assert all(abs(handles[i]-handles[0]-i*14*zoom/100)<0.1 for i in range(4))
        assert max(months)-min(months) < 0.1
        # Both sides of the deepest subcard's toggle must be above the name cell.
        toggle = cell(36,2)
        toggle.scroll_into_view_if_needed()
        assert toggle.evaluate('''el => {
            const {x,y,width,height} = el.getBoundingClientRect();
            return [0.35,0.5,0.7].every(offset =>
                el.contains(document.elementFromPoint(x+width*offset,y+height/2)));
        }''')
        toggle.click()
        assert toggle.get_by_role('button',name='Expandir card').get_attribute('aria-expanded') == 'false'
        assert cell(37,3).count() == 0
        toggle.click()
        assert cell(37,3).is_visible()
    page.evaluate('setSheetZoom(100)')
    page.locator('[data-r="32"][data-c="2"]').click()
    assert page.locator('[data-r="36"][data-c="3"]').count() == 0
    page.locator('[data-r="32"][data-c="2"]').click()
    assert page.locator('[data-r="36"][data-c="3"]').is_visible()
    assert page.evaluate('JSON.stringify(book.data)') == untouched
    page.screenshot(path=str(output / 'cards-recuo-hierarquico.png'))
    assert not errors, errors
    # Open the shared document with touch input and without a desktop host.
    mobile = browser.new_page(viewport={'width':390,'height':844}, is_mobile=True, has_touch=True)
    mobile_errors = []
    mobile.on('pageerror', lambda error: mobile_errors.append(str(error)))
    snapshot = json.dumps(fixture()).replace('<', r'\u003c')
    document = HTML.replace('<html lang="pt-BR">', '<html lang="pt-BR" data-contas-view>', 1)
    document = document.replace(
        '<script>', f'<script type="application/json" id="contasSnapshot">{snapshot}</script><script>', 1
    )
    mobile.set_content(document)
    mcell = lambda row, col: mobile.locator(f'[data-r="{row}"][data-c="{col}"]')
    assert mobile.evaluate('innerWidth') == 390
    assert mcell(19,6).bounding_box()['x'] + mcell(19,6).bounding_box()['width'] <= 390
    mobile.screenshot(path=str(output / 'android-consulta.png'))
    assert mobile.locator('.finance-actions').is_hidden()
    assert mobile.locator('#status').inner_text() == 'Modo de consulta'
    assert color(mobile.locator('[data-finance-month="0"]'), 'backgroundColor') == 'rgb(74, 77, 83)'
    assert color(mobile.locator('[data-col-index="5"]'), 'backgroundColor') == 'rgb(98, 102, 110)'
    assert color(mcell(4,5), 'fontSize') == '13px'
    mobile.get_by_role('button', name='Recolher todos', exact=True).tap()
    assert not mcell(20,3).count()
    mobile.get_by_role('button', name='Expandir todos', exact=True).tap()
    assert mcell(21,3).is_visible()
    assert mcell(33,2).inner_text() == 'C'
    assert mcell(34,2).inner_text() == 'D'
    assert mcell(35,2).inner_text() == 'J'
    mobile.get_by_role('button', name='Recolher todos', exact=True).tap()
    mcell(19,3).tap()
    assert mcell(20,3).is_visible()
    assert color(mcell(19,5)) == red
    assert color(mcell(5,5)) == green
    mcell(20,2).tap()
    assert mcell(21,3).is_visible()
    mobile.locator('#monthNavigator').select_option('1')
    assert mobile.evaluate('document.getElementById("grid").scrollLeft') > 0
    mobile.locator('#grid').evaluate('(grid)=>grid.scrollLeft=0')
    expect(mobile.locator('#monthNavigator')).to_have_value('0')
    mobile.get_by_role('button', name='Próximo mês').tap()
    expect(mobile.locator('#monthNavigator')).to_have_value('1')
    mobile.get_by_role('button', name='Mês anterior').tap()
    expect(mobile.locator('#monthNavigator')).to_have_value('0')
    mcell(5,5).tap()
    assert mobile.locator('#consultaNotaValor').inner_text() == mcell(5,5).inner_text()
    mobile.get_by_role('button', name='Fechar', exact=True).tap()
    mcell(19,6).tap()
    assert mobile.evaluate('book.cardModel(19).view') == 'actual'
    assert mcell(78,3).is_visible()
    mcell(19,5).tap()
    assert mobile.evaluate('book.cardModel(19).view') == 'planned'
    mcell(19,5).tap()
    assert mobile.locator('#consultaNota').is_visible()
    assert 'Descontos UFU' in mobile.locator('#consultaNotaTexto').inner_text()
    mobile.get_by_role('button', name='Fechar', exact=True).tap()
    mobile.locator('#tabs').get_by_role('button', name='Abrir a aba financeira 2026.', exact=True).tap()
    assert mobile.evaluate('book.sheet.name') == '2026'
    mobile.get_by_role('button', name='Recolher todos', exact=True).tap()
    mobile.locator('#search').fill('plano de saude')
    mobile.locator('#search').press('Enter')
    assert mcell(49,3).is_visible()
    assert mcell(49,3).evaluate('(cell)=>cell.classList.contains("selected")')
    assert not mcell(21,3).count()
    mobile.set_viewport_size({'width':320,'height':700})
    mobile.locator('#monthNavigator').select_option('0')
    assert mcell(19,6).bounding_box()['x'] + mcell(19,6).bounding_box()['width'] <= 320
    assert not mobile_errors, mobile_errors
    # Right-clicking an inactive tab duplicates that tab, not the one on screen.
    tabs=page.locator('#tabs')
    def tab(name):
        return tabs.get_by_role('button',name=f'Abrir a aba financeira {name}.',exact=True)
    tab('2027').click(button='right')
    page.get_by_role('menuitem',name='Nova aba…',exact=True).click()
    page.get_by_label('Nome da nova aba').fill('2028')
    page.get_by_role('button',name='Criar aba',exact=True).click()
    assert page.evaluate('book.sheet.name')=='2028'
    assert page.evaluate('book.cell(19,3).v')==''
    tab('2027').click(button='right')
    page.get_by_role('menuitem',name='Duplicar aba…',exact=True).click()
    page.get_by_role('button',name='Duplicar aba',exact=True).click()
    assert page.evaluate('book.sheet.name')=='2027 (cópia)'
    assert page.evaluate('book.cell(19,3).v')=='Despesas do Mês'
    tab('2027 (cópia)').click(button='right')
    page.get_by_role('menuitem',name='Apagar aba…',exact=True).click()
    page.get_by_role('button',name='Cancelar',exact=True).click()
    assert tab('2027 (cópia)').is_visible()
    tab('2027 (cópia)').click(button='right')
    page.get_by_role('menuitem',name='Apagar aba…',exact=True).click()
    page.get_by_role('button',name='Apagar aba',exact=True).click()
    assert tab('2027 (cópia)').count()==0
    page.keyboard.press('Control+z')
    assert tab('2027 (cópia)').is_visible()
    # Reorder tabs with real mouse input, preserve the active year, and cancel with Esc.
    page.evaluate('(data)=>loadBook(data)', fixture())
    page.evaluate("()=>{book.addSheet('Outra');book.data.active=1;render();}")
    def year_tab(name):
        return page.locator('#tabs').get_by_role('button', name=f'Abrir a aba financeira {name}.', exact=True)
    def sheet_order():
        return page.evaluate('book.data.sheets.map(sheet=>sheet.name)')
    unchanged = page.evaluate('JSON.stringify(Object.fromEntries(book.data.sheets.map(sheet=>[sheet.name,sheet.cells])))')
    source = year_tab('2027').bounding_box()
    destination = year_tab('2026').bounding_box()
    page.mouse.move(source['x']+source['width']/2,source['y']+source['height']/2)
    page.mouse.down()
    page.mouse.move(destination['x']+2,destination['y']+destination['height']/2,steps=8)
    assert page.locator('#sheetDropLabel').inner_text() == 'Antes de 2026'
    page.mouse.up()
    assert sheet_order() == ['2027','2026','Outra']
    assert page.evaluate('book.sheet.name') == '2027'
    page.keyboard.press('Control+z')
    assert sheet_order() == ['2026','2027','Outra']
    page.keyboard.press('Control+y')
    assert sheet_order() == ['2027','2026','Outra']
    # Native WebView relay can reorder without receiving DOM pointer events.
    page.evaluate("document.documentElement.setAttribute('data-contas-native-toolbar','')")
    source = year_tab('2027').bounding_box()
    destination = year_tab('Outra').bounding_box()
    points = [(source['x']+source['width']/2,source['y']+source['height']/2),
              (destination['x']+destination['width']-2,destination['y']+destination['height']/2)]
    for phase,point in [('down',points[0]),('move',points[1]),('up',points[1])]:
        page.evaluate("([phase,x,y])=>contasCardPointer({phase,x,y,width:innerWidth,height:innerHeight})",[phase,*point])
    assert sheet_order() == ['2026','Outra','2027']
    assert page.evaluate('book.sheet.name') == '2027'
    source = year_tab('2027').bounding_box()
    destination = year_tab('2026').bounding_box()
    page.mouse.move(source['x']+source['width']/2,source['y']+source['height']/2)
    page.mouse.down()
    page.mouse.move(destination['x']+2,destination['y']+destination['height']/2,steps=6)
    page.keyboard.press('Escape')
    assert page.locator('#sheetDropLabel').count() == 0
    page.mouse.up()
    assert sheet_order() == ['2026','Outra','2027']
    page.evaluate("document.documentElement.removeAttribute('data-contas-native-toolbar')")
    # Resolve a dirty editor before changing the order.
    cell(5,3).dblclick()
    page.locator('.cell-notes-panel').get_by_label('Tamanho da fonte (pt)').fill('16')
    source = year_tab('2027').bounding_box()
    destination = year_tab('2026').bounding_box()
    page.mouse.move(source['x']+source['width']/2,source['y']+source['height']/2)
    page.mouse.down()
    page.mouse.move(destination['x']+2,destination['y']+destination['height']/2,steps=6)
    page.mouse.up()
    page.locator('[data-note-decision="cancel"]').click()
    assert sheet_order() == ['2026','Outra','2027']
    page.locator('.cell-notes-panel').get_by_role('button', name='Fechar', exact=True).click()
    page.locator('[data-note-decision="discard"]').click()
    actual = page.evaluate('JSON.stringify(Object.fromEntries(book.data.sheets.map(sheet=>[sheet.name,sheet.cells])))')
    assert json.loads(actual) == json.loads(unchanged)

    # Apply a manual color to a negative calculated total through the inline editor.
    page.evaluate('(data)=>loadBook(data)', fixture())
    page.evaluate("""()=>{
      book.edit(20,5,'=-100','Observação que deve permanecer');
      book.formatRange(20,5,20,5,{bg:'#ddf4e8'});
      render();
    }""")
    source = cell(20,5)
    assert color(source) == red
    source.dblclick()
    editor = page.locator('.cell-notes-panel')
    editor.get_by_role('button', name='Cor do texto').click()
    page.get_by_role('textbox', name='Cor personalizada em hexadecimal').fill('#538fc5')
    page.locator('#colorPalette').get_by_role('button', name='Aplicar', exact=True).click()
    editor.get_by_label('Tamanho da fonte (pt)').fill('12')
    editor.get_by_role('button', name='Salvar', exact=True).click()
    assert color(source) == 'rgb(83, 143, 197)'
    assert source.get_attribute('data-amount-sign') == 'negative'
    editor.get_by_role('button', name='Fechar', exact=True).click()
    formula_bar = page.locator('#formulaBar')
    if not formula_bar.is_visible():
        page.locator('#inspectorButton').click()
    brush = formula_bar.get_by_role('button', name='Pincel de formatação')
    destinations = [(19,6),(5,5),(4,6)]
    def content(r, c):
        return page.evaluate('([r,c])=>{const {v,f,note}=book.cell(r,c);return {v,f,note};}', [r,c])
    original = [content(r,c) for r,c in destinations]
    brush.click()
    assert brush.get_attribute('aria-pressed') == 'true'
    for r,c in destinations[:2]:
        target = cell(r,c)
        target.click()
        assert color(target) == 'rgb(83, 143, 197)'
        expect(target).to_have_css('background-color', 'rgb(221, 244, 232)')
        assert color(target, 'fontSize') == '16px'
    assert page.evaluate('book.cardModel(19).view') == 'planned'
    page.keyboard.press('Escape')
    assert brush.get_attribute('aria-pressed') == 'false'
    cell(*destinations[-1]).click()
    assert color(cell(*destinations[-1]), 'fontSize') == '13px'
    assert [content(r,c) for r,c in destinations] == original
    assert content(20,5)['note'] == 'Observação que deve permanecer'
    page.keyboard.press('Control+z')
    assert color(cell(5,5)) == green
    assert color(cell(19,6)) == 'rgb(83, 143, 197)'
    assert not errors,errors
    browser.close()
    print('PASS: painel financeiro, composição, tipos, menus, edição, navegação, clipboard, cards e persistência.')
