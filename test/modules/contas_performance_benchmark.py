"""Manual synthetic benchmark; no CI timing threshold."""
from pathlib import Path
from playwright.sync_api import sync_playwright
import json,sys
root=Path(__file__).resolve().parents[2]
html=(root/'assets/contas/editor.html').read_text(encoding='utf-8').replace('/*ENGINE*/',(root/'assets/contas/engine.js').read_text(encoding='utf-8'))
with sync_playwright() as p:
 b=p.chromium.launch(channel='msedge',headless=True);page=b.new_page(viewport={'width':1500,'height':1000});page.set_content(html)
 page.evaluate("""()=>{const s={name:'2027',dimension:'A1:AM180',cells:{},rows:{},cols:{},merges:[],cf:[],collapsed:[],freezeRows:3,freezeCols:4,panelRowsEnsured:true,panelVisibilityMigrated:true,panelEnds:{6:121}};s.cells.B6={v:'-',s:0};s.cells.B6.cardModel={type:'dual',id:'bench',view:'planned'};s.cells.C6={v:'Despesas'};for(let r=7;r<=180;r++){s.cells['C'+r]={v:'Conta '+r};s.rows[r]={cardAreas:{bench:r<101?'planned':'actual'}};for(let m=0;m<12;m++){s.cells[Contas.ref(r,5+m*3)]={v:r/10};s.cells[Contas.ref(r,6+m*3)]={v:0};}}s.cells.B121={v:'-'};s.cells.C121={v:'Outro card'};for(let i=0;i<4;i++)s.cf.push({type:'cellIs',operator:'lessThan',formula:['0'],ranges:'E7:AM180',priority:i,style:{fg:'#ff0000'}});loadBook({active:0,styles:[{}],settings:{},sheets:[s]});}""")
 result=page.evaluate("""()=>{const out={};let t=performance.now();for(let i=0;i<6;i++)showCardArea(6,i%2?'planned':'actual');out.switchMeanMs=(performance.now()-t)/6;t=performance.now();selectPanelRows(7,40);out.selectRowsMs=performance.now()-t;select(7,5);select(26,5,true);t=performance.now();actions.color();out.color20Ms=performance.now()-t;return out;}""")
 print(json.dumps(result));(root/'build'/('bench-'+(sys.argv[1] if len(sys.argv)>1 else 'current')+'.json')).write_text(json.dumps(result),encoding='utf-8');b.close()
