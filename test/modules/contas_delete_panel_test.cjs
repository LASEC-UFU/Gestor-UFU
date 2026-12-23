const {test}=require('node:test');
const assert=require('node:assert/strict');
const {Book,ref}=require('../../assets/contas/engine.js');

function fixture(){
 const b=new Book({active:0,styles:[{}],sheets:[{name:'2027',cells:{},dimension:'A1:AM5',cols:{},rows:{},merges:[],cf:[],collapsed:[]}],rules:[],pending:[],seen:[]});
 const first=b.addPanel('Excluir',['Conta A'],'#ffffff','#172033');
 const second=b.addPanel('Manter',['Conta B'],'#ffffff','#172033');
 b.edit(first+1,5,100,'Anotação do card A');b.edit(second+1,5,30,'Anotação do card B');
 b.data.rules=[{pattern:'A',sheet:'2027',row:first+1},{pattern:'B',sheet:'2027',row:second+1},{pattern:'Outro ano',sheet:'2028',row:first+1}];
 b.data.pending=[{description:'Pendente não classificado',amount:500}];
 return {b,first,second};
}

test('exclui conteúdo, notas e regras do card sem mudar outros totais/coordenadas; undo/redo',()=>{
 const {b,first,second}=fixture();
 b.data.sheets.push({name:'Other',cells:{A1:{f:`'2027'!E${first}+'2027'!E${second}`}},dimension:'A1:A1',cols:{},rows:{},merges:[],cf:[]});
 b.sheet.merges=[`C${first}:D${first}`];b.sheet.cf=[{ranges:`E${first}:E${first+1}`,formula:['1'],style:{bg:'#123456'}}];
 const before=JSON.stringify(b.data),other=JSON.stringify(b.cell(second+1,5));
 assert.equal(b.value(5,5),130);b.checkpoint();const deleted=b.deletePanel(first);
 assert.equal(deleted.name,'Excluir');assert.equal(b.sheet.cells[ref(first+1,5)],undefined);
 assert.equal(JSON.stringify(b.cell(second+1,5)),other);assert.equal(b.value(5,5),30);
 assert.equal(b.value(1,1,b.data.sheets[1]),30);
 assert.equal(b.data.rules.length,2);assert.equal(b.data.pending.length,1);
 assert.deepEqual(b.sheet.merges,[]);assert.deepEqual(b.sheet.cf,[]);
 for(let r=first;r<second;r++)assert.ok(!b.visibleRows().includes(r));
 const restored=new Book(JSON.parse(JSON.stringify(b.data)));assert.ok(!restored.visibleRows().includes(first));assert.equal(restored.value(5,5),30);
 b.undo();assert.equal(JSON.stringify(b.data),before);b.undo(true);assert.equal(b.value(5,5),30);
});
test('apaga card recolhido e novo card não reutiliza referências removidas',()=>{
 const {b,first,second}=fixture();b.toggle(second);b.deletePanel(second);
 assert.equal(b.value(5,5),100);const next=b.addPanel('Novo',['Conta nova'],'#fff','#000');
 assert.ok(next>second+1);b.edit(next+1,5,8);assert.equal(b.value(5,5),108);
 assert.ok(b.visibleRows().includes(next));assert.equal(b.cell(first+1,5).note,'Anotação do card A');
});
test('inserir linha em outro card mantém a remoção e os totais',()=>{
 const {b,first,second}=fixture();b.deletePanel(second);b.insertPanelRow(first+1,'above');
 for(const row of b.sheet.removedPanelRows)assert.ok(!b.visibleRows().includes(row));
 assert.equal(b.value(5,5),100);assert.equal(b.cell(first+2,5).note,'Anotação do card A');
});
test('recusa seleção fora do card e mesclagem que atravessa o limite sem gravar',()=>{
 const {b,first,second}=fixture();assert.throws(()=>b.deletePanel(4));assert.throws(()=>b.deletePanel(9999));
 b.sheet.merges=[`C${first}:C${second}`];const before=JSON.stringify(b.data);
 assert.throws(()=>b.deletePanel(first),/mesclagem/);assert.equal(JSON.stringify(b.data),before);
});
