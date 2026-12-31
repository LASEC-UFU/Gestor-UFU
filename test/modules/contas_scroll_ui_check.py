from contas_ui_helpers import click_action
"""Mouse-wheel integration in Edge, using a synthetic workbook only."""
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
html = (ROOT / 'assets/contas/editor.html').read_text(encoding='utf-8').replace(
    '/*ENGINE*/', (ROOT / 'assets/contas/engine.js').read_text(encoding='utf-8'))

with sync_playwright() as p:
    browser = p.chromium.launch(channel='msedge', headless=True)
    page = browser.new_page(viewport={'width': 1400, 'height': 750})
    errors = []
    page.on('pageerror', lambda e: errors.append(str(e)))
    page.set_content(html)
    click_action(page, 'new')
    row = page.evaluate("""()=>{
      const row=book.addPanel('Teste', Array.from({length:80},(_,i)=>'Conta '+i),'#fff','#172033')+1;
      book.edit(row,5,100);render();return row;
    }""")
    page.locator(f'[data-r="{row}"][data-c="5"]').dblclick()
    page.locator('[data-note-field=value]').fill('123,45')
    original = page.evaluate('JSON.stringify(book.data)')

    def reset():
        page.evaluate("stopWheelMotion();const g=document.getElementById('grid');g.scrollTop=0;g.scrollLeft=0")
        page.mouse.move(650, 300)
        page.wait_for_timeout(30)

    def position():
        page.wait_for_function("()=>wheelMotion===null")
        return page.evaluate("[document.getElementById('grid').scrollLeft,document.getElementById('grid').scrollTop]")

    reset()
    page.mouse.wheel(0, 240)
    page.wait_for_timeout(100)
    x, y = position()
    assert x == 0 and y == 144, (x, y)
    page.mouse.wheel(0, -120)
    page.wait_for_timeout(100)
    assert position() == [0, 72], position()

    reset()
    page.keyboard.down('Alt')
    page.mouse.wheel(0, 240)
    page.wait_for_timeout(100)
    assert position() == [144, 0], position()
    page.mouse.wheel(0, -120)
    page.wait_for_timeout(100)
    assert position() == [72, 0], position()
    page.keyboard.up('Alt')
    page.mouse.wheel(0, 100)
    page.wait_for_timeout(100)
    assert position() == [72, 60], position()

    reset()
    # Wheel over numeric field must scroll, without changing its draft.
    field = page.locator('[data-note-field=value]')
    field.hover()
    page.mouse.wheel(0, 100)
    page.wait_for_timeout(100)
    assert position()[1] > 0
    assert field.input_value() == '123,45'

    def wheel(**options):
        return page.evaluate("""o=>{
          const e=new WheelEvent('wheel',{bubbles:true,cancelable:true,...o});
          document.getElementById('grid').dispatchEvent(e);return e.defaultPrevented;
        }""", options)

    reset()
    assert wheel(deltaY=3, deltaMode=1)
    assert position() == [0, 75], position()
    assert wheel(deltaY=1, deltaMode=2, altKey=True)
    assert position()[0] == page.locator('#grid').evaluate('(el)=>el.clientWidth')
    reset()
    assert wheel(deltaX=140)
    assert position() == [84, 0], position()
    reset()
    assert wheel(deltaY=100, shiftKey=True)
    assert position() == [0, 60], position()
    # Native WebView can omit Alt in wheel flags: keyboard state supplies it.
    page.keyboard.down('Alt')
    assert wheel(deltaY=100)
    assert position() == [60, 60], position()
    page.evaluate("window.dispatchEvent(new Event('blur'))")
    assert wheel(deltaY=100)
    assert position() == [60, 120], position()
    page.keyboard.up('Alt')
    assert page.evaluate('JSON.stringify(book.data)') == original
    assert page.locator('[data-note-field=value]').input_value() == '123,45'
    # Reproduce the embedded plugin's native POINT{0,0}, outside the grid.
    reset()
    def native_origin_wheel(delta=100):
        return page.evaluate("""delta=>{
          const e=new WheelEvent('wheel',{deltaY:delta,clientX:0,clientY:0,
              bubbles:true,cancelable:true});
          document.elementFromPoint(0,0).dispatchEvent(e);return e.defaultPrevented;
        }""", delta)
    assert native_origin_wheel()
    assert position() == [0, 18], position()
    page.keyboard.down('Alt')
    assert native_origin_wheel()
    assert position() == [18, 18], position()
    page.keyboard.up('Alt')
    # Patched native WebView supplies the real pointer target with the same gain.
    page.evaluate('window.contasNativePointerBridge=true')
    assert wheel(deltaY=100)
    assert position() == [18, 36], position()
    page.evaluate('window.contasNativePointerBridge=false')
    page.mouse.move(20, 200)  # Command area must not move the grid.
    assert not native_origin_wheel()
    assert position() == [18, 36], position()
    reset()
    samples = page.evaluate("""async ()=>{
      const g=document.getElementById('grid'),samples=[];
      g.dispatchEvent(new WheelEvent('wheel',{deltaY:120,bubbles:true,cancelable:true}));
      samples.push(g.scrollTop);
      for(let i=0;i<24;i++){await new Promise(requestAnimationFrame);samples.push(g.scrollTop);}
      return samples;
    }""")
    assert samples[0] == 0 and 0 < samples[2] < 72, samples
    assert len(set(samples)) > 4 and abs(samples[-1]-72)<2, samples
    # Reduced-motion preference uses the same gentler distance immediately.
    reset()
    page.emulate_media(reduced_motion='reduce')
    assert wheel(deltaY=120)
    assert position() == [0, 72]
    page.emulate_media(reduced_motion='no-preference')
    reset()
    assert wheel(deltaY=1000)
    page.locator('#grid').dispatch_event('pointerdown')
    stopped = position()
    page.wait_for_timeout(200)
    assert position() == stopped
    assert wheel(deltaY=-120,ctrlKey=True)
    page.wait_for_function('()=>sheetZoom()===110')
    assert wheel(deltaY=120,ctrlKey=True)
    page.wait_for_function('()=>sheetZoom()===100')
    assert page.locator('[data-note-field=value]').input_value() == '123,45'
    assert not errors, errors
    browser.close()
    print('PASS: roda vertical, Alt horizontal, reverso, Shift, trackpad, linhas/paginas, campos e rascunho preservados.')
