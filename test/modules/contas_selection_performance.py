"""Repeatable click profiling with synthetic data. Timings are not CI limits."""
import json
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
label = sys.argv[1] if len(sys.argv)>1 else 'current'
editor = Path(sys.argv[2]) if len(sys.argv)>2 else ROOT/'assets/contas/editor.html'
html = editor.read_text(encoding='utf-8').replace(
    '/*ENGINE*/', (ROOT/'assets/contas/engine.js').read_text(encoding='utf-8'))

with sync_playwright() as p:
    browser = p.chromium.launch(channel='msedge', headless=True)
    results = []
    for full_table in [False, True]:
        page = browser.new_page(viewport={'width':1500,'height':950})
        page.set_content(html.replace('<html lang="pt-BR">','<html lang="pt-BR" data-contas-native-toolbar>',1))
        page.evaluate(r"""full=>{
          const s=Contas.Book.emptySheet('2027');s.cells={B4:{v:'-'},C4:{v:'Despesas'}};
          s.dimension='A1:AM604';s.freezeRows=3;s.freezeCols=4;s.panelRowsEnsured=true;
          s.panelVisibilityMigrated=true;s.panelEnds={4:605};s.merges=[];
          const note=Array.from({length:40},(_,i)=>'-1.00 - 01/01 - Item '+i+' - 01/01').join('\n');
          for(let r=5;r<=604;r++){
            s.cells['C'+r]={v:'Conta '+r};s.merges.push('C'+r+':D'+r);
            for(let m=0;m<12;m++){
              s.cells[Contas.ref(r,5+3*m)]={v:-40,note};
              s.cells[Contas.ref(r,6+3*m)]={f:Contas.ref(r,5+3*m)+'*2'};
            }
          }
          if(full){s.merges=s.merges.filter(x=>!/^C20[01]:/.test(x));s.merges.push('C200:C201');}
          loadBook({sheets:[s],styles:[{}],active:0,settings:{}});
          window.contasNativePointerBridge=true;
          window.clickMetrics={};
          const wrap=(owner,name)=>{const original=owner[name];owner[name]=function(...args){const t=performance.now();try{return original.apply(this,args);}finally{const m=clickMetrics[name]??={calls:0,ms:0};m.calls++;m.ms+=performance.now()-t;}};};
          for(const name of ['select','renderCellEditor','setupRowWindow','updateSelectionSum','refreshFormulaBar','revealCell','mark','updateAlignmentButtons'])wrap(window,name);
          for(const name of ['visibleRows','notePreview','style','namedCell'])wrap(book,name);
        }""", full_table)
        cdp = page.context.new_cdp_session(page)
        cdp.send('Profiler.enable')
        cdp.send('Profiler.start')
        result = page.evaluate("""async ()=>{
          const times=[],frames=[];const table=document.querySelector('#grid table');
          for(let i=0;i<12;i++){
            const row=6+i%6,column=i%2?8:5,td=gridCells.get(Contas.ref(row,column));
            const rect=td.getBoundingClientRect(),args={bubbles:true,cancelable:true,button:0,clientX:rect.left+20,clientY:rect.top+12};
            const start=performance.now();
            td.dispatchEvent(new MouseEvent('mousedown',{...args,buttons:1}));
            times.push(performance.now()-start);
            await new Promise(requestAnimationFrame);frames.push(performance.now()-start);
            td.dispatchEvent(new MouseEvent('mouseup',{...args,buttons:0}));
            td.dispatchEvent(new MouseEvent('click',{...args,buttons:0}));
          }
          const summary=values=>({medianMs:[...values].sort((a,b)=>a-b)[Math.floor(values.length/2)],maxMs:Math.max(...values)});
          return {windowed:rowWindow!==null,mountedCells:document.querySelectorAll('#grid td[data-r]').length,
            click:summary(times),nextFrame:summary(frames),metrics:clickMetrics,
            sameTable:table===document.querySelector('#grid table')};
        }""")
        profile = cdp.send('Profiler.stop')['profile']
        names = {node['id']:node['callFrame']['functionName'] for node in profile['nodes']}
        samples = {}
        for node in profile.get('samples',[]):
            name=names[node]
            samples[name]=samples.get(name,0)+1
        result['cpuSamples']=sorted(samples.items(),key=lambda pair:-pair[1])[:12]
        results.append(result)
        page.close()
    browser.close()
    output=ROOT/'build'/f'contas-selection-{label}.json'
    output.parent.mkdir(exist_ok=True)
    output.write_text(json.dumps(results,indent=2),encoding='utf-8')
    print(json.dumps(results,indent=2))
