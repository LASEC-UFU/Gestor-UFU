"""Section expansion must do bounded DOM work and preserve editing state."""
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
html = (ROOT/'assets/contas/editor.html').read_text(encoding='utf-8').replace(
    '/*ENGINE*/', (ROOT/'assets/contas/engine.js').read_text(encoding='utf-8'))

with sync_playwright() as p:
    browser = p.chromium.launch(channel='msedge', headless=True)
    page = browser.new_page(viewport={'width':1500, 'height':950})
    errors = []
    page.on('pageerror', lambda error: errors.append(str(error)))
    page.set_content(html)
    page.evaluate("""()=>{
      const s=Contas.Book.emptySheet('2027');s.cells={B4:{v:'-'},C4:{v:'Despesas'}};
      s.dimension='A1:AM604';s.panelRowsEnsured=true;s.panelVisibilityMigrated=true;
      s.freezeRows=3;s.freezeCols=4;s.collapsed=[4];s.merges=['E300:E302'];
      for(let r=5;r<=604;r++){
        s.cells['C'+r]={v:'Conta '+r};
        for(let m=0;m<12;m++){
          s.cells[Contas.ref(r,5+3*m)]={v:-r,note:'-'+r+'.00 - 01/01 - Item - 01/01'};
          s.cells[Contas.ref(r,6+3*m)]={f:Contas.ref(r,5+3*m)+'*2'};
        }
      }
      loadBook({sheets:[s],styles:[{}],active:0,settings:{}});
      window.originalCells=JSON.stringify(book.sheet.cells);
      window.table=$('grid').querySelector('table');
      window.monthHead=table.querySelector('.finance-month-head');
      window.originalMerges=renderedMergeRanges;window.originalIndex=gridCells;
      window.work={};
      const wrap=(owner,name)=>{const original=owner[name];owner[name]=function(...args){work[name]=(work[name]||0)+1;return original.apply(this,args);};};
      wrap(window,'appendFinancialHead');wrap(book,'style');wrap(book,'cardColumns');
      toggleCard(4);
    }""")
    # First expansion creates only the viewport and required merge origins.
    assert page.evaluate('rowDomCache.size') < 80
    assert page.locator('#grid td[data-r]').count() < 1500
    assert page.evaluate('work.style') < 2000
    assert page.evaluate('work.appendFinancialHead||0') == 0
    assert page.evaluate('gridCells.get("E5").isConnected')
    assert page.evaluate('!gridRowHeaders.has(604)')
    page.evaluate('window.work={};toggleCard(4);toggleCard(4)')
    assert page.evaluate('work.style||0') <= 4  # Selection toolbar only.
    assert page.evaluate('work.cardColumns||0') <= 2  # Selected-cell visibility only.
    assert page.evaluate('work.appendFinancialHead||0') == 0
    assert page.evaluate("table===$('grid').querySelector('table')&&monthHead===table.querySelector('.finance-month-head')")
    assert page.evaluate('originalIndex===gridCells&&originalMerges===renderedMergeRanges')
    # Selecting/copying a large range paints existing cells without constructing the range.
    size = page.evaluate('rowDomCache.size')
    page.evaluate('select(5,6);select(604,6,true);captureCellClipboard()')
    assert page.evaluate('cellClipboard.block.entries.length') == 600
    assert page.evaluate('rowDomCache.size') == size
    page.evaluate('select(5,5)')
    # A scrollbar jump builds its destination on demand; keyboard navigation still works.
    page.evaluate("$('grid').scrollTop=$('grid').scrollHeight")
    page.wait_for_function('()=>gridRowHeaders.get(604)?.isConnected')
    assert page.locator('[data-r="604"][data-c="6"]').evaluate('(td)=>td.classList.contains("cell-copy")')
    assert page.evaluate('rowDomCache.size') < 100
    page.evaluate("select(600,5);revealCell(600,5);$('grid').focus()")
    page.keyboard.press('ArrowDown')
    assert page.evaluate('selection') == [601, 5]
    assert page.evaluate('gridCells.get("E601").isConnected')
    # A hidden row cannot be selected/copied through a stale cell index.
    page.evaluate('toggleCard(4)')
    assert page.evaluate('gridCells.get("E601")===undefined')
    page.evaluate('toggleCard(4);select(10,5);revealCell(10,5);openCellNotes(10,5)')
    field = page.locator('[data-note-field=value]').first
    field.fill('-123,45')
    page.evaluate('window.draftField=document.activeElement;toggleCard(4);toggleCard(4)')
    assert field.input_value() == '-123,45'
    assert page.evaluate('draftField.isConnected')
    assert page.evaluate('JSON.stringify(book.sheet.cells)===originalCells')
    # One monthly column must reuse its span maps even for rows never materialized.
    page.evaluate("cellNotes=null;book.setCardColumns(4,'planned','planned');render();window.spanMap=monthlySpans.get(500);toggleCard(4);toggleCard(4)")
    assert page.evaluate('monthlySpans.get(500)===spanMap')
    assert page.locator('[data-r="10"][data-c="5"]').get_attribute('colspan') == '2'
    # Formatting a range must not mount/materialize the entire sheet to measure it.
    size = page.evaluate('rowDomCache.size')
    page.evaluate('select(500,5);select(510,5,true);applyStyle({size:24})')
    assert page.evaluate('rowDomCache.size') == size
    page.evaluate('select(505,5);revealCell(505,5)')
    assert page.locator('[data-r="505"][data-c="5"]').evaluate('(td)=>td.getBoundingClientRect().height') > 40
    assert not errors, errors
    browser.close()
print('PASS: bounded first expansion, retained headers/indexes, lazy navigation, hidden cells and drafts')
