"""Measure a diagnostic full-app process without querying Dart during clicks.

CONTAS_PROFILE_WINDOWED=1 selects 1600x900. CONTAS_PROFILE_FOCUS_CYCLES=1
posts WM_ACTIVATE before each click to exercise Windows/WebView focus reentry.
It is a controlled focus scenario, not a recording of physical mouse actions.
CONTAS_PROFILE_PHYSICAL=1 injects Windows mouse input instead of posting button
messages. Leave CONTAS_PROFILE_FOCUS_CYCLES unset to observe natural focus.
Only timings, state and geometry are written; no workbook values are reported.
"""
import argparse,ctypes,json,os,random,threading,time,urllib.request,statistics
from ctypes import wintypes as w
from pathlib import Path
parser=argparse.ArgumentParser();parser.add_argument('--pid',required=True,type=int);parser.add_argument('--label',required=True);parser.add_argument('--cycles',type=int,default=60);parser.add_argument('--row',type=int,default=80)
opts=parser.parse_args();u=ctypes.windll.user32;g=ctypes.windll.gdi32
u.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))
u.GetDC.argtypes=[w.HWND];u.GetDC.restype=w.HDC;u.ReleaseDC.argtypes=[w.HWND,w.HDC]
u.PostMessageW.argtypes=[w.HWND,w.UINT,w.WPARAM,w.LPARAM]
u.SetWindowPos.argtypes=[w.HWND,w.HWND,ctypes.c_int,ctypes.c_int,ctypes.c_int,ctypes.c_int,w.UINT]
u.WindowFromPoint.argtypes=[w.POINT];u.WindowFromPoint.restype=w.HWND
g.GetPixel.argtypes=[w.HDC,ctypes.c_int,ctypes.c_int];g.GetPixel.restype=w.DWORD
def query(name):
 with urllib.request.urlopen('http://127.0.0.1:9259/'+name+'?row='+str(opts.row),timeout=30) as response:return json.load(response)
deadline=time.perf_counter()+100
while True:
 try:
  if query('setup').get('ready'):break
 except (OSError,ValueError):pass
 if time.perf_counter()>deadline:raise RuntimeError('Diagnostic page did not initialize')
 time.sleep(.25)
windows=[]
@ctypes.WINFUNCTYPE(w.BOOL,w.HWND,w.LPARAM)
def find(hwnd,_):
 pid=w.DWORD();u.GetWindowThreadProcessId(hwnd,ctypes.byref(pid))
 if pid.value==opts.pid:
  name=ctypes.create_unicode_buffer(100);u.GetClassNameW(hwnd,name,100);windows.append((hwnd,name.value))
 return True
