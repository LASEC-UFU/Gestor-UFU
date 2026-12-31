"""Repeated section cycles include deferred bridge serialization; synthetic data only."""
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
    results = []
    for count in [300]:
        page = browser.new_page(viewport={'width':1500, 'height':950})
        page.set_content(html)
        page.evaluate(r"""count=>{
          const s=Contas.Book.emptySheet('2027');s.cells={B4:{v:'-'},C4:{v:'Despesas'}};
          s.dimension='A1:AM'+(count+4);s.freezeRows=3;s.freezeCols=4;
          s.panelRowsEnsured=true;s.panelVisibilityMigrated=true;s.merges=[];s.collapsed=[4];
          for(let r=5;r<=count+4;r++){
            s.cells['C'+r]={v:'Conta '+r};s.merges.push('C'+r+':D'+r);
            for(let m=0;m<12;m++){
              s.cells[Contas.ref(r,5+3*m)]={v:-r,note:'-1.00 - 01/01 - Item - 01/01'};
              s.cells[Contas.ref(r,6+3*m)]={f:Contas.ref(r,5+3*m)+'*2'};
            }
          }
          const note=Array.from({length:30},(_,i)=>'-1.00 - 01/01 - Item sintetico '+i+' - 01/01').join('\n');
          for(const cell of Object.values(s.cells))if(cell.note)cell.note=note;
          const sheets=Array.from({length:4},(_,i)=>({...structuredClone(s),name:String(2024+i)}));
          loadBook({sheets,styles:[{}],active:0,settings:{}});
          window.bridgeMetrics=[];
          window.chrome={webview:{postMessage(message){if(message.type==='save'||message.type==='saveView'){
            const t=performance.now(),encoded=JSON.stringify(message);JSON.parse(encoded);
            bridgeMetrics.push({type:message.type,ms:performance.now()-t,bytes:encoded.length});
          }}}};
          const first=performance.now();toggleCard(4);window.firstExpandMs=performance.now()-first;
          window.expansionMetrics={};
          const wrap=(owner,name)=>{const original=owner[name];owner[name]=function(...args){const t=performance.now();try{return original.apply(this,args);}finally{const m=expansionMetrics[name]??={calls:0,ms:0};m.calls++;m.ms+=performance.now()-t;}};};
          for(const name of ['render','setupRowWindow','financialRows','decorateFinancialRow','select','appendFinancialHead'])wrap(window,name);
          for(const name of ['cardColumns','visibleRows','directCardRows','style','value'])wrap(book,name);
        }""", count)
        cdp = page.context.new_cdp_session(page)
        cdp.send('Profiler.enable');cdp.send('Profiler.start')
        result = page.evaluate("""async()=>{
          const collapse=[],expand=[],frames=[];
          for(let i=0;i<12;i++){
            const t=performance.now();toggleCard(4);
            (i%2?expand:collapse).push(performance.now()-t);
            await new Promise(requestAnimationFrame);frames.push(performance.now()-t);await new Promise(resolve=>setTimeout(resolve,350));
          }
          const summary=xs=>({medianMs:[...xs].sort((a,b)=>a-b)[Math.floor(xs.length/2)],maxMs:Math.max(...xs)});
          return {bridgeMetrics,firstExpandMs,collapse:summary(collapse),expand:summary(expand),nextFrame:summary(frames),metrics:expansionMetrics};
        }""")
        profile = cdp.send('Profiler.stop')['profile']
        names = {node['id']:node['callFrame']['functionName'] for node in profile['nodes']}
        samples = {}
        for node in profile.get('samples', []):
            name = names[node];samples[name] = samples.get(name, 0)+1
        result.update(rows=count,cpuSamples=sorted(samples.items(),key=lambda pair:-pair[1])[:15])
        results.append(result);page.close()
    browser.close()
output=ROOT/'build'/f'contas-cumulative-{label}.json'
output.parent.mkdir(exist_ok=True)
output.write_text(json.dumps(results,indent=2),encoding='utf-8')
print(json.dumps(results,indent=2))
