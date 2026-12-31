"""Section changes must not repeatedly traverse an unchanged large selection."""
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT=Path(__file__).resolve().parents[2]
html=(ROOT/'assets/contas/editor.html').read_text(encoding='utf-8').replace(
    '/*ENGINE*/',(ROOT/'assets/contas/engine.js').read_text(encoding='utf-8'))
with sync_playwright() as p:
    browser=p.chromium.launch(channel='msedge',headless=True)
    page=browser.new_page(viewport={'width':1500,'height':850})
    errors=[]
    page.on('pageerror',lambda e:errors.append(str(e)))
    page.set_content(html)
    page.evaluate("""()=>{
      const s=Contas.Book.emptySheet('2027');s.dimension='A1:AM300';s.cells={};s.merges=[];
      s.panelRowsEnsured=true;s.panelVisibilityMigrated=true;s.freezeRows=3;s.freezeCols=4;
      for(let r=4;r<=300;r++){
        const header=[4,100,180].includes(r);s.cells['C'+r]={v:header?'Seção '+r:'Conta '+r};
        if(header)s.cells['B'+r]={v:'-',presentationColumns:'planned'};
        s.merges.push('C'+r+':D'+r);
        for(let m=0;m<12;m++){
          s.cells[Contas.ref(r,5+m*3)]={v:-r};s.merges.push(Contas.ref(r,5+m*3)+':'+Contas.ref(r,6+m*3));
        }
      }
      loadBook({sheets:[s],styles:[{}],settings:{},active:0});
      for(const r of renderedRows)ensureRenderedRow(r);
      select(5,5);select(300,39,true);revealCell(180,3);
    }""")
    result=page.evaluate("""async()=>{
      toggleCard(180);await new Promise(requestAnimationFrame);toggleCard(180);await new Promise(requestAnimationFrame);
      let calls=0,values=0;const stats=book.selectionStats,value=book.value;
      book.selectionStats=function(...a){calls++;return stats.apply(this,a);};
      book.value=function(...a){values++;return value.apply(this,a);};
      const size=rowDomCache.size,table=$('grid').querySelector('table');
      for(let i=0;i<60;i++){toggleCard(180);await new Promise(requestAnimationFrame);}
      return {calls,values,stable:size===rowDomCache.size&&table===$('grid').querySelector('table'),cache:selectionSumCache.size};
    }""")
    assert result['calls']==0 and result['values']==0,result
    assert result['stable'] and result['cache']<=8,result
    # Editing a value invalidates the cached aggregate immediately.
    page.evaluate('mutate(()=>book.edit(5,5,-900));')
    assert page.evaluate("""()=>{
      const expected=book.selectionStats(...anchor,...selection,columnSelection?.columns,renderedVisibleRows);
      return selectionSumPaint.sum===expected.sum&&selectionSumPaint.count===expected.count;
    }""")
    # Restored rows show their actual values, including rows first mounted far away.
    page.evaluate('toggleCard(180);toggleCard(180);revealCell(280,5)')
    assert page.locator('[data-r="280"][data-c="5"]').inner_text().endswith('280,00')
    # Removing a long bottom section must settle on a valid destination immediately.
    page.evaluate('revealCell(180,3);toggleCard(180)')
    before=page.evaluate("[$('grid').scrollTop,rowWindow.first,rowWindow.last]")
    page.wait_for_timeout(100)
    assert page.evaluate("[$('grid').scrollTop,rowWindow.first,rowWindow.last]")==before
    assert not errors,errors
    browser.close()
print('PASS: 60 section changes with a large merged selection reuse aggregates; edits invalidate, values remain visible and bottom collapse settles')
