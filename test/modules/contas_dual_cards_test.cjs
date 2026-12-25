const {test}=require('node:test');
const assert=require('node:assert/strict');
const C=require('../../assets/contas/engine.js');
function fixture(){return new C.Book({active:0,styles:[{}],settings:{},rules:[],sheets:[{name:'2027',cells:{B6:{v:'-'},C6:{v:'Despesas do Mês'},E6:{f:'E7+SUM(E10:E11)'},F6:{f:'SUM(F7,F10,F11)'},B7:{v:'-'},C7:{v:'Descontos UFU'},E7:{f:'SUM(E8:E9)'},F7:{f:'SUM(F8:F9)'},C8:{v:'Item A'},E8:{v:-10,note:'-10.00 - 01/01 - Item A - 01/01'},C9:{v:'Item B'},E9:{v:-20},C10:{v:'Crédito'},E10:{v:-30},C11:{v:'Débito'},E11:{v:-40},B12:{v:'-'},C12:{v:'Outro'},E12:{f:'SUM(E13:E13)'},C13:{v:'Vizinho'},E13:{v:9}},rows:{},cols:{},dimension:'A1:AM13',panelParents:{7:6},panelEnds:{7:10},panelVisibilityMigrated:true,panelRowsEnsured:true,collapsed:[7],merges:[],cf:[]},{name:'2026',cells:{C6:{v:'Intocado'}},rows:{},cols:{},dimension:'A1:AM6',panelVisibilityMigrated:true,panelRowsEnsured:true,collapsed:[],merges:[],cf:[]}]});}
test('converte para duplo com uma linha Realizado e preserva previstos, notas, vizinhos e outro ano',()=>{
 const b=fixture(),other=JSON.stringify(b.data.sheets[1]);b.checkpoint();b.setCardType(6,'dual');const id=b.cardModel(6).id;
 assert.equal(b.value(6,5),-100);assert.equal(b.value(6,6),0);assert.equal(b.cell(12,3).v,'');assert.equal(b.cardArea(12,6),'actual');assert.equal(b.cell(13,3).v,'Outro');assert.equal(b.cell(8,5).note,'-10.00 - 01/01 - Item A - 01/01');assert.equal(JSON.stringify(b.data.sheets[1]),other);
 b.openCard(6,'planned');assert.ok(b.visibleRows().includes(7));assert.ok(!b.visibleRows().includes(12));assert.ok(!b.visibleRows().includes(8));
 b.openCard(6,'actual');assert.ok(!b.visibleRows().includes(7));assert.ok(b.visibleRows().includes(12));assert.ok(b.cellEditable(12,5));assert.ok(b.cellEditable(12,6));assert.ok(!b.cellEditable(6,5));
 b.applyAnnotatedValue(12,6,'-5.00 - 01/01 - Pago - 01/01');assert.equal(b.value(6,6),-5);assert.equal(b.value(6,5),-100);
 const reload=new C.Book(JSON.parse(JSON.stringify(b.data)));assert.equal(reload.cardModel(6).id,id);assert.equal(reload.value(6,6),-5);assert.ok(!reload.visibleRows().includes(7));b.undo();assert.equal(b.cardModel(6),undefined);assert.equal(b.cell(12,3).v,'Outro');b.undo(true);assert.equal(b.cardModel(6).type,'dual');
});
test('inserção e exclusão da última linha por área e conversão para único sem perda',()=>{
 const b=fixture();b.setCardType(6,'dual');b.openCard(6,'actual');const r=b.insertPanelRow(6,'below');assert.equal(b.cardArea(r,6),'actual');b.applyAnnotatedValue(r,6,'','-12');assert.equal(b.value(6,6),-12);assert.equal(b.value(6,5),-100);b.deletePanelRow(r);assert.equal(b.value(6,6),0);
 const actual=b.directCardRows(6).find(r=>b.cardArea(r,6)==='actual');b.deletePanelRow(actual);assert.equal(b.value(6,6),0);const replacement=b.insertPanelRow(6,'below');assert.equal(b.cardArea(replacement,6),'actual');b.applyAnnotatedValue(replacement,6,'','-9');b.setCardType(6,'single');assert.equal(b.cardModel(6),undefined);assert.ok(b.visibleRows().includes(replacement));assert.equal(b.value(6,5),-100);assert.equal(b.value(6,6),-9);
});
test('copiar e recortar card preservam áreas, geram identidade própria na cópia e isolam os totais',()=>{
 const b=fixture();b.setCardType(6,'dual');const id=b.cardModel(6).id;const block=b.rowBlock(6),result=b.transferRows(block,14,'insert',false);const copy=result.first;
 assert.notEqual(b.cardModel(copy).id,id);b.openCard(copy,'actual');const r=b.directCardRows(copy).find(r=>b.cardArea(r,copy)==='actual');assert.ok(r);b.applyAnnotatedValue(r,6,'','-77');assert.equal(b.value(copy,6),-77);assert.equal(b.value(6,6),0);assert.equal(b.value(copy,5),-100);
 b.toggle(copy);const move=b.rowBlock(copy);const moved=b.transferRows(move,13,'insert',true);assert.equal(b.cardModel(moved.first).type,'dual');assert.equal(b.value(moved.first,6),-77);
});
test('custom forecast formula survives both conversions',()=>{const b=fixture();b.edit(6,5,'=E7*3');b.setCardType(6,'dual');assert.equal(b.cell(6,5).f,'E7*3');assert.equal(b.value(6,5),-90);b.edit(8,5,-15);assert.equal(b.value(6,5),-105);b.setCardType(6,'single');assert.equal(b.cell(6,5).f,'E7*3');assert.equal(b.value(6,5),-105);});
test('conversão solicitada por aba é aplicada uma vez, preserva outro ano e avisa destino ambíguo',()=>{
 const source=fixture().data,other=JSON.stringify(source.sheets[1]);source.active=1;source.sheets[0].pendingCardConversion={id:globalThis.crypto.randomUUID(),displayName:'Despesas do Mês',type:'dual'};
 const b=new C.Book(source);assert.equal(b.data.active,1);assert.equal(JSON.stringify(b.data.sheets[1]),other);assert.equal(b.data.sheets[0].pendingCardConversion,undefined);assert.ok(b.cardConversionsApplied);b.data.active=0;assert.equal(b.cardModel(6).type,'dual');const dim=b.sheet.dimension;
 const again=new C.Book(JSON.parse(JSON.stringify(b.data)));assert.equal(again.sheet.dimension,dim);assert.equal(again.cardConversionsApplied,undefined);
 const bad=fixture().data;bad.sheets[0].pendingCardConversion={displayName:'Inexistente',type:'dual'};const refused=new C.Book(bad);assert.equal(refused.cardConversionErrors.length,1);assert.ok(refused.sheet.pendingCardConversion);assert.equal(refused.cardModel(6),undefined);
});
test('limpar seleção não apaga outra área e classificar no realizado não projeta',()=>{
 const b=fixture();b.setCardType(6,'dual');b.openCard(6,'actual');b.edit(12,6,-20,'-20.00 - 01/01 - Pago - 01/01');b.clearRange(7,5,12,6);assert.equal(b.value(6,5),-100);assert.equal(b.value(6,6),0);assert.ok(b.cell(8,5).note);
 b.data.pending.push({amount:-1500,day:1,month:1,description:'Compra',installment:2,total:3});b.classify(0,12,false);assert.equal(b.value(6,6),-15);assert.equal(b.cell(12,9).v,0);assert.equal(b.data.pending.length,0);
});
test('converter card que já tem realizado preserva ambas as colunas em visões exclusivas',()=>{
 const b=fixture();b.edit(8,6,-7,'-7.00 - 01/01 - Pago - 01/01');b.setCardType(6,'dual');assert.equal(b.value(6,5),-100);assert.equal(b.value(6,6),-7);
 b.openCard(6,'planned');b.openCard(7);assert.ok(b.visibleRows().includes(8));assert.ok(b.cellEditable(8,5));assert.ok(b.cellEditable(8,6));
 b.openCard(6,'actual');assert.ok(b.visibleRows().includes(8));assert.ok(b.cellEditable(8,5));assert.ok(b.cellEditable(8,6));b.applyAnnotatedValue(8,6,'-9.00 - 01/01 - Pago - 01/01','-9');assert.equal(b.value(6,6),-9);assert.equal(b.value(6,5),-100);
 b.setCardType(6,'single');assert.equal(b.value(6,6),-9);assert.ok(b.cell(8,6).note);
});
test('conversão distingue contas previstas, realizadas e compartilhadas em card com mesclagens',()=>{
 const b=fixture();
 b.sheet.merges.push('E10:F10');
 b.edit(11,6,-12);
 const totals=[b.value(6,5),b.value(6,6)];
 b.setCardColumns(6,'original','active');
 b.setCardType(6,'dual');
 b.openCard(6,'actual');
 assert.equal(b.cardColumns(6),'actual');
 assert.equal(b.cardColumns(10),undefined);
 assert.ok(!b.visibleRows().includes(10));
 assert.ok(b.visibleRows().includes(11));
 assert.ok(b.sheet.merges.includes('E10:F10'));
 assert.deepEqual([b.value(6,5),b.value(6,6)],totals);
 b.openCard(6,'planned');
 assert.ok(b.visibleRows().includes(10));
 assert.ok(b.visibleRows().includes(11));
});
test('voltar a Previsto/Realizado recupera a área original sem inserir outra linha vazia',()=>{
 const b=fixture();b.setCardType(6,'dual');b.openCard(6,'actual');
 b.applyAnnotatedValue(12,5,'','-11');
 const end=b.panelRange(6).end;
 b.setCardType(6,'single');
 assert.ok(b.visibleRows().includes(12));
 const restored=new C.Book(JSON.parse(JSON.stringify(b.data)));
 restored.setCardType(6,'dual');restored.openCard(6,'actual');
 assert.equal(restored.panelRange(6).end,end);
 assert.equal(restored.cardArea(12,6),'actual');
 assert.equal(restored.value(6,5),-100);
 assert.equal(restored.value(6,6),-11);
});
test('copiar ano conserva tipos e áreas com identidades próprias',()=>{
 const b=fixture();b.setCardType(6,'dual');const id=b.cardModel(6).id;b.openCard(6,'actual');b.applyAnnotatedValue(12,6,'','-11');b.cloneSheet('2028');assert.notEqual(b.cardModel(6).id,id);assert.equal(b.value(6,5),-100);assert.equal(b.value(6,6),-11);assert.equal(b.cardArea(12,6),'actual');b.data.active=0;assert.equal(b.cardModel(6).id,id);assert.equal(b.value(6,6),-11);
});
test('migração planejada mantém fórmulas zeradas antigas somente no Previsto e abre um Realizado vazio',()=>{
 const source=fixture().data;source.sheets[0].cells.F8={v:0,f:'0',note:'=0 - 01/01 - Anterior - 01/01'};source.sheets[0].pendingCardConversion={displayName:'Despesas do Mês',type:'dual-planned-only'};
 const b=new C.Book(source);assert.equal(b.cardConversionErrors.length,0);b.openCard(6,'actual');assert.deepEqual(b.visibleRows().filter(r=>r>6&&r<b.panelRange(6).end),[12]);assert.equal(b.value(6,6),0);assert.equal(b.value(6,5),-100);assert.equal(b.cell(8,6).f,'0');assert.ok(b.cell(8,6).note);assert.equal(b.sheet.pendingCardConversion,undefined);
});
test('migração para Realizado vazio recusa valores existentes sem alterar o card',()=>{
 const source=fixture().data;source.sheets[0].cells.F8={v:-8};source.sheets[0].pendingCardConversion={displayName:'Despesas do Mês',type:'dual-planned-only'};const b=new C.Book(source);assert.equal(b.cardConversionErrors.length,1);assert.equal(b.cardModel(6),undefined);assert.equal(b.cell(8,6).v,-8);assert.ok(b.sheet.pendingCardConversion);
});
test('reabrir pelo + sempre volta ao Previsto, mesmo depois de usar Realizado',()=>{const b=fixture();b.setCardType(6,'dual');b.openCard(6,'actual');b.toggle(6);assert.ok(b.sheet.collapsed.includes(6));b.toggle(6);assert.ok(!b.sheet.collapsed.includes(6));assert.equal(b.cardModel(6).view,'planned');});
