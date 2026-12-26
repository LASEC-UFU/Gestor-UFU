const {test}=require('node:test');
const assert=require('node:assert/strict');
const {Book}=require('../../assets/contas/engine.js');
function fixture(){
 return new Book({version:1,active:0,styles:[{}],rules:[],pending:[],seen:[],settings:{},sheets:[{
  name:'2026',dimension:'A1:AM12',cells:{B4:{v:'-',cardModel:{id:'test-card',type:'dual',view:'actual',preservePlanned:Array(12).fill(false),preserveActual:Array(12).fill(false)}},C4:{v:'Despesas do Mês'},B5:{v:'-',presentationColumns:'planned'},C5:{v:'Previsão'},C6:{v:'Conta'},E6:{v:-15},B7:{v:'-',entryLayout:'description-value'},C7:{v:'Crédito'},E8:{v:'Material'},F8:{v:-15,note:'-15.00 - 04/01 - Material - 01/02 - banco - credito - occurrence-a'},H8:{v:'Outra compra'},I8:{v:-20,note:'-20.00 - 04/02 - Outra compra - 01/01 - banco - credito - occurrence-b'},B9:{v:'-',excludeFromTotals:true},C9:{v:'Conferência'},F10:{v:-50}},
  rows:{5:{cardAreas:{'test-card':'planned'}},6:{cardAreas:{'test-card':'planned'}},7:{cardAreas:{'test-card':'actual'}},8:{cardAreas:{'test-card':'actual'},entryLayout:'description-value',entryArea:'actual'},9:{cardAreas:{'test-card':'actual'}},10:{cardAreas:{'test-card':'actual'}}},
  panelParents:{5:4,7:4,9:4},panelEnds:{4:11,5:7,7:9,9:11},collapsed:[],panelRowsEnsured:true,panelVisibilityMigrated:true,entryLayoutPolicy:{plannedMonthlyColumns:1}
 }]});
}
test('descrição mensal e nota técnica sincronizam sem alterar identidade ou outros meses',()=>{
 const b=fixture(),february=JSON.stringify([b.cell(8,8),b.cell(8,9)]);
 b.edit(8,5,'Material de aula');
 let item=b.parseNotes(b.cell(8,6).note)[0];
 assert.equal(item.description,'Material de aula');assert.equal(item.id,'occurrence-a');assert.equal(item.installment,1);assert.equal(item.total,2);assert.equal(item.amount,-1500);
 b.edit(8,6,-15,'-15.00 - 04/01 - Nome escolhido - 01/02 - banco - credito - occurrence-a');
 assert.equal(b.cell(8,5).v,'Nome escolhido');
 assert.equal(JSON.stringify([b.cell(8,8),b.cell(8,9)]),february);
 const restored=new Book(JSON.parse(JSON.stringify(b.data)));
 assert.equal(restored.cell(8,5).v,'Nome escolhido');assert.equal(restored.parseNotes(restored.cell(8,6).note)[0].id,'occurrence-a');
});
test('inserir item herda descrição/valor e mantém Previsto em uma coluna',()=>{
 const b=fixture();assert.equal(b.cardColumns(6),'planned');
 const row=b.insertPanelRow(7);
 assert.equal(b.sheet.rows[row].entryLayout,'description-value');assert.equal(b.sheet.rows[row].entryArea,'actual');assert.equal(b.cell(row,5).v,'');assert.equal(b.cell(row,6).v,'');assert.equal(b.cellArea(row,5),'actual');
 b.edit(row,6,-12,'-12.00 - 04/01 - Nova compra - 01/01 - banco - credito - new-id');
 assert.equal(b.cell(row,5).v,'Nova compra');
});
test('conferência excluída não duplica despesas do card principal',()=>{
 const b=fixture();b.sheet.cells.E5={f:'SUM(E6:F6)',v:''};b.sheet.cells.F7={f:'F8',v:''};b.sheet.cells.F9={f:'F10',v:''};b.reset();assert.equal(b.value(4,6),-15);assert.equal(b.value(4,5),-15);
 b.edit(10,6,-500);assert.equal(b.value(4,6),-15);
});
