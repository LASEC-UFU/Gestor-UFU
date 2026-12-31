"""Selection must stay immediate without rebuilding row windows or rescanning data."""
from pathlib import Path
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
HTML = (ROOT/'assets/contas/editor.html').read_text(encoding='utf-8').replace(
    '/*ENGINE*/', (ROOT/'assets/contas/engine.js').read_text(encoding='utf-8'))

with sync_playwright() as p:
    browser=p.chromium.launch(channel='msedge',headless=True)
    page=browser.new_page(viewport={'width':1440,'height':950})
    errors=[]
    page.on('pageerror',lambda e:errors.append(str(e)))
    page.set_content(HTML.replace('<html lang="pt-BR">','<html lang="pt-BR" data-contas-native-toolbar>',1))
    page.evaluate(r"""()=>{
      const s=Contas.Book.emptySheet('2027');s.cells={B4:{v:'-'},C4:{v:'Despesas'}};
      s.dimension='A1:AM244';s.panelEnds={4:245};s.panelRowsEnsured=true;s.panelVisibilityMigrated=true;
      s.freezeRows=3;s.freezeCols=4;s.merges=['E40:E43','F43:F46'];
      const note=Array.from({length:40},(_,i)=>'-1.00 - 01/01 - Item '+i+' - 01/01').join('\n');
      for(let r=5;r<=244;r++){
        s.cells['C'+r]={v:'Conta '+r};s.merges.push('C'+r+':D'+r);
        for(let m=0;m<12;m++)s.cells[Contas.ref(r,5+3*m)]={v:-40,note:r<=20?note:'-20.00 - 01/01 - A - 01/01\n-20.00 - 01/01 - B - 01/01'};
      }
      loadBook({sheets:[s],styles:[{}],active:0,settings:{}});window.contasNativePointerBridge=true;
    }""")
    original=page.evaluate('JSON.stringify(book.data)')
    result=page.evaluate("""()=>{
      const cell=gridCells.get('E5'),rect=cell.getBoundingClientRect(),table=$('grid').querySelector('table'),entries=rowWindow.entries;
      const counts={select:0,render:0,renderCellEditor:0,setupRowWindow:0,visibleRows:0,persist:0,geometry:0},restore=[];
      const wrap=(owner,name)=>{const original=owner[name];owner[name]=function(...args){counts[name]++;return original.apply(this,args);};restore.push(()=>owner[name]=original);};
      for(const name of ['select','render','renderCellEditor','setupRowWindow','persist'])wrap(window,name);
      wrap(book,'visibleRows');
      const geometry=Element.prototype.getBoundingClientRect;Element.prototype.getBoundingClientRect=function(){counts.geometry++;return geometry.call(this);};
      const args={bubbles:true,cancelable:true,button:0,clientX:rect.left+15,clientY:rect.top+12};
      cell.dispatchEvent(new MouseEvent('mousedown',{...args,buttons:1}));
      const immediate=cell.classList.contains('selected')&&cell.parentElement.classList.contains('selection-active');
      cell.dispatchEvent(new MouseEvent('mouseup',{...args,buttons:0}));cell.dispatchEvent(new MouseEvent('click',args));
      Element.prototype.getBoundingClientRect=geometry;restore.forEach(run=>run());
      return {counts,immediate,sameTable:table===$('grid').querySelector('table'),sameWindow:entries===rowWindow.entries};
    }""")
    assert result['immediate'] and result['sameTable'] and result['sameWindow'],result
    assert result['counts']=={'select':1,'render':0,'renderCellEditor':0,'setupRowWindow':0,'visibleRows':0,'persist':0,'geometry':0},result
    assert page.locator('#selectionSum').inner_text().endswith('40,00')
    assert page.evaluate('JSON.stringify(book.data)')==original

    # Dirty editors still require confirmation; cancel retains the old selection and draft.
    page.evaluate('openCellNotes(5,5)')
    page.locator('[data-note-field=value]').first.fill('-123,45')
    page.locator('[data-r="6"][data-c="5"]').click()
    assert page.locator('#notesDecision').is_visible()
    assert page.evaluate('selection')==[5,5]
    page.locator('[data-note-decision=cancel]').click()
    assert page.locator('[data-note-field=value]').first.input_value()=='-123,45'
    page.locator('[data-r="6"][data-c="5"]').click()
    page.locator('[data-note-decision=discard]').click()
    assert page.evaluate('selection')==[6,5]
    assert not page.locator('.cell-notes-panel').count()

    # Overlapping vertical merges render as one coherent block, with the editor pinned.
    page.evaluate('moveCellWithNotes(43,5)')
    assert page.evaluate('selection')==[40,5]
    assert page.evaluate('[40,41,42,43,44,45,46].every(r=>gridRowHeaders.get(r).isConnected)')
    assert page.locator('[data-r="40"][data-c="5"]').get_attribute('rowspan')=='4'
    page.evaluate('openCellNotes(40,5)')
    field=page.locator('[data-note-field=value]').first
    field.fill('-25')
    page.evaluate('window.keptField=document.activeElement;$("grid").scrollTop=$("grid").scrollHeight')
    page.wait_for_function('()=>gridRowHeaders.get(244)?.isConnected')
    assert page.evaluate('keptField.isConnected&&document.activeElement===keptField')
    assert page.evaluate('[40,41,42,43,44,45,46].every(r=>gridRowHeaders.get(r).isConnected)')
    assert field.input_value()=='-25'
    page.evaluate('cellNotes=null;renderCellEditor()')
    assert page.evaluate('[40,41,42,43,44,45,46].every(r=>!gridRowHeaders.get(r).isConnected)')
    assert page.locator('#grid td[data-r]').count()<2000

    # Cached visibility must track collapse/expand; totals cannot include hidden rows.
    page.evaluate('toggleCard(4);select(200,5)')
    assert page.locator('#selectionSum').is_hidden()
    page.evaluate('toggleCard(4);select(200,5)')
    assert page.locator('#selectionSum').is_visible()
    assert page.locator('#selectionSum').inner_text().endswith('40,00')
    assert page.evaluate('JSON.stringify(book.data)')==original
    assert not errors,errors
    browser.close()
    print('PASS: synchronous selection, one update, zero layout reads/rebuilds/scans, merged blocks and draft preservation')
