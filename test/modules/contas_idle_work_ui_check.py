"""Warm repeated sections must reuse controls, spacers, heights and computations."""
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT=Path(__file__).resolve().parents[2]
html=(ROOT/'assets/contas/editor.html').read_text(encoding='utf-8').replace(
    '/*ENGINE*/',(ROOT/'assets/contas/engine.js').read_text(encoding='utf-8'))
with sync_playwright() as p:
    browser=p.chromium.launch(channel='msedge',headless=True)
    page=browser.new_page(viewport={'width':1600,'height':950})
    errors=[]
    page.on('pageerror',lambda error:errors.append(str(error)))
    page.set_content(html)
    page.evaluate("""()=>{
      const s=Contas.Book.emptySheet('2027');s.dimension='A1:AM260';s.cells={B4:{v:'-'},C4:{v:'Despesas'},B80:{v:'-'},C80:{v:'Outras'}};
      s.freezeRows=3;s.freezeCols=4;s.panelRowsEnsured=true;s.panelVisibilityMigrated=true;s.merges=[];
      for(let r=5;r<=260;r++)if(r!==80){s.cells['C'+r]={v:'Conta '+r};s.cells['E'+r]={v:r};s.cells['F'+r]={f:'E'+r+'*2'};}
      loadBook({sheets:[s],styles:[{}],settings:{},active:0});book.setCardType(4,'dual');render();
      for(const row of renderedRows)ensureRenderedRow(row);
      showCardArea(4,'actual');for(const row of renderedRows)ensureRenderedRow(row);
      showCardArea(4,'planned');for(const row of renderedRows)ensureRenderedRow(row);
      $('grid').scrollTop=0;syncRowWindow();
    }""")
    page.wait_for_timeout(100)
    result=page.evaluate("""async()=>{
      const header=rowDomCache.get(4),icon=header.querySelector('.section-icon'),count=header.querySelector('.section-count'),actions=header.querySelector('.section-actions'),cacheSize=rowDomCache.size;
      window.idle={rect:0,create:0,formula:0,count:0,scan:0,updates:0};
      const rect=Element.prototype.getBoundingClientRect;Element.prototype.getBoundingClientRect=function(...a){idle.rect++;return rect.apply(this,a);};
      const create=document.createElement;document.createElement=function(...a){idle.create++;return create.apply(this,a);};
      for(const[name,key]of [['formula','formula'],['directCardRows','count'],['visibleRows','scan']]){const f=book[name];book[name]=function(...a){idle[key]++;return f.apply(this,a);};}
      const update=updateSectionVisibility;window.updateSectionVisibility=function(...a){idle.updates++;return update.apply(this,a);};
      // Prime the two cached visibility states and the reusable spacer pool.
      toggleCard(4);toggleCard(4);await new Promise(requestAnimationFrame);
      for(const key of Object.keys(idle))idle[key]=0;
      for(let i=0;i<120;i++){toggleCard(4);await new Promise(requestAnimationFrame);}
      const cycles={...idle};
      for(const key of Object.keys(idle))idle[key]=0;
      for(let i=0;i<100;i++)showCardArea(4,'planned');
      return {cycles,noops:idle,sameIcon:icon===header.querySelector('.section-icon'),sameCount:count===header.querySelector('.section-count'),sameActions:actions===header.querySelector('.section-actions'),cacheStable:cacheSize===rowDomCache.size,visibilityCache:financialRowsCache.size,spacers:rowWindow.spacers.size};
    }""")
    assert result['cycles']=={'rect':0,'create':0,'formula':0,'count':0,'scan':0,'updates':120},result
    assert all(value==0 for value in result['noops'].values()),result
    assert result['sameIcon'] and result['sameCount'] and result['sameActions'] and result['cacheStable'],result
    assert result['visibilityCache']<=8 and result['spacers']<=3,result
    # Reuse spacers even when a completely collapsed table stops virtualization.
    single=page.evaluate("""async()=>{
      actions.collapse();toggleCard(4);toggleCard(4);toggleCard(4);await new Promise(requestAnimationFrame);
      for(const key of Object.keys(idle))idle[key]=0;
      for(let i=0;i<40;i++){toggleCard(4);await new Promise(requestAnimationFrame);}
      return {...idle};
    }""")
    assert single=={'rect':0,'create':0,'formula':0,'count':0,'scan':0,'updates':40},single
    global_noops=page.evaluate("""async()=>{
      actions.expand();await new Promise(requestAnimationFrame);
      for(const key of Object.keys(idle))idle[key]=0;
      for(let i=0;i<100;i++)actions.expand();
      const expanded={...idle};
      actions.collapse();await new Promise(requestAnimationFrame);
      for(const key of Object.keys(idle))idle[key]=0;
      for(let i=0;i<100;i++)actions.collapse();
      return {expanded,collapsed:{...idle}};
    }""")
    assert all(value==0 for counts in global_noops.values() for value in counts.values()),global_noops
    page.evaluate('toggleCard(4)')
    # Formatting still invalidates measured heights instead of trusting stale geometry.
    page.evaluate('select(5,5);revealCell(5,5);applyStyle({size:30})')
    assert page.locator('[data-r="5"][data-c="5"]').evaluate('(el)=>el.getBoundingClientRect().height')>45
    assert page.evaluate('''()=>{animateWheel(0,400);const active=wheelMotion!==null;toggleCard(4);return active&&wheelMotion===null;}''')
    assert not errors,errors
    browser.close()
print('PASS: 120 warm cycles with zero recalculation, geometry reads, creation, scans/counts; unchanged controls and no-op area requests')