u.EnumWindows(find,0)
for hwnd,_ in windows[:]:u.EnumChildWindows(hwnd,find,0)
main=next(h for h,n in windows if n=='FLUTTER_RUNNER_WIN32_WINDOW');child=next(h for h,n in windows if n=='FLUTTERVIEW')
old=u.GetForegroundWindow();cursor=w.POINT();u.GetCursorPos(ctypes.byref(cursor))
u.ShowWindow(main,1 if os.environ.get('CONTAS_PROFILE_WINDOWED')=='1' else 3);
if os.environ.get('CONTAS_PROFILE_WINDOWED')=='1':u.SetWindowPos(main,0,20,20,1600,900,0x14)
u.ShowWindow(child,4);u.SetWindowPos(main,ctypes.c_void_p(-1),0,0,0,0,0x53)
outer=w.RECT();u.GetWindowRect(main,ctypes.byref(outer));u.SetCursorPos(outer.left+400,outer.top+15);u.mouse_event(2,0,0,0,0);u.mouse_event(4,0,0,0,0)
time.sleep(1.5);point=query('begin');rect=w.RECT();u.GetClientRect(child,ctypes.byref(rect));scale=rect.right/point['w'];gap=rect.bottom-point['h']*scale
print(json.dumps({'startingRuntime':{key:point['runtime'][key] for key in ['syncState','isFolder','diskPreferences']}}),flush=True)
if os.environ.get('CONTAS_PROFILE_SYNC_COPY') and not point['runtime']['isFolder'] and os.environ.get('CONTAS_PROFILE_ALLOW_SYNC_ERROR')!='1':raise RuntimeError('The copied synchronization folder did not connect')
x=round(point['x']*scale);y=round(gap+point['y']*scale);sx=round(point['sampleX']*scale);sy=round(gap+point['sampleY']*scale)
physical=w.POINT(sx,sy);u.ClientToScreen(child,ctypes.byref(physical));assert u.WindowFromPoint(physical)==child,'Diagnostic view is obscured'
dc=u.GetDC(child);initial=g.GetPixel(dc,sx,sy);assert initial!=0xffffffff
clickPoint=w.POINT(x,y);u.ClientToScreen(child,ctypes.byref(clickPoint))
inputs=[];transitions=[];done=threading.Event();rng=random.Random(32491);pos=(y<<16)|(x&65535)
def sender():
 for cycle in range(opts.cycles):
  if cycle:time.sleep(rng.uniform(.68,.98))
  if os.environ.get('CONTAS_PROFILE_FOCUS_CYCLES')=='1':
   u.PostMessageW(main,0x6,1,0);time.sleep(.02)
  at=time.time_ns()/1e6;inputs.append({'cycle':cycle,'atMs':at})
  if os.environ.get('CONTAS_PROFILE_PHYSICAL')=='1':
   u.SetCursorPos(clickPoint.x,clickPoint.y);u.mouse_event(2,0,0,0,0);time.sleep(.015);u.mouse_event(4,0,0,0,0)
  else:
   u.PostMessageW(child,0x200,0,pos);u.PostMessageW(child,0x201,1,pos);time.sleep(.015);u.PostMessageW(child,0x202,0,pos)
  if cycle%10==0:print(json.dumps({'sent':cycle+1,'cycles':opts.cycles}),flush=True)
 done.set()
thread=threading.Thread(target=sender,daemon=True);thread.start();last=initial;finish=None
try:
 while True:
  color=g.GetPixel(dc,sx,sy)
  if color!=last:
   transitions.append({'atMs':time.time_ns()/1e6,'color':color});last=color
  if done.is_set():
   if finish is None:finish=time.perf_counter()+3
   if time.perf_counter()>finish:break
  time.sleep(.002)
 state=query('state');samples=state['samples'];runtime=state['runtime']
 def stats(values):
  if not values:return None
  v=sorted(values);return {'medianMs':round(statistics.median(v),2),'p95Ms':round(v[int(.95*(len(v)-1))],2),'maxMs':round(max(v),2)}
 summary={'sent':len(inputs),'domToggles':len(samples),'pixelTransitions':len(transitions),'syncState':runtime['syncState'],'isFolder':runtime['isFolder'],'syncRounds':len(runtime['syncTimes']),'diskPreferences':runtime['diskPreferences'],'dartLoopMaxMs':round(max([v['gapUs']/1000 for v in runtime['loopLags']]+[0]),2)}
 if len(inputs)==len(samples):
  summary['inputToDom']=stats([s['start']-i['atMs'] for s,i in zip(samples,inputs)]);summary['handler']=stats([s['end']-s['start'] for s in samples])
 if len(transitions)==len(inputs):summary['inputToPixels']=stats([p['atMs']-i['atMs'] for p,i in zip(transitions,inputs)])
 result={'summary':summary,'inputs':inputs,'transitions':transitions,'state':state}
 Path('build/contas-independent-'+opts.label+'.json').write_text(json.dumps(result,indent=2));print(json.dumps(summary,indent=2),flush=True)
 if len(samples)!=len(inputs):raise RuntimeError('Some posted clicks did not toggle the requested section')
finally:
 u.ReleaseDC(child,dc);u.SetCursorPos(cursor.x,cursor.y);u.SetForegroundWindow(old)
