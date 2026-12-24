const {test}=require('node:test');
const assert=require('node:assert/strict');
const {Book,ref}=require('../../assets/contas/engine.js');
function fixture(){
 const cells={};const put=(r,c,v,f)=>cells[ref(r,c)]={v,f};
 for(const[r,name,end]of [[6,'Rendimentos UFU',16],[16,'Descontos UFU',28],[28,'Receita do Mês',32],[32,'Despesas do Mês',40],[40,'Outro card',43]]){
  put(r,2,'-');put(r,3,name);put(r,5,'',`SUM(E${r+1}:E${end-1})`);
  for(let i=r+1;i<end;i++){put(i,3,'Conta '+i);put(i,5,0);}
 }
 put(7,5,60);put(8,5,30);cells.E7.note='60.00 - 01/03 - Rubrica - 01/01';
 put(17,5,-50);put(29,3,'Remuneração');put(29,5,90);put(30,3,'Outros');put(30,5,10);
 put(33,3,'Despesas Crédito');put(33,5,-10);put(34,3,'Despesas Débito');put(34,5,-20);
 put(5,3,'Balanço do Mês');put(5,5,'','E28+E16+E32');
 put(42,6,'','SUM(E7:E15)');put(42,9,'','SUMIF(C7:C15,"Conta 7",E7:E15)');
 const sheet={name:'2027',cells,dimension:'A1:AM42',rows:{7:{height:22}},cols:{},collapsed:[6,16],merges:['C7:D7'],cf:[{ranges:'E7:E15',formula:['E7<0'],type:'expression',priority:1,style:{fg:'#f00'}}],freezeRows:3,freezeCols:4};
 const other={name:'Auditoria',cells:{E6:{v:'',f:"'2027'!E6"},E7:{v:1,note:'Nota livre\r\nOutra linha'}},dimension:'A1:AM8',rows:{},cols:{},collapsed:[],merges:[],cf:[]};
 return new Book({sheets:[sheet,other],active:0,styles:[{}],rules:[{pattern:'rubrica',row:7,sheet:'2027'}]});
}
function rowOf(b,name){return Number(Object.entries(b.sheet.cells).find(([k,c])=>/^C\d+$/.test(k)&&c.v===name)[0].slice(1));}
test('card 6 substitui remuneração 29; card 16 entra antes de Crédito, com expansão aninhada e totais',()=>{
 const b=fixture();const initial=JSON.stringify(b.data);b.checkpoint();
 const one=b.transferRows(b.rowBlock(6),29,'replace',true);
 assert.equal(one.kind,'card');assert.equal(rowOf(b,'Rendimentos UFU'),one.first);
 const receita=rowOf(b,'Receita do Mês');assert.equal(b.sheet.panelParents[one.first],receita);
 assert.equal(b.value(receita,5),100);assert.equal(b.value(one.first,5),90);
 assert.equal(b.value(6,5,b.data.sheets[1]),90);
 assert.equal(b.data.sheets[1].cells.E7.note,'Nota livre\r\nOutra linha');
 assert.ok(!b.visibleRows().includes(one.first+1));
 b.toggle(receita);assert.ok(!b.visibleRows().includes(one.first));b.toggle(receita);
 b.toggle(one.first);assert.ok(b.visibleRows().includes(one.first+1));
 const descontos=rowOf(b,'Descontos UFU'),credito=rowOf(b,'Despesas Crédito');
 const two=b.transferRows(b.rowBlock(descontos),credito,'insert',true);
 const despesas=rowOf(b,'Despesas do Mês');assert.equal(b.sheet.panelParents[two.first],despesas);
 assert.equal(b.value(despesas,5),-80);assert.equal(b.value(rowOf(b,'Receita do Mês'),5),100);
 assert.equal(b.value(5,5),20);assert.doesNotMatch(b.cell(5,5).f,new RegExp('E'+two.first+'(?:\\+|$)'));
 assert.ok(rowOf(b,'Despesas Crédito')>two.last);assert.equal(b.value(rowOf(b,'Rendimentos UFU'),5),90);
 const saved=JSON.stringify(b.data);const restored=new Book(JSON.parse(saved));assert.equal(JSON.stringify(restored.data),saved);
 b.undo();assert.equal(JSON.stringify(b.data),initial);b.undo(true);assert.equal(JSON.stringify(b.data),saved);
});
test('recorta linha, ajusta referências, SUMIF descontínuo, notas/fórmulas e classificação',()=>{
 const b=fixture();b.sheet.cells.J42={v:'',f:'SUMIF(C7:C15,"Conta 8",E7:F15)'};b.sheet.cells.F8={v:700};
 const result=b.transferRows(b.rowBlock(7),33,'insert',true);
 assert.equal(b.cell(result.first,3).v,'Conta 7');assert.match(b.cell(result.first,5).note,/Rubrica/);
 assert.equal(b.data.rules[0].row,result.first);
 assert.equal(b.value(rowOf(b,'Rendimentos UFU'),5),30);
 assert.equal(b.value(rowOf(b,'Outro card')+2,6),90);
 assert.equal(b.value(rowOf(b,'Outro card')+2,9),60);
 assert.equal(b.value(rowOf(b,'Outro card')+2,10),30);
 assert.match(b.cell(rowOf(b,'Outro card')+2,9).f,/ROWSET/);
 assert.ok(b.sheet.merges.includes(`C${result.first}:D${result.first}`));
});
test('copia card completo preservando origem e fórmulas relativas/absolutas',()=>{
 const b=fixture();b.sheet.cells.F7={v:'',f:'E7+$E$8'};
 const copied=b.transferRows(b.rowBlock(6),33,'insert',false);
 assert.equal(b.cell(6,3).v,'Rendimentos UFU');assert.equal(b.value(6,5),90);
 assert.equal(b.value(copied.first,5),90);assert.equal(b.value(copied.first+1,6),90);
 assert.equal(b.cell(copied.first+1,6).f,`E${copied.first+1}+$E$8`);
 assert.equal(b.data.rules.length,2);assert.equal(b.sheet.collapsed.includes(copied.first),true);
 assert.equal(b.sheet.panelParents[copied.first],32);
});
test('substituir linha mantém estrutura e remove notas antigas; origem só removida ao colar',()=>{
 const b=fixture(),block=b.rowBlock(7);assert.equal(b.cell(7,5).v,60);
 const result=b.transferRows(block,33,'replace',false);
 assert.equal(b.cell(result.first,3).v,'Conta 7');assert.equal(b.cell(7,5).v,60);
 assert.equal(b.cell(34,3).v,'Despesas Débito');assert.equal(b.value(32,5),40);
});
test('recusa destino interno, cabeçalhos expandidos, cópia desatualizada e mesclagens cortadas sem alterações',()=>{
 const b=fixture(),block=b.rowBlock(6),before=JSON.stringify(b.data);
 assert.throws(()=>b.transferRows(block,7,'insert',true));assert.equal(JSON.stringify(b.data),before);
 assert.throws(()=>b.rowBlock(28),/Recolha/);
 b.sheet.merges.push('C29:C30');const block2=b.rowBlock(6),snapshot=JSON.stringify(b.data);
 assert.throws(()=>b.transferRows(block2,30,'insert',true),/mesclagem/);assert.equal(JSON.stringify(b.data),snapshot);
 b.edit(7,5,61);assert.throws(()=>b.transferRows(block,29,'insert',true),/mudou/);
});
test('retirar último item de um card aninhado não captura contas vizinhas; inserir linha mantém limite',()=>{
 const b=fixture();const moved=b.transferRows(b.rowBlock(6),29,'replace',true),child=moved.first;
 const last= b.panelRange(child).end-1,target=rowOf(b,'Despesas Crédito');
 b.transferRows(b.rowBlock(last),target,'insert',true);
 const parent=rowOf(b,'Receita do Mês'),header=rowOf(b,'Rendimentos UFU'),other=rowOf(b,'Outros');
 assert.equal(b.panelRange(header).end,other);
 assert.equal(b.panelBounds(other).start,parent);
 assert.equal(b.value(header,5),90);
 b.toggle(header);const insert=b.insertPanelRow(b.panelRange(header).end-1,'below');
 assert.ok(insert<b.panelRange(header).end);
 const reload=new Book(JSON.parse(JSON.stringify(b.data)));
 assert.equal(reload.panelRange(header).end,b.panelRange(header).end);
});
