const {test}=require('node:test');
const assert=require('node:assert/strict');
const {Book,money,coord,ref}=require('../../assets/contas/engine.js');
test('referências por nome ficam vinculadas à célula e convivem com A1',()=>{
  const b=create();
  b.edit(7,3,'Serviços');
  b.edit(8,3,'Energia elétrica');
  b.edit(8,11,45);
  b.applyAnnotatedValue(8,9,'=servicos.janeiro.previsto + E8 + ENERGIA_ELETRICA.MARCO.PREVISTO - 01/02 - Total - 01/01');
  assert.equal(b.value(8,9),60);
  assert.equal(b.displayNamedFormula(b.cell(8,9).f),'serviços.janeiro.previsto + E8 + energia_elétrica.março.previsto');
  b.insertPanelRow(6);
  b.edit(8,3,'Serviços fixos');
  assert.equal(b.value(9,9),60);
  assert.equal(b.notePreview(b.cell(9,9).note).replace(/\s/g,''),'R$60,00—Total');
  assert.match(b.displayNamedFormula(b.cell(9,9).f),/^serviços_fixos\.janeiro\.previsto/);
  assert.throws(()=>b.applyAnnotatedValue(9,9,'','=serviços_fixos.abriil.previsto'),/Mês desconhecido/);
  assert.equal(b.value(9,9),60);
});

test('referências qualificadas distinguem contas com o mesmo nome',()=>{
  const b=create();
  b.edit(7,3,'Mensalidade');
  const other=b.addPanel('Serviços fixos',['Mensalidade'],'#fff','#000');
  b.edit(other+1,5,200);
  assert.throws(()=>b.formula('mensalidade.janeiro.previsto'),/ambíguo/);
  assert.equal(b.formula('SUM(despesas.mensalidade.janeiro.previsto;serviços_fixos.mensalidade.janeiro.previsto)'),210);
  assert.equal(b.formula('SUMIF(C7:C8,"mensalidade.janeiro.previsto",E7:E8)'),0);
  assert.equal(b.formula('1.25+2'),3.25);
});

