"""Native section pixels without the extra marker used by the earlier profiler.

Only the native down/up occurs between baseline and the observed section pixels.
Requires the isolated CONTAS_PROFILE_PAGE host; never opens financial storage.
"""
import argparse,ctypes,json,time,urllib.request
from pathlib import Path
from ctypes import wintypes as w
from playwright.sync_api import sync_playwright

args=argparse.ArgumentParser();args.add_argument('--pid',type=int,required=True)
args.add_argument('--port',type=int,required=True);args.add_argument('--label',default='capture')
args.add_argument('--row',type=int,default=80);args.add_argument('--cycles',type=int,default=40)
args.add_argument('--maximized',action='store_true');args.add_argument('--resize-probe',action='store_true')
args.add_argument('--synthetic',action='store_true',help='Create an in-memory workbook in the isolated host')
opts=args.parse_args();u=ctypes.windll.user32;k=ctypes.windll.kernel32;g=ctypes.windll.gdi32
u.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))
k.OpenProcess.argtypes=[w.DWORD,w.BOOL,w.DWORD];k.OpenProcess.restype=w.HANDLE
k.QueryFullProcessImageNameW.argtypes=[w.HANDLE,w.DWORD,w.LPWSTR,ctypes.POINTER(w.DWORD)]
k.CloseHandle.argtypes=[w.HANDLE];u.PostMessageW.argtypes=[w.HWND,w.UINT,w.WPARAM,w.LPARAM]
u.GetDC.argtypes=[w.HWND];u.GetDC.restype=w.HDC;u.ReleaseDC.argtypes=[w.HWND,w.HDC]
u.SetWindowPos.argtypes=[w.HWND,w.HWND,ctypes.c_int,ctypes.c_int,ctypes.c_int,ctypes.c_int,w.UINT]
g.GetPixel.argtypes=[w.HDC,ctypes.c_int,ctypes.c_int];g.GetPixel.restype=w.DWORD
process=k.OpenProcess(0x1000,False,opts.pid);name=ctypes.create_unicode_buffer(32768);length=w.DWORD(32768)
try:
 if not process or not k.QueryFullProcessImageNameW(process,0,name,ctypes.byref(length)):raise RuntimeError('Cannot verify isolated host')
 expected=[Path.cwd()/'build/windows/x64/runner'/mode/'GestorUFU.exe' for mode in ['Debug','Release']]
 expected.append(Path.cwd()/'build/contas-capture-baseline/GestorUFU.exe')
 expected.append(Path.cwd()/'build/contas-ci-profile/GestorUFU.exe')
 if Path(name.value).resolve() not in [path.resolve() for path in expected]:raise RuntimeError('Refusing an installed or unrelated process')
finally:
 if process:k.CloseHandle(process)
windows=[]
@ctypes.WINFUNCTYPE(w.BOOL,w.HWND,w.LPARAM)
def find(hwnd,_):
 pid=w.DWORD();u.GetWindowThreadProcessId(hwnd,ctypes.byref(pid))
 if pid.value==opts.pid:
  name=ctypes.create_unicode_buffer(100);u.GetClassNameW(hwnd,name,100);windows.append((hwnd,name.value))
 return True
