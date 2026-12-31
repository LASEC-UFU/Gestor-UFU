"""Long synthetic session: warm all rows, then measure repeated section changes.

No CI timing threshold. Optional second argument selects an older editor HTML.
"""
import json
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
label = sys.argv[1] if len(sys.argv) > 1 else 'current'
editor = Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT/'assets/contas/editor.html'
html = editor.read_text(encoding='utf-8').replace(
    '/*ENGINE*/', (ROOT/'assets/contas/engine.js').read_text(encoding='utf-8'))
with sync_playwright() as p:
    browser = p.chromium.launch(channel='msedge', headless=True)
    page = browser.new_page(viewport={'width':1800,'height':950})
    page.set_content(html)
    page.evaluate(r"""()=>{
      const s=Contas.Book.emptySheet('2027');s.dimension='A1:AM243';s.cells={};s.merges=[];
      s.freezeRows=3;s.freezeCols=4;s.panelRowsEnsured=true;s.panelVisibilityMigrated=true;
      const note=Array.from({length:30},(_,i)=>'-1.00 - 01/01 - Item '+i+' - 01/01').join('\n');
      for(let r=4;r<=243;r++){
        const header=(r-4)%16===0;s.cells['C'+r]={v:header?'Secao '+r:'Conta '+r};
        if(header)s.cells['B'+r]={v:'-'};
        for(let m=0;m<12;m++){
          s.cells[Contas.ref(r,5+m*3)]=header?{f:'SUM('+Contas.ref(r+1,5+m*3)+':'+Contas.ref(r+15,5+m*3)+')'}:{v:-30,note};
          s.cells[Contas.ref(r,6+m*3)]=header?{v:0}:{f:Contas.ref(r,5+m*3)+'*2'};
        }
        s.merges.push('C'+r+':D'+r);
      }
      loadBook({sheets:[s],styles:[{}],settings:{},active:0});
      book.setCardType(4,'dual');render();
      actions.expand();for(const row of renderedRows)ensureRenderedRow(row);
      showCardArea(4,'actual');for(const row of renderedRows)ensureRenderedRow(row);
      showCardArea(4,'planned');for(const row of renderedRows)ensureRenderedRow(row);
      $('grid').scrollTop=0;
      window.sweep={geometry:0,create:0,formula:0,countRows:0,mutations:0,save:0};
      const rect=Element.prototype.getBoundingClientRect;Element.prototype.getBoundingClientRect=function(...args){sweep.geometry++;return rect.apply(this,args);};
      const create=document.createElement;document.createElement=function(...args){sweep.create++;return create.apply(this,args);};
      const formula=book.formula;book.formula=function(...args){sweep.formula++;return formula.apply(this,args);};
      const count=book.directCardRows;book.directCardRows=function(...args){sweep.countRows++;return count.apply(this,args);};
      new MutationObserver(changes=>sweep.mutations+=changes.length).observe($('grid'),{subtree:true,attributes:true,childList:true,characterData:true});
      window.chrome={webview:{postMessage(message){if(message.type==='saveView')sweep.save++;}}};
    }""")
    cdp=page.context.new_cdp_session(page)
    cdp.send('Performance.enable')
    before={v['name']:v['value'] for v in cdp.send('Performance.getMetrics')['metrics']}
    result=page.evaluate("""async()=>{
      const batches=[];
      for(let batch=0;batch<4;batch++){
        const prior={...sweep},times=[];
        for(let i=0;i<40;i++){
          const start=performance.now();toggleCard(i%4<2?4:20);times.push(performance.now()-start);
          await new Promise(requestAnimationFrame);
          if(i%10===9)await new Promise(resolve=>setTimeout(resolve,230));
        }
        times.sort((a,b)=>a-b);
        batches.push({medianMs:times[20],maxMs:times.at(-1),counts:Object.fromEntries(Object.keys(sweep).map(key=>[key,sweep[key]-prior[key]])),cached:rowDomCache.size,mounted:$('grid').querySelectorAll('tr').length});
      }
      return {batches,totals:sweep};
    }""")
    after={v['name']:v['value'] for v in cdp.send('Performance.getMetrics')['metrics']}
    result['browser']={key:after[key]-before[key] for key in ['LayoutCount','LayoutDuration','RecalcStyleCount','RecalcStyleDuration','ScriptDuration']}
    browser.close()
output=ROOT/'build'/f'contas-long-session-{label}.json'
output.parent.mkdir(exist_ok=True)
output.write_text(json.dumps(result,indent=2),encoding='utf-8')
print(json.dumps(result,indent=2))