test('exibir uma coluna mantém os dados da outra protegidos na edição em bloco',()=>{
  const b=create();
  b.edit(7,6,20,'Nota do realizado');
  b.setCardColumns(6,'planned');
  assert.equal(b.selectionStats(7,5,7,6).sum,10);
  assert.throws(()=>b.pasteCells(b.parseCellText('3\t4'),7,5),/coluna oculta/);
  b.clearRange(7,5,7,6);
  assert.equal(b.value(7,5),'');
  assert.equal(b.value(7,6),20);
  assert.equal(b.cell(7,6).note,'Nota do realizado');
  b.setCardColumns(6,'both');
  assert.equal(b.selectionStats(7,5,7,6).sum,20);
});
const create=()=>new Book({active:0,styles:[{}],sheets:[{name:'2027',cells:{B6:{v:'-'},C6:{v:'Despesas'},C7:{v:'Mercado'},E7:{v:10},F7:{v:20},B7:{v:'C'},B8:{v:'D'},E8:{v:5},F8:{v:9},E6:{f:'SUM(E7:F8)'},E5:{f:'SUMIF(B7:B8,"C",E7:F8)'}},dimension:'A1:AM10',cols:{},rows:{},merges:[],cf:[],collapsed:[]}],rules:[],pending:[],seen:[]});
test('cards importados com sinal menos e linhas ocultas podem ser expandidos',()=>{const data=create().data;delete data.sheets[0].panelVisibilityMigrated;data.sheets[0].rows={7:{hidden:true},8:{hidden:true}};const b=new Book(data);assert.ok(b.sheet.collapsed.includes(6));assert.ok(!b.visibleRows().includes(7));b.toggle(6);assert.ok(b.visibleRows().includes(7));assert.ok(b.visibleRows().includes(8));b.toggle(6);assert.ok(!b.visibleRows().includes(7));b.sheet.collapsed=[];assert.ok(b.visibleRows().includes(7));const restored=new Book(JSON.parse(JSON.stringify(b.data)));assert.ok(restored.visibleRows().includes(7));});
test('copia o valor calculado do mês anterior na mesma linha e tipo',()=>{const b=create();b.edit(7,5,'=SUM(E8:F8)');b.edit(7,8,200,'Anotação de fevereiro',{bg:'#123456'});b.checkpoint();b.copyPreviousMonth(7,8);assert.equal(b.value(7,8),14);assert.equal(b.cell(7,8).f,undefined);assert.equal(b.cell(7,8).note,'Anotação de fevereiro');assert.equal(b.style(7,8).bg,'#123456');b.edit(8,5,30);assert.equal(b.value(7,8),14);b.copyPreviousMonth(7,9);assert.equal(b.value(7,9),20);b.undo();assert.equal(b.value(7,8),200);});
test('copiar mês anterior recusa janeiro, separadores e células vazias',()=>{const b=create();assert.throws(()=>b.copyPreviousMonth(7,5),/Janeiro/);assert.throws(()=>b.copyPreviousMonth(7,7),/previsto ou realizado/);assert.throws(()=>b.copyPreviousMonth(9,8),/numérico/);assert.throws(()=>b.copyPreviousMonth(2,8),/previsto ou realizado/);b.edit(7,5,0);b.copyPreviousMonth(7,8);assert.equal(b.value(7,8),0);});
test('migra BDados para o banco, sem aba auxiliar ou duplicação de registros',()=>{const data=create().data;data.active=1;data.sheets.unshift({name:'BDados',cells:{B1:{v:'2027'},B3:{v:'extrato.ofx'},B6:{v:7},B7:{v:80},M2:{v:1},D3:{v:-10},E3:{v:5},F3:{v:1},G3:{v:'Compra'},H3:{v:1},I3:{v:1},O3:{v:'MERCADO*'},P3:{v:'Mercado'}}});const b=new Book(data);assert.deepEqual(b.data.sheets.map(s=>s.name),['2027']);assert.equal(b.data.settings.statementPath,'extrato.ofx');assert.equal(b.data.rules[0].row,7);assert.equal(b.data.pending.length,1);const restored=new Book(JSON.parse(JSON.stringify(b.data)));assert.equal(restored.data.pending.length,1);assert.equal(restored.data.rules.length,1);});
test('janeiro soma o balanço de dezembro e pode copiar o valor da linha do ano anterior',()=>{const b=create();b.sheet.cells.AL4={v:1000};b.sheet.cells.AM4={v:900};b.sheet.cells.AL7={v:-50};b.sheet.cells.AM7={v:-45};b.cloneSheet('2028',false);assert.equal(b.value(4,5),1010);assert.equal(b.value(4,6),900);b.copyPreviousMonth(7,5);b.copyPreviousMonth(7,6);assert.equal(b.value(7,5),-50);assert.equal(b.value(7,6),-45);assert.equal(b.value(4,5),950);b.data.sheets[0].cells.AL4.v=1200;b.reset();assert.equal(b.value(4,5),1150);});
test('novo ano copia valores e notas ou somente estrutura, mantendo vínculo de saldos',()=>{const b=create();b.edit(7,5,10,'Anotação');b.sheet.cells.AL4={v:500};b.cloneSheet('2028',false);assert.equal(b.value(7,5),10);assert.equal(b.cell(7,5).note,'Anotação');assert.match(b.cell(4,5).f,/'2027'!AL4/);b.cloneSheet('2029',true);assert.equal(b.value(7,5),0);assert.equal(b.cell(7,5).note,undefined);assert.match(b.cell(4,5).f,/'2028'!AL4/);});
test('cria aba vazia e duplica uma aba inativa com notas, estilos e referências à própria aba',()=>{
  const b=create(),original=b.sheet;
  b.edit(7,5,29,'Anotação',{fg:'#123456'});
  b.edit(8,8,"='2027'!E7");
  b.addSheet('2028');
  assert.equal(b.cell(7,3).v,'');
  assert.equal(b.cell(2,5).v,'Janeiro');
  b.cloneSheet('2027 (cópia)',false,original);
  assert.equal(b.cell(7,5).note,'Anotação');
  assert.equal(b.cell(7,5).custom.fg,'#123456');
  assert.equal(b.cell(8,8).f,"'2027 (cópia)'!E7");
  b.edit(7,5,32);
  assert.equal(b.value(8,8),32);
  assert.equal(b.value(7,5,original),29);
});
test('apaga aba mantendo saldo inicial das seguintes e permite desfazer',()=>{
  const b=create(),original=b.sheet;
  b.sheet.cells.AL4={v:500};b.sheet.cells.AM4={v:-100};
  b.addSheet('2028');
  const active=b.sheet;
  b.data.rules.push({sheet:'2027',row:7,pattern:'Mercado'});
  b.checkpoint();b.deleteSheet(original);
  assert.equal(b.sheet,active);
  assert.equal(b.data.rules.length,0);
  assert.equal(b.value(4,5),500);
  assert.equal(b.value(4,6),-100);
  assert.equal(b.sheet.openingBalanceSource,undefined);
  assert.throws(()=>b.deleteSheet(active),/pelo menos uma/);
  b.undo();
  assert.equal(b.data.sheets[0].name,'2027');
  assert.equal(b.value(4,5),500);
  assert.equal(b.data.rules.length,1);
});
test('impede apagar uma aba usada por fórmula personalizada sem alterar a pasta',()=>{
  const b=create(),original=b.sheet;
  b.addSheet('2028');b.edit(7,5,"='2027'!E7");
  const snapshot=JSON.stringify(b.data);
  assert.throws(()=>b.deleteSheet(original),/2028 tem fórmulas/);
  assert.equal(JSON.stringify(b.data),snapshot);
});
test('apaga vários valores e notas sem apagar nomes, cores ou totais do painel',()=>{const b=create();b.edit(7,5,10,'Nota',{bg:'#123456'});b.checkpoint();b.clearRange(4,3,8,9);assert.equal(b.value(7,5),'');assert.equal(b.cell(7,5).note,'');assert.equal(b.cell(7,3).v,'Mercado');assert.equal(b.cell(6,5).f,'SUM(E7:F8)');assert.equal(b.style(7,5).bg,'#123456');b.undo();assert.equal(b.value(7,5),10);assert.equal(b.cell(7,5).note,'Nota');});
test('referências, moeda brasileira e fórmula de soma condicional do Excel',()=>{assert.deepEqual(coord('AM25'),[25,39]);assert.equal(ref(25,39),'AM25');assert.equal(money('-1.234,56'),-123456);const b=create();assert.equal(b.value(6,5),44);assert.equal(b.value(5,5),10);b.edit(7,5,30);assert.equal(b.value(6,5),64);assert.equal(b.formula('SUM(E7:E8)*2-5'),65);assert.equal(b.formula('2^3^2'),512);assert.throws(()=>b.formula('1/0'));assert.throws(()=>b.formula('EVAL("x")'));});
test('referências circulares exibem erro, nunca reutilizam resultado antigo',()=>{const b=create();b.edit(7,5,'=E8');b.edit(8,5,'=E7');assert.throws(()=>b.value(7,5),/circular/);});
test('parcelas, soma em centavos, notas e prevenção de duplicatas',()=>{const b=create();const t={amount:-1299,day:10,month:1,description:'Compra',installment:1,total:3,bank:'Banco',type:'DEBIT',id:'123'};b.insert(7,t);assert.equal(b.value(7,5),-12.99);assert.equal(b.value(7,8),-12.99);assert.equal(b.value(7,11),-12.99);b.insert(7,t);assert.equal(b.value(7,5),-12.99);assert.equal(b.cell(7,5).note.split('\n').length,1);assert.equal(b.parseNotes(b.cell(7,8).note)[0].installment,2);});
test('parcelas que passam de dezembro ficam pendentes para janeiro',()=>{const b=create();b.insert(7,{amount:-1000,day:5,month:12,description:'Compra',installment:1,total:3,id:'x',bank:'B',type:'D'});assert.equal(b.data.pending.length,1);assert.equal(b.data.pending[0].month,1);assert.equal(b.data.pending[0].year,2028);assert.throws(()=>b.classify(0,7,false),/2028/);b.cloneSheet('2028',true);b.classify(0,7,false);assert.equal(b.value(7,5),-10);assert.equal(b.value(7,8),-10);});
test('anotações livres são mantidas e cálculo recusa apagar texto',()=>{const b=create();b.edit(7,5,undefined,'Texto livre');assert.throws(()=>b.recalcNotes(7,5));assert.equal(b.cell(7,5).note,'Texto livre');});
test('colapso de painéis, cores e desfazer/refazer',()=>{const b=create();b.checkpoint();const row=b.addPanel('Novo',['Conta A','Conta B'],'#123456','#ffffff');assert.equal(b.style(row,3).bg,'#123456');b.toggle(row);assert.equal(b.visibleRows().includes(row+1),false);b.toggle(row);assert.equal(b.visibleRows().includes(row+1),true);b.undo();assert.equal(b.cell(row,3).v,'');b.undo(true);assert.equal(b.cell(row,3).v,'Novo');});
test('cores condicionais mudam com o tipo e com valores negativos',()=>{const b=create();b.sheet.cf=[{ranges:'E7:E8',type:'expression',formula:['$B7="D"'],style:{bg:'#ff0000'},priority:1},{ranges:'E7:E8',type:'cellIs',operator:'lessThan',formula:['0'],style:{fg:'#ff0000'},priority:2}];b.reset();assert.equal(b.style(8,5).bg,'#ff0000');assert.equal(b.style(7,5).bg,undefined);b.edit(7,2,'D');b.edit(7,5,-1);assert.equal(b.style(7,5).fg,'#ff0000');assert.equal(b.style(7,5).bg,'#ff0000');});
test('OFX SGML/XML, deduplicação e classificação lembrada',()=>{const b=create();const text='<OFX><ORG>Banco\n<ACCTID>001\n<STMTTRN><TRNTYPE>DEBIT\n<DTPOSTED>20270110\n<TRNAMT>-12.99\n<FITID>abc\n<MEMO>Mercado\n</STMTTRN></OFX>';assert.equal(b.importOfx(text).added,1);assert.equal(b.importOfx(text).duplicates,1);b.classify(0,7,true);assert.equal(b.value(7,5),-12.99);assert.equal(b.data.rules.length,1);assert.equal(b.importOfx(text.replace('abc','def')).added,1);assert.equal(b.data.pending.length,0);});
test('CSV com aspas, moeda brasileira e data',()=>{const b=create();const csv='data;valor;descricao;id\n10/01/2027;-12,99;"Compra; mercado";a\n';assert.equal(b.importCsv(csv).added,1);assert.equal(b.data.pending[0].description,'Compra; mercado');assert.equal(b.data.pending[0].amount,-1299);assert.equal(b.importCsv(csv).duplicates,1);assert.throws(()=>b.importCsv('data;valor;descricao\n31/02/2027;10;X'));});

