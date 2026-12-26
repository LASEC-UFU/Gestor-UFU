"""Repeatable synthetic benchmark. Timing is reported, never used as a CI limit."""
import json
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
html = (ROOT / 'assets/contas/editor.html').read_text(encoding='utf-8').replace(
    '/*ENGINE*/', (ROOT / 'assets/contas/engine.js').read_text(encoding='utf-8'))

with sync_playwright() as p:
    browser = p.chromium.launch(channel='msedge', headless=True)
    page = browser.new_page(viewport={'width': 1500, 'height': 900})
    page.set_content(html)
    page.evaluate("""()=>{
      const s={name:'2027',dimension:'A1:AP260',cells:{},rows:{},cols:{},merges:[],cf:[],collapsed:[],freezeRows:3,freezeCols:4,panelRowsEnsured:true,panelVisibilityMigrated:true,panelEnds:{4:261}};
      s.cells.B4={v:'-',presentationColumns:'both'};s.cells.C4={v:'Despesas do Mês'};
      for(let r=5;r<=260;r++){
        s.cells['C'+r]={v:'Conta '+r};
        for(let m=0;m<12;m++){
          s.cells[Contas.ref(r,5+3*m)]={v:-r/10,note:'-1.00 - 01/01 - Item - 01/01\\nObservação'};
          s.cells[Contas.ref(r,6+3*m)]={f:'E'+r+'*2'};
        }
      }
      for(let m=0;m<12;m++)for(let c=5+3*m;c<=6+3*m;c++)s.cells[Contas.ref(4,c)]={f:'SUM('+Contas.ref(5,c)+':'+Contas.ref(260,c)+')'};
      const start=performance.now();loadBook({active:0,styles:[{}],settings:{},sheets:[s]});window.loadMs=performance.now()-start;
    }""")
    cdp = page.context.new_cdp_session(page)
    cdp.send('Performance.enable')
    cdp.send('Profiler.enable')
    cdp.send('Profiler.start')
    result = page.evaluate("""async ()=>{
      const result={loadMs,domCells:gridCells.size,mountedCells:document.querySelectorAll('#grid td[data-r]').length};
      const start=performance.now();for(let r=6;r<26;r++)select(r,5);result.selectMeanMs=(performance.now()-start)/20;
      openCellNotes(6,5);
      let scans=0,writes=0,renders=0;
      const originalColumns=financialColumns,originalRender=render;
      financialColumns=(...args)=>{scans++;return originalColumns(...args);};
      render=(...args)=>{renders++;return originalRender(...args);};
      window.chrome={webview:{postMessage(message){if(message.type==='save')writes++;}}};
      const metrics=[];const observer=new PerformanceObserver(list=>{for(const entry of list.getEntries())metrics.push(entry.duration);});observer.observe({type:'longtask',buffered:false});
      const grid=document.getElementById('grid'),frames=[];let previous=performance.now();
      for(let i=0;i<90;i++){
        await new Promise(requestAnimationFrame);const now=performance.now();frames.push(now-previous);previous=now;
        if(i%3===0)grid.dispatchEvent(new WheelEvent('wheel',{deltaY:120,bubbles:true,cancelable:true}));
      }
      stopWheelMotion();observer.disconnect();financialColumns=originalColumns;render=originalRender;
      frames.sort((a,b)=>a-b);
      Object.assign(result,{scrollColumnsCalls:scans,scrollWrites:writes,scrollRenders:renders,frameMedianMs:frames[Math.floor(frames.length*.5)],frameP95Ms:frames[Math.floor(frames.length*.95)],longTasks:metrics.length,longTaskMs:metrics.reduce((n,v)=>n+v,0)});
      return result;
    }""")
    profile = cdp.send('Profiler.stop')['profile']
    nodes = {node['id']: node['callFrame']['functionName'] for node in profile['nodes']}
    counts = {}
    for node_id in profile.get('samples', []):
        name = nodes[node_id]
        counts[name] = counts.get(name, 0) + 1
    result['cpuSamples'] = sorted(counts.items(), key=lambda pair: -pair[1])[:12]
    result['browserMetrics'] = {item['name']: item['value'] for item in cdp.send('Performance.getMetrics')['metrics'] if item['name'] in ['LayoutCount', 'LayoutDuration', 'RecalcStyleCount', 'RecalcStyleDuration', 'ScriptDuration']}
    browser.close()
    label = sys.argv[1] if len(sys.argv) > 1 else 'current'
    out = ROOT / 'build' / f'contas-scroll-{label}.json'
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(result, indent=2), encoding='utf-8')
    print(json.dumps(result, indent=2))
