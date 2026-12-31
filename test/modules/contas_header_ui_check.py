"""Rich monthly headings and compact context menu, with synthetic data only."""
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
HTML = (ROOT / 'assets/contas/editor.html').read_text(encoding='utf-8').replace(
    '/*ENGINE*/', (ROOT / 'assets/contas/engine.js').read_text(encoding='utf-8'))
FIXTURE = """()=>{
 const s=Contas.Book.emptySheet('2027');s.cells={};s.dimension='A1:AM20';
 s.panelRowsEnsured=true;s.panelVisibilityMigrated=true;s.freezeRows=3;s.freezeCols=4;
 s.collapsed=[15];s.panelEnds={4:8,9:13,15:20};
 const names={4:'Despesas Fixas',5:'Aluguel',6:'Condomínio',7:'Internet',9:'Despesas Variáveis',10:'Supermercado',11:'Combustível',12:'Restaurantes',15:'Investimentos',16:'Tesouro Direto',17:'Reserva de emergência',18:'Previdência',19:'Renda fixa'};
 for(const [r,name]of Object.entries(names))s.cells['C'+r]={v:name};
 for(const r of [4,9,15])s.cells['B'+r]={v:'-',presentationColumns:'both'};
 const values={5:-1200,6:-350,7:-100,10:-650,11:-280,12:-160,16:1000,17:500,18:600,19:400};
 for(let m=0;m<12;m++){
  const a=5+3*m,b=a+1;
  for(const [r,value]of Object.entries(values)){s.cells[Contas.ref(+r,a)]={v:value};s.cells[Contas.ref(+r,b)]={v:m===0?value:0};}
  for(const [r,end]of [[4,7],[9,12],[15,19]])for(const c of [a,b])s.cells[Contas.ref(r,c)]={f:'SUM('+Contas.ref(r+1,c)+':'+Contas.ref(end,c)+')'};
 }
 loadBook({version:1,sheets:[s],styles:[{}],active:0,settings:{}});select(5,5);
}"""

with sync_playwright() as p:
    browser=p.chromium.launch(channel='msedge',headless=True)
    page=browser.new_page(viewport={'width':1440,'height':920})
    errors=[]
    page.on('pageerror',lambda e:errors.append(str(e)))
    page.set_content(HTML.replace('<html lang="pt-BR">','<html lang="pt-BR" data-contas-native-toolbar>',1))
    page.evaluate(FIXTURE)
    first=page.locator('[data-finance-month="0"]')
    assert page.locator('[data-finance-month]').count()==12
    assert first.locator('.month-header-title').inner_text()=='Janeiro'
    assert first.locator('.month-header-subtitle').count()==0
    assert first.locator('.month-header-icon svg').is_visible()
    assert page.locator('.finance-navigation').is_hidden()
    original=page.evaluate('JSON.stringify(book.data.sheets)')
    # Both heading levels stay aligned when zooming and scrolling across the year.
    for zoom in [100,130]:
        page.evaluate('(zoom)=>setSheetZoom(zoom)',zoom)
        month=first.bounding_box()
        period=page.locator('[data-col-index="5"]').bounding_box()
        assert period['y']>=month['y']+month['height']-1
    page.evaluate('setSheetZoom(100)')
    page.mouse.move(1000,850)
    page.evaluate('hideHoverTooltip()')
    output=ROOT/'build'
    output.mkdir(exist_ok=True)
    page.screenshot(path=str(output/'contas-redesign-meses.png'))
    rect=page.locator('#grid').bounding_box()
    page.screenshot(path=str(output/'contas-redesign-cabecalhos-mensais.png'),clip={
        'x':rect['x'],'y':rect['y'],'width':rect['width'],'height':95})
    page.evaluate('window.runContasToolbarAction("editMode")')
    page.locator('[data-r="5"][data-c="5"]').click(button='right')
    menu=page.locator('.row-context-menu')
    for name in ['Editar valor','Copiar valor','Colar valor','Inserir linha acima','Inserir linha abaixo','Apagar esta linha','Mover para outra seção…','Propriedades']:
        item=menu.get_by_role('menuitem',name=name,exact=True)
        assert item.is_visible(),name
        assert item.locator('svg').count()==1,name
    assert menu.get_by_role('menuitem',name='Editar valor',exact=True).locator('kbd').inner_text()=='F2'
    assert menu.locator('[role="separator"]').count()>=2
    assert menu.get_by_role('menuitem',name='Copiar mês anterior',exact=True).count()==0
    page.mouse.move(1000,850)
    page.evaluate('hideHoverTooltip()')
    menu.screenshot(path=str(output/'contas-redesign-menu-contextual.png'))
    page.screenshot(path=str(output/'contas-redesign-meses-contexto.png'))
    menu.get_by_role('menuitem',name='Mais ações da célula',exact=True).click()
    assert menu.get_by_role('menuitem',name='Copiar mês anterior',exact=True).is_visible()
    page.keyboard.press('Escape')
    assert not menu.count()
    assert page.evaluate('JSON.stringify(book.data.sheets)')==original
    assert not errors,errors
    browser.close()
    print('PASS: monthly wallet/title, zoom alignment, compact icons, F2, structural actions and expanded commands')
