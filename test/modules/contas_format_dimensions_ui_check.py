from contas_ui_helpers import click_action
from pathlib import Path
from playwright.sync_api import sync_playwright
ROOT=Path(__file__).resolve().parents[2]
html=(ROOT/'assets/contas/editor.html').read_text(encoding='utf-8').replace('/*ENGINE*/',(ROOT/'assets/contas/engine.js').read_text(encoding='utf-8'))
with sync_playwright() as p:
 browser=p.chromium.launch(channel='msedge',headless=True);page=browser.new_page(viewport={'width':1500,'height':1000});errors=[];page.on('pageerror',lambda e:errors.append(str(e)))
 page.set_content(html);click_action(page, 'new')
 h=page.evaluate("""()=>{window.h=book.addPanel('Despesas',['Crédito','Débito'],'#fff','#000');book.edit(h+1,5,25,'25.00 - 01/01 - Compra - 01/02');book.setCardType(h,'dual',{plannedOnly:true});book.openCard(h,'planned');render();return h;}""")
 def cell(r,c):return page.locator(f'#grid [data-r="{r}"][data-c="{c}"]')
 def color(kind,value):
  page.locator(f'[data-color-menu="{kind}"]').click();assert page.locator('#colorPalette').is_visible();assert page.locator('#colorPalette .color-swatch').count()==32
  page.locator(f'#colorPalette [data-color="{value}"]').click()
 page.locator(f'[data-row-index="{h}"]').click();color('background','#92d050');color('foreground','#ffffff')
 assert page.evaluate('book.cell(h,5).custom.bg')=='#92d050'
 # The active period shows the chosen fill and keeps its underline.
 assert cell(h,5).evaluate('(td)=>getComputedStyle(td).backgroundColor')=='rgb(146, 208, 80)'
 assert cell(h,5).evaluate('(td)=>getComputedStyle(td).boxShadow')!='none'
 assert page.evaluate('book.cardModel(h).type')=='dual'
 first=page.locator('[data-col-index="5"]').bounding_box();last=page.locator('[data-col-index="8"]').bounding_box()
 page.mouse.move(first['x']+first['width']/2,first['y']+first['height']/2);page.mouse.down();page.mouse.move(last['x']+last['width']/2,last['y']+last['height']/2,steps=10);page.mouse.up()
 assert page.evaluate('columnSelection.columns')==[5,6,7,8]
 for c,modifier in [(5,[]),(6,['Control']),(8,['Control'])]:page.locator(f'[data-col-index="{c}"]').click(modifiers=modifier)
 assert page.evaluate('columnSelection.columns')==[5,6,8]
 color('background','#ffff00')
 assert page.evaluate('book.cell(h+1,5).note')=='25.00 - 01/01 - Compra - 01/02'
 assert page.evaluate('book.cell(h+1,8).custom.bg')=='#ffff00'
 assert page.evaluate('book.cell(h+1,9).custom?.bg') is None
 # Resize selected columns together using the letter-header boundary.
 box=page.locator('[data-col-index="5"]').bounding_box();x=box['x']+box['width']-2;y=box['y']+box['height']/2
 page.mouse.move(x,y);page.mouse.down();page.mouse.move(x+60,y,steps=6);page.mouse.up()
 assert page.evaluate('book.sheet.cols[5].width')>=155
 assert page.evaluate('book.sheet.cols[8].width')==page.evaluate('book.sheet.cols[5].width')
 cell(h,6).click();assert page.evaluate('book.cardModel(h).view')=='actual'
 actual=h+3
 assert cell(actual,5).evaluate('(td)=>getComputedStyle(td).backgroundColor')=='rgb(255, 255, 0)'
 # Row height changes by dragging the row-number bottom edge.
 box=page.locator(f'[data-row-index="{actual}"]').bounding_box();x=box['x']+box['width']/2;y=box['y']+box['height']-2
 page.mouse.move(x,y);page.mouse.down();page.mouse.move(x,y+40,steps=6);page.mouse.up()
 assert cell(actual,5).bounding_box()['height']>=60
 assert page.evaluate(f'book.sheet.rows[{actual}].cardAreas[book.cardModel(h).id]')=='actual'
 page.keyboard.press('Control+z');assert cell(actual,5).bounding_box()['height']<60
 page.keyboard.press('Control+y');assert cell(actual,5).bounding_box()['height']>=60
 # Cached rows keep edits, colors and expansion controls current.
 cell(h,5).click();cell(h+1,5).click();page.locator('#formula').fill('42');page.locator('#formula').press('Enter')
 cell(h,6).click();cell(h,5).click();assert '42' in cell(h+1,5).inner_text()
 cell(h,2).click();assert cell(h,2).locator('.card-toggle').get_attribute('aria-expanded')=='false'
 cell(h,2).click();assert cell(h,2).locator('.card-toggle').get_attribute('aria-expanded')=='true'
 page.locator('[data-color-menu="background"]').click();page.keyboard.press('Escape');assert page.locator('#colorPalette').count()==0
 page.evaluate('loadBook(JSON.parse(JSON.stringify(book.data)))');assert page.evaluate('book.sheet.cols[5].width')>=155
 assert not errors,errors
 out=ROOT/'build/contas-format-ui';out.mkdir(parents=True,exist_ok=True);page.locator('[data-color-menu="background"]').click();page.screenshot(path=str(out/'palette.png'))
 browser.close()
print('PASS: paleta visível, cores do cabeçalho, colunas não contíguas, dimensões, undo/redo, cache e persistência.')
