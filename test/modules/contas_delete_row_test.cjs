const {test}=require('node:test');const assert=require('node:assert/strict');
const {Book}=require('../../assets/contas/engine.js');
function fixture(){return new Book({active:0,styles:[{}],rules:[{sheet:'2027',row:7,pattern:'a'},{sheet:'2027',row:9,pattern:'b'}],sheets:[{name:'2027',dimension:'A1:AM9',cells:{C5:{v:'Balanço do Mês'},E5:{v:'',f:'E6+E8'},B6:{v:'-'},C6:{v:'Primeiro'},E6:{v:'',f:'SUM(E7:E7)'},C7:{v:'Apagar'},E7:{v:10,note:'Nota removida'},B8:{v:'-'},C8:{v:'Segundo'},E8:{v:'',f:'SUM(E9:E9)'},C9:{v:'Manter'},E9:{v:20,note:'=E7*2 - 01/03 - Referência - 01/01'}},rows:{7:{height:30},9:{height:22}},cols:{},collapsed:[],merges:['C7:D7','C8:D8'],cf:[{ranges:'E7:E7',formula:['E7<0'],type:'expression'}]},{name:'Audit',dimension:'A1:C2',cells:{A1:{v:'',f:"'2027'!E7"},A2:{v:'',f:"'2027'!E9"}},rows:{},cols:{},collapsed:[],merges:[],cf:[]}]});}
test('apaga a única linha sem sobrescrever cabeçalho, atualiza referências e permite desfazer',()=>{
 const b=fixture(),before=JSON.stringify(b.data);b.checkpoint();b.deletePanelRow(7);
 assert.equal(b.cell(6,3).v,'Primeiro');assert.equal(b.cell(7,3).v,'Segundo');assert.equal(b.cell(8,3).v,'Manter');
 assert.equal(b.value(6,5),0);assert.equal(b.value(7,5),20);assert.equal(b.value(5,5),20);
 assert.equal(b.value(1,1,b.data.sheets[1]),0);assert.equal(b.value(2,1,b.data.sheets[1]),20);
 assert.equal(b.sheet.rows[8].height,22);assert.ok(!b.sheet.rows[9]);assert.equal(b.sheet.dimension,'A1:AM8');
 assert.deepEqual(b.sheet.merges,['C7:D7']);assert.equal(b.sheet.cf.length,0);assert.equal(b.data.rules.length,1);assert.equal(b.data.rules[0].row,8);
 assert.match(b.cell(8,5).note,/^=0\*2/);assert.equal(b.panelForDeletion(6).start,6);
 const saved=JSON.stringify(b.data);assert.equal(JSON.stringify(new Book(JSON.parse(saved)).data),saved);
 b.undo();assert.equal(JSON.stringify(b.data),before);b.undo(true);assert.equal(JSON.stringify(b.data),saved);
 const inserted=b.insertPanelRow(6,'below');assert.equal(inserted,7);assert.equal(b.panelLineRows(b.panelRange(6)).length,1);b.edit(7,5,5);assert.equal(b.value(6,5),5);
});
test('não apaga cabeçalho de card pela ação de linha',()=>{const b=fixture(),before=JSON.stringify(b.data);assert.throws(()=>b.deletePanelRow(6),/card inteiro/);assert.equal(JSON.stringify(b.data),before);});
test('último SUMIF fica zero e recupera intervalo de duas colunas ao inserir outra linha',()=>{
 const b=fixture();b.sheet.cells.B7={v:'C'};b.sheet.cells.F7={v:4};b.sheet.cells.E6.f='SUMIF(B7:B7,"C",E7:F7)';b.reset();assert.equal(b.value(6,5),10);
 b.deletePanelRow(7);assert.equal(b.value(6,5),0);b.insertPanelRow(6,'below');
 assert.equal(b.cell(6,5).f,'SUMIF(B7:B7,"C",E7:F7)');b.edit(7,2,'C');b.edit(7,5,5);b.edit(7,6,30);assert.equal(b.value(6,5),5);
});