test('ano somente Previsto não traz saldo do ano anterior ao Realizado',()=>{
 const b=create();
 b.sheet.cells.AL4={v:100};
 b.sheet.cells.AM4={v:200};
 b.cloneSheet('2028',true);
 b.sheet.planningPolicy={plannedOnly:true};
 b.edit(4,6,'');
 b.linkYearBalances();
 assert.equal(b.value(4,5),100);
 assert.equal(b.value(4,6),'');
 const restored=new Book(JSON.parse(JSON.stringify(b.data)));
 assert.equal(restored.value(4,6),'');
});

test('reordenar abas mantém a ativa e referências por nome, com desfazer',()=>{
 const b=create(),first=b.sheet;
 b.addSheet('Oculta');b.sheet.hidden=true;
 b.addSheet('2028');const last=b.sheet;
 b.edit(7,5,"='2027'!E7");
 b.checkpoint();
 assert.equal(b.reorderSheet(last,first,'before'),true);
 assert.deepEqual(b.data.sheets.map(s=>s.name),['2028','2027','Oculta']);
 assert.equal(b.sheet,last);
 assert.equal(b.value(7,5),10);
 b.undo();
 assert.deepEqual(b.data.sheets.map(s=>s.name),['2027','Oculta','2028']);
 assert.equal(b.sheet.name,'2028');
 assert.equal(b.value(7,5),10);
 assert.equal(b.reorderSheet(b.sheet,b.data.sheets[1],'after'),false);
 assert.throws(()=>b.reorderSheet(b.sheet,{},'before'));
});

test('planejamento sem saldo de abertura mantém o início zerado ao reabrir',()=>{
 const b=create();
 b.sheet.cells.AL4={v:100};
 b.sheet.cells.AM4={v:200};
 b.cloneSheet('2028',true);
 b.sheet.planningPolicy={plannedOnly:true,carryOpeningBalance:false};
 b.edit(4,5,"=E5+'2027'!AL4");
 b.edit(4,6,"=F5+'2027'!AM4");
 const restored=new Book(JSON.parse(JSON.stringify(b.data)));
 assert.equal(restored.value(4,5),0);
 assert.equal(restored.value(4,6),'');
});

test('linha compartilhada mantém Previsto e Realizado pelas colunas ao trocar de área',()=>{
 const b=create();
 b.setCardType(6,'dual');
 const model=b.cardModel(6);
 assert.equal(b.sheet.rows[7].cardAreas[model.id],'both');
 for(const area of ['planned','actual']){
  b.openCard(6,area);
  assert.equal(b.cellArea(7,5),null);
  assert.equal(b.cellArea(7,6),null);
  assert.equal(b.projectsFrom(7,5),true);
  assert.equal(b.projectsFrom(7,6),false);
 }
});