u.EnumWindows(find,0)
for hwnd,_ in windows[:]:u.EnumChildWindows(hwnd,find,0)
main=next(hwnd for hwnd,name in windows if name=='FLUTTER_RUNNER_WIN32_WINDOW')
child=next(hwnd for hwnd,name in windows if name=='FLUTTERVIEW')
with sync_playwright() as p:
 deadline=time.perf_counter()+30
 while True:
  try:
   with urllib.request.urlopen(f'http://127.0.0.1:{opts.port}/json/version',timeout=1):break
  except OSError:
   if time.perf_counter()>deadline:raise RuntimeError('Isolated host did not open its profiling port')
   time.sleep(.2)
 browser=p.chromium.connect_over_cdp(f'http://127.0.0.1:{opts.port}')
 while True:
  page=next((page for context in browser.contexts for page in context.pages if page.locator('#grid').count()),None)
  if page:break
  if time.perf_counter()>deadline:raise RuntimeError('Isolated host did not load the Contas page')
  time.sleep(.2)
 if opts.synthetic:
  page.wait_for_function('()=>typeof Contas!=="undefined"&&typeof loadBook==="function"')
  opts.row=page.evaluate("""()=>{
   loadBook({version:1,name:'Diagnostico isolado',styles:[{bg:'#ffffff',fg:'#172033'}],sheets:[Contas.Book.emptySheet('2027')],rules:[],pending:[],seen:[],active:0});
   book.addPanel('Antes da secao',Array.from({length:70},(_,i)=>'Linha '+i),'#fff','#172033');
   const row=book.addPanel('Secao de teste',Array.from({length:180},(_,i)=>'Conta '+i),'#fde68a','#172033');
   book.addPanel('Depois da secao',Array.from({length:100},(_,i)=>'Outra linha '+i),'#dbeafe','#172033');
   render();return row;
  }""")
 page.wait_for_function('()=>typeof book!=="undefined"&&!!book')
 u.ShowWindow(main,3 if opts.maximized else 4);u.ShowWindow(child,4)
 u.SetWindowPos(main,ctypes.c_void_p(-1),0,0,0,0,0x0010|0x0001|0x0002|0x0040)
 page.evaluate("""row=>{
   book.sheet.collapsed=(book.sheet.collapsed||[]).filter(start=>!(start<row&&row<book.panelRange(start).end));
   for(const start of book.cardScopes(row))book.openCard(start,book.cardArea(row,start)==='actual'?'actual':'planned');
   if(!book.sheet.collapsed.includes(row))book.sheet.collapsed.push(row);
   updateSectionVisibility();revealCell(row,3);
   const td=gridCells.get(Contas.ref(row,3)),grid=$('grid');
   grid.scrollTop+=td.getBoundingClientRect().top-grid.getBoundingClientRect().top-financialHeaderHeight()-8;
   syncRowWindow();
 }""",opts.row)
 time.sleep(.5);results=[];dc=u.GetDC(child)
 try:
  for cycle in range(opts.cycles):
   point=page.evaluate("""row=>{
     const button=gridCells.get(Contas.ref(row,2)).getBoundingClientRect(),name=gridCells.get(Contas.ref(row,3)).getBoundingClientRect();
     return {x:button.left+button.width/2,y:button.top+button.height/2,sampleX:name.right-12,sampleY:name.bottom+18*sheetZoom()/100,w:innerWidth,h:innerHeight,collapsed:book.sheet.collapsed.includes(row)};
   }""",opts.row)
   rect=w.RECT();u.GetClientRect(child,ctypes.byref(rect));scale=rect.right/point['w'];gap=rect.bottom-point['h']*scale
   x=int(point['x']*scale);y=int(gap+point['y']*scale)
   sx=int(point['sampleX']*scale);sy=int(gap+point['sampleY']*scale)
   baseline=g.GetPixel(dc,sx,sy)
   if baseline==0xffffffff:raise RuntimeError('Section sample is outside the visible profiling window')
   pos=(y<<16)|(x&65535);start=time.perf_counter()
   u.PostMessageW(child,0x200,0,pos);u.PostMessageW(child,0x201,1,pos);time.sleep(.015);u.PostMessageW(child,0x202,0,pos)
   changed=None
   while time.perf_counter()-start<3:
    if g.GetPixel(dc,sx,sy)!=baseline:changed=(time.perf_counter()-start)*1000;break
    time.sleep(.002)
   collapsed=page.evaluate('row=>book.sheet.collapsed.includes(row)',opts.row)
   results.append({'cycle':cycle,'presentMs':changed,'wasCollapsed':point['collapsed'],'collapsed':collapsed,'toggledOnce':collapsed!=point['collapsed']})
   print(json.dumps(results[-1]),flush=True)
   time.sleep(.3)
  Path('build').mkdir(exist_ok=True);Path(f'build/contas-capture-{opts.label}.json').write_text(json.dumps(results,indent=2));print(json.dumps(results,indent=2))
  if opts.resize_probe:
   page.evaluate("""()=>{window.sizeProbe=document.createElement('div');sizeProbe.style.cssText='position:fixed;left:50px;top:100px;width:100px;height:20px;background:rgb(255,0,0);border:0;padding:0;z-index:2147483647;pointer-events:none';document.body.append(sizeProbe);} """)
   time.sleep(.3);resizes=[]
   for width,height in [(1280,720),(1600,900),(1900,1000),(1100,760)]*2:
    u.ShowWindow(main,9);start=time.perf_counter();u.SetWindowPos(main,ctypes.c_void_p(-1),10,10,width,height,0x0010|0x0040)
    dpi=u.GetDpiForWindow(child)/96;expected=round(100*dpi);measured=0;elapsed=None
    while time.perf_counter()-start<3:
     rect=w.RECT();u.GetClientRect(child,ctypes.byref(rect));redY=None
     for py in range(0,rect.bottom,3):
      if g.GetPixel(dc,round(100*dpi),py)==255:redY=py;break
     if redY is not None:
      measured=sum(g.GetPixel(dc,px,redY)==255 for px in range(min(rect.right,round(350*dpi))))
      if abs(measured-expected)<=2:elapsed=(time.perf_counter()-start)*1000;break
     time.sleep(.01)
    resizes.append({'size':[width,height],'expectedBarPixels':expected,'barPixels':measured,'settledMs':elapsed})
    time.sleep(.15)
   page.evaluate('sizeProbe.remove()')
   if opts.maximized:u.ShowWindow(main,3)
   Path(f'build/contas-capture-{opts.label}-resize.json').write_text(json.dumps(resizes,indent=2));print(json.dumps({'resizes':resizes},indent=2))
 finally:u.ReleaseDC(child,dc)
 if any(not result['toggledOnce'] or result['presentMs'] is None for result in results):
  raise RuntimeError('A native click did not toggle once and present the changed section pixels')
 if opts.resize_probe and any(result['settledMs'] is None for result in resizes):
  raise RuntimeError('The captured surface did not reach the expected physical size')
