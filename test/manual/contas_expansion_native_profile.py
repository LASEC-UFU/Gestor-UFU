"""Manual native-input-to-present measurement. Requires the isolated debug host.

Run with: python test/manual/contas_expansion_native_profile.py --pid PID --cycles 40
No workbook values or notes are included in the report.
"""
import argparse
import ctypes,time,json,sys
from ctypes import wintypes as w
from pathlib import Path
from playwright.sync_api import sync_playwright
u=ctypes.windll.user32;g=ctypes.windll.gdi32
u.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))
u.GetDC.argtypes=[w.HWND];u.GetDC.restype=w.HDC;u.ReleaseDC.argtypes=[w.HWND,w.HDC]
g.GetPixel.argtypes=[w.HDC,ctypes.c_int,ctypes.c_int];g.GetPixel.restype=w.DWORD
u.SetWindowPos.argtypes=[w.HWND,w.HWND,ctypes.c_int,ctypes.c_int,ctypes.c_int,ctypes.c_int,w.UINT]
u.PostMessageW.argtypes=[w.HWND,w.UINT,w.WPARAM,w.LPARAM]
args=argparse.ArgumentParser()
args.add_argument('--pid',type=int,required=True)
args.add_argument('--cycles',type=int,default=40)
args.add_argument('--row',type=int,default=5)
args.add_argument('--label',default='current')
args.add_argument('--warm',action='store_true')
args.add_argument('--port',type=int,default=9236)
args.add_argument('--full-page',action='store_true')
args.add_argument('--select-all',action='store_true')
opts=args.parse_args()
windows=[]
@ctypes.WINFUNCTYPE(w.BOOL,w.HWND,w.LPARAM)
def discover(hwnd,param):
 pid=w.DWORD();u.GetWindowThreadProcessId(hwnd,ctypes.byref(pid))
 if pid.value==opts.pid:
  name=ctypes.create_unicode_buffer(100);u.GetClassNameW(hwnd,name,100)
  windows.append({'hwnd':hwnd,'class':name.value})
 return True
u.EnumWindows(discover,0)
for item in windows[:]:u.EnumChildWindows(item['hwnd'],discover,0)
main=next(x['hwnd'] for x in windows if x['class']=='FLUTTER_RUNNER_WIN32_WINDOW')
child=next(x['hwnd'] for x in windows if x['class']=='FLUTTERVIEW')
u.ShowWindow(main,4);u.ShowWindow(child,4)
u.SetWindowPos(main,ctypes.c_void_p(-1),0,0,0,0,0x0010|0x0001|0x0002|0x0040)
with sync_playwright() as p:
 browser=p.chromium.connect_over_cdp(f'http://127.0.0.1:{opts.port}');page=browser.contexts[0].pages[0]
 if opts.full_page:page=next(candidate for context in browser.contexts for candidate in context.pages if candidate.locator('#grid').count())
 ready='()=>typeof book!=="undefined"&&book!==null' if opts.full_page else '()=>window.nativeProfileReady===true'
 page.wait_for_function(ready)
 page.reload();page.wait_for_function(ready)
 if opts.full_page:page.evaluate('window.nativeFlutterEvents=[]')
 if opts.warm:
  page.evaluate('''()=>{const collapsed=book.sheet.collapsed.slice();actions.expand();for(const row of renderedRows)ensureRenderedRow(row);book.sheet.collapsed=collapsed;updateSectionVisibility();$('grid').scrollTop=0;}''')
 page.evaluate('''row=>{if(!renderedRowNumbers.has(row)){book.sheet.collapsed=(book.sheet.collapsed||[]).filter(start=>!(start<row&&row<book.panelRange(start).end));for(const start of book.cardScopes(row))book.openCard(start,book.cardArea(row,start)==='actual'?'actual':'planned');updateSectionVisibility();}}''',opts.row)
 if opts.select_all:page.evaluate('''()=>{anchor=[4,2];selection=[book.structure().limit,39];updateSelectionSum();}''')
 page.evaluate('''()=>{window.nativeSamples=[];window.marker=document.createElement('div');marker.style.cssText='position:fixed;right:2px;top:2px;width:30px;height:30px;z-index:999999;background:rgb(0,255,0);pointer-events:none';document.body.append(marker);const old=toggleCard;window.markerFlip=false;window.toggleCard=function(row){const start=Date.now();old(row);markerFlip=!markerFlip;marker.style.background=markerFlip?'rgb(255,0,0)':'rgb(0,255,0)';const sample={row,start,end:Date.now(),handlerMs:Date.now()-start};nativeSamples.push(sample);requestAnimationFrame(()=>sample.raf=Date.now());};}''')
 u.ShowWindow(main,4);u.ShowWindow(child,4);u.SetWindowPos(main,ctypes.c_void_p(-1),0,0,0,0,0x0010|0x0001|0x0002|0x0040)
 time.sleep(.5)
 rect=w.RECT();u.GetClientRect(child,ctypes.byref(rect));view=page.evaluate('({w:innerWidth,h:innerHeight})');scale=rect.right/view['w'];gap=rect.bottom-view['h']*scale
 mx=int((view['w']-15)*scale);my=int(gap+15*scale);dc=u.GetDC(child)
 baseline=g.GetPixel(dc,mx,my)
 if baseline not in [255,65280]:raise RuntimeError('Profiling window must be visible and unobscured before measuring')
 print(json.dumps({'scale':scale,'client':[rect.right,rect.bottom],'markerBaseline':baseline}))
 results=[]
 for i in range(opts.cycles):
  point=page.evaluate('''row=>{ensureRenderedRow(row);const b=gridCells.get(Contas.ref(row,2)).getBoundingClientRect();return{x:b.left+b.width/2,y:b.top+b.height/2};}''', opts.row)
  x=int(point['x']*scale);y=int(gap+point['y']*scale);pos=(y<<16)|(x&65535)
  baseline=g.GetPixel(dc,mx,my);count=page.evaluate('nativeSamples.length');start=time.time()*1000
  u.PostMessageW(child,0x0200,0,pos);u.PostMessageW(child,0x0201,1,pos)
  time.sleep(.015);u.PostMessageW(child,0x0202,0,pos)
  changed=None
  limit=time.perf_counter()+4
  while time.perf_counter()<limit:
   color=g.GetPixel(dc,mx,my)
   if color!=baseline and color in [255,65280]:changed=time.time()*1000;break
   time.sleep(.002)
  samples=page.evaluate('nativeSamples')
  results.append({'presentMs':None if changed is None else changed-start,'inputToDomMs':samples[-1]['start']-start if len(samples)>count else None,'sample':samples[-1] if len(samples)>count else None,'color':g.GetPixel(dc,mx,my)})
  time.sleep(.35)
 u.ReleaseDC(child,dc)
 result={'results':results,'flutterEvents':page.evaluate('nativeFlutterEvents.slice(-35)'), 'backgroundSync':page.evaluate('()=>window.syncProfileTimes||[]'), 'viewDirectoryCalls':page.evaluate('()=>window.viewDirectoryCalls||0')}
 Path('build').mkdir(exist_ok=True)
 Path(f'build/contas-native-{opts.label}.json').write_text(json.dumps(result,indent=2));print(json.dumps(results,indent=2))
