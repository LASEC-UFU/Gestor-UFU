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
    page.locator('[data-action=new]').click()
    row = page.evaluate("""()=>{
      const row=book.addPanel('Teste', Array.from({length:80},(_,i)=>'Conta '+i),'#fff','#172033')+1;
      book.edit(row,5,100);render();return row;
    }""")
    page.locator(f'[data-r="{row}"][data-c="5"]').click()
    page.locator('[data-note-field=value]').fill('123,45')
    original = page.evaluate('JSON.stringify(book.data)')

    def reset():
        page.evaluate("const g=document.getElementById('grid');g.scrollTop=0;g.scrollLeft=0")
        page.mouse.move(650, 300)
        page.wait_for_timeout(30)

    def position():
        return page.evaluate("[document.getElementById('grid').scrollLeft,document.getElementById('grid').scrollTop]")

    reset()
    page.mouse.wheel(0, 240)
    page.wait_for_timeout(100)
    x, y = position()
    assert x == 0 and y == 240, (x, y)
    page.mouse.wheel(0, -120)
    page.wait_for_timeout(100)
    assert position() == [0, 120], position()

    reset()
    page.keyboard.down('Alt')
    page.mouse.wheel(0, 240)
    page.wait_for_timeout(100)
    assert position() == [240, 0], position()
    page.mouse.wheel(0, -120)
    page.wait_for_timeout(100)
    assert position() == [120, 0], position()
    page.keyboard.up('Alt')
    page.mouse.wheel(0, 100)
    page.wait_for_timeout(100)
    assert position() == [120, 100], position()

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
    assert position() == [140, 0], position()
    reset()
    assert wheel(deltaY=100, shiftKey=True)
    assert position() == [100, 0], position()
    # Native WebView can omit Alt in wheel flags: keyboard state supplies it.
    page.keyboard.down('Alt')
    assert wheel(deltaY=100)
    assert position() == [200, 0], position()
    page.evaluate("window.dispatchEvent(new Event('blur'))")
    assert wheel(deltaY=100)
    assert position() == [200, 100], position()
    page.keyboard.up('Alt')
    assert not wheel(deltaY=100, ctrlKey=True)
    assert position() == [200, 100], position()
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
    assert position() == [0, 100], position()
    page.keyboard.down('Alt')
    assert native_origin_wheel()
    assert position() == [100, 100], position()
    page.keyboard.up('Alt')
    page.mouse.move(20, 200)  # Command area must not move the grid.
    assert not native_origin_wheel()
    assert position() == [100, 100], position()
    assert not errors, errors
    browser.close()
    print('PASS: roda vertical, Alt horizontal, reverso, Shift, trackpad, linhas/paginas, campos e rascunho preservados.')
