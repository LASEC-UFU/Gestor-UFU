"""Keyed presentation updates: sections, dependencies, offscreen cells and drafts."""
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
html = (ROOT/'assets/contas/editor.html').read_text(encoding='utf-8').replace(
    '/*ENGINE*/', (ROOT/'assets/contas/engine.js').read_text(encoding='utf-8'))
with sync_playwright() as p:
    browser = p.chromium.launch(channel='msedge', headless=True)
    page = browser.new_page(viewport={'width':1500,'height':950})
    errors = []
    page.on('pageerror', lambda error: errors.append(str(error)))
    page.set_content(html)
    page.evaluate("""()=>{
      const s=Contas.Book.emptySheet('2027');s.cells={B4:{v:'-'},C4:{v:'Despesas'},B210:{v:'-'},C210:{v:'Outro'}};
      s.dimension='A1:AM410';s.panelRowsEnsured=true;s.panelVisibilityMigrated=true;
      s.freezeRows=3;s.freezeCols=4;s.collapsed=[];s.merges=[];
      for(let r=5;r<=410;r++)if(r!==210){s.cells['C'+r]={v:'Conta '+r};s.cells['E'+r]={v:r};s.cells['F'+r]={f:'E'+r+'*2'};}
      s.cells.H5={f:'ROUND(F5/100,0)'};s.cells.I5={f:'H5+1'};s.cells.K5={f:'100+1'};s.cells.E6={f:'E5+1'};
      s.cells.E400={f:'E5*3'};
      s.cf=[{type:'expression',formula:['E5>10'],ranges:'F5:F5',priority:1,style:{fg:'#ff0000'}}];
      loadBook({sheets:[s],styles:[{}],settings:{},active:0});
      window.table=$('grid').querySelector('table');window.unrelated=gridCells.get('K5');
      window.counts={};const wrap=(o,n)=>{const f=o[n];o[n]=function(...a){counts[n]=(counts[n]||0)+1;return f.apply(this,a);};};
      for(const n of ['render','paintCellStyle'])wrap(window,n);
      window.formulas=[];const formula=book.formula;book.formula=function(source,...args){formulas.push(source);return formula.call(this,source,...args);};
      window.cellWrites=[];new MutationObserver(changes=>{for(const change of changes){const td=change.target.closest?.('td[data-r]');if(td)cellWrites.push(Contas.ref(Number(td.dataset.r),Number(td.dataset.c)));}}).observe(table,{subtree:true,characterData:true,childList:true,attributes:true});
    }""")
    page.evaluate('toggleCard(210);toggleCard(210)')
    assert page.evaluate('counts.render||0') == 0
    assert page.evaluate('formulas.length') == 0
    assert page.evaluate('cellWrites.includes("K5")') is False
    page.evaluate("counts={};cellWrites=[];mutate(()=>book.edit(5,5,6));")
    assert page.locator('[data-r="5"][data-c="5"]').inner_text().endswith('6,00')
    assert page.locator('[data-r="5"][data-c="6"]').inner_text().endswith('12,00')
    assert page.locator('[data-r="6"][data-c="5"]').inner_text().endswith('7,00')
    assert page.evaluate('counts.render||0') == 0
    assert page.evaluate('formulas.includes("100+1")||formulas.includes("H5+1")') is False
    assert page.evaluate('cellWrites.includes("K5")||cellWrites.includes("I5")') is False
    # An unevaluated offscreen formula is computed on first materialization.
    assert page.evaluate('!rowDomCache.has(400)')
    page.evaluate('select(400,5);revealCell(400,5)')
    assert page.locator('[data-r="400"][data-c="5"]').inner_text().endswith('18,00')
    page.evaluate("select(5,5);revealCell(5,5);mutate(()=>book.edit(5,5,20));")
    assert page.evaluate('pendingCellPaint.has(400)')
    assert page.locator('[data-r="5"][data-c="6"]').evaluate('(el)=>el.style.color') == 'rgb(255, 0, 0)'
    page.evaluate('formulas=[];mutate(()=>book.edit(5,5,undefined,"note only"));')
    assert page.evaluate('formulas.length') == 0
    page.evaluate('openCellNotes(5,5)')
    panel=page.locator('.cell-notes-panel')
    panel.locator('[data-note-field=value]').first.fill('35')
    page.evaluate('window.draftField=document.activeElement;toggleCard(210);toggleCard(210)')
    assert page.evaluate('draftField.isConnected&&document.activeElement===draftField')
    panel.get_by_role('button',name='Salvar',exact=True).click()
    assert page.evaluate('counts.render||0') == 0
    assert page.evaluate("table===$('grid').querySelector('table')&&unrelated===gridCells.get('K5')")
    page.evaluate('book.sheet.freezeRows=6;render();toggleCard(4);toggleCard(4)')
    assert page.locator('[data-r="5"][data-c="5"]').evaluate('(el)=>parseFloat(el.style.top)') > 95
    assert not errors, errors
    browser.close()
print('PASS: section deltas, dependent cells, unchanged results, conditional styles, deferred offscreen cells and drafts')
