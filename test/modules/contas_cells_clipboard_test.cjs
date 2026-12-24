const {test}=require('node:test');const a=require('node:assert/strict');const C=require('../../assets/contas/engine.js');
function book(){const b=new C.Book({active:0,styles:[{}],settings:{},sheets:[{name:'2027',cells:{},dimension:'A1:AM8',rows:{},cols:{},collapsed:[],merges:[],cf:[]},{name:'2028',cells:{},dimension:'A1:AM8',rows:{},cols:{},collapsed:[],merges:[],cf:[]}]});b.addPanel('Despesas',['A','B','C','D'],'#fff','#000');return b;}
test('soma números e fórmulas visíveis; ignora texto, vazio, erros e áreas inativas',()=>{const b=book();b.edit(11,5,0.1);b.edit(12,5,0.2);b.edit(13,5,'=E11+E12');b.edit(14,5,'=E14');const stats=b.selectionStats(11,5,14,5);a.equal(stats.count,3);a.ok(Math.abs(stats.sum-.6)<1e-10);a.equal(stats.errors,1);b.edit(14,5,0);b.setCardType(10,'dual',{plannedOnly:true});b.openCard(10,'actual');a.equal(b.selectionStats(11,5,15,6).sum,0);b.openCard(10,'planned');a.ok(Math.abs(b.selectionStats(11,5,15,6).sum-.6)<1e-10);});
test('copia quantias, fórmulas com referências relativas/absolutas, anotações e estilos; undo/redo',()=>{
 const b=book();b.edit(11,5,10,'10.00 - 01/01 - Compra - 01/02',{bg:'#abc'});b.edit(12,5,'=E11+$E$11+E$11+$E11');const block=b.cellBlock(11,5,12,5);b.checkpoint();b.pasteCells(block,12,8);
 a.equal(b.cell(12,8).v,10);a.equal(b.cell(12,8).note,b.cell(11,5).note);a.equal(b.cell(12,8).custom.bg,'#abc');a.equal(b.cell(13,8).f,'H12+$E$11+H$11+$E12');a.equal(b.cell(12,5).f,'E11+$E$11+E$11+$E11');b.undo();a.equal(b.cell(12,8).v,0);b.undo(true);a.equal(b.cell(13,8).f,'H12+$E$11+H$11+$E12');
});
test('recorte só apaga ao colar, suporta sobreposição e acompanha dependências individuais',()=>{
 const b=book();b.edit(11,5,10,'10.00 - 01/01 - Primeiro - 01/01');b.edit(12,5,20);b.edit(14,8,'=$E$11+E12');const block=b.cellBlock(11,5,12,5,true);a.equal(b.cell(11,5).v,10);b.checkpoint();b.pasteCells(block,12,5,true);a.equal(b.cell(11,5).v,'');a.equal(b.cell(12,5).v,10);a.equal(b.cell(13,5).v,20);a.equal(b.cell(14,8).f,'$E$12+E13');a.equal(b.value(14,8),30);b.undo();a.equal(b.cell(11,5).v,10);a.equal(b.cell(12,5).v,20);
});
test('copia e recorta entre abas sem transferir fórmulas para a conta errada',()=>{
 const b=book();b.edit(11,5,9);b.edit(12,5,'=E11+H11');b.edit(11,8,4);const block=b.cellBlock(11,5,12,5,true);b.edit(14,8,"='2027'!E11");b.data.active=1;b.addPanel('Destino',['A','B','C','D'],'#fff','#000');b.pasteCells(block,11,5,true);a.equal(b.value(11,5),9);a.equal(b.cell(12,5).f,"E11+'2027'!H11");a.equal(b.value(12,5),13);a.equal(b.data.sheets[0].cells.H14.f,"='2028'!E11".slice(1));a.equal(b.data.sheets[0].cells.E11.v,'');
});
test('origem alterada e destinos protegidos recusam atomicamente o recorte',()=>{
 const b=book();b.edit(11,5,10);const block=b.cellBlock(11,5,11,5,true);b.edit(11,5,20);let before=JSON.stringify(b.data);a.throws(()=>b.pasteCells(block,12,5,true),/origem mudou/);a.equal(JSON.stringify(b.data),before);const newer=b.cellBlock(11,5,11,5,true);a.throws(()=>b.pasteCells(newer,10,5,true),/cabeçalho/);a.equal(JSON.stringify(b.data),before);a.throws(()=>b.cellBlock(10,5,10,5,true),/Subtotais/);
});
test('texto do Excel é colado como matriz; fórmulas inválidas e ciclos não gravam',()=>{
 const b=book();b.pasteCells(b.parseCellText('1,20\t2,30\r\n3,40\t=E11+F11\r\n'),11,5);a.equal(b.value(11,5),1.2);a.equal(b.value(12,6),3.5);const before=JSON.stringify(b.data);a.throws(()=>b.pasteCells(b.parseCellText('4\t=F13'),13,5),/circular/);a.equal(JSON.stringify(b.data),before);a.throws(()=>b.pasteCells(b.parseCellText('=evil()'),14,5),/suportada/);a.equal(JSON.stringify(b.data),before);
 a.equal(b.parseCellText('"Texto\tcom tab"\t1\n"Nota\nmultilinha"\t2').entries[2].cell.v,'Nota\nmultilinha');
 a.throws(()=>b.pasteCells(b.parseCellText('=1e308*1e308'),14,5),/finito/);a.equal(JSON.stringify(b.data),before);
});
test('cards duplos: cola somente na coluna ativa, sem apagar fonte ao recusar',()=>{
 const b=book();b.edit(11,5,17);b.setCardType(10,'dual',{plannedOnly:true});b.openCard(10,'planned');const block=b.cellBlock(11,5,11,5,true);b.openCard(10,'actual');const before=JSON.stringify(b.data);a.throws(()=>b.pasteCells(block,11,5,true),/outra área/);a.equal(JSON.stringify(b.data),before);b.pasteCells(block,15,5,true);a.equal(b.cell(11,5).v,'');a.equal(b.value(10,5),0);a.equal(b.value(10,6),17);
});
test('copiar fórmula respeita texto literal e referências qualificadas, sem executar código',()=>{const b=book();a.equal(b.copyCellFormula('SUMIF(E11:E14,"E11",F11:F14)',b.sheet.name,1,3),'SUMIF(H12:H15,"E11",I12:I15)');a.equal(b.copyCellFormula("'2028'!$E11+E$11",b.sheet.name,1,3),"'2028'!$E12+H$11");});
test('duas colunas livres na área: descrição e valor ou valor mesclado entram no total correto',()=>{
 const b=book();b.setCardType(10,'dual',{plannedOnly:true});b.openCard(10,'planned');b.applyAnnotatedValue(11,5,'','Deve Nubank');b.applyAnnotatedValue(11,6,'','-123');a.equal(b.value(10,5),-123);a.equal(b.value(10,6),0);b.openCard(10,'actual');b.applyAnnotatedValue(15,5,'','Pago');b.applyAnnotatedValue(15,6,'','-17');a.equal(b.value(10,5),-123);a.equal(b.value(10,6),-17);b.setCardType(10,'single');a.equal(b.value(10,5),-123);a.equal(b.value(10,6),-17);
});
test('mesclar/desmesclar preserva primeira célula e exige confirmação para outros dados; undo',()=>{
 const b=book();b.edit(11,5,20);b.edit(11,6,7,'Nota');const before=JSON.stringify(b.data);a.throws(()=>b.mergeCells(11,5,11,6),/Confirme/);a.equal(JSON.stringify(b.data),before);b.checkpoint();b.mergeCells(11,5,11,6,true);a.ok(b.sheet.merges.includes('E11:F11'));a.equal(b.cell(11,5).v,20);a.equal(b.cell(11,6).v,'');a.equal(b.cell(11,6).note,undefined);a.equal(b.unmergeCells(11,5,11,5),1);b.undo();a.equal(b.cell(11,6).v,7);a.equal(b.cell(11,6).note,'Nota');a.throws(()=>b.mergeCells(10,5,11,5),/cabeçalhos/);
});
test('parcelas na segunda coluna do Previsto projetam; primeira do Realizado não projeta',()=>{
 const b=book();b.setCardType(10,'dual',{plannedOnly:true});b.openCard(10,'planned');b.insert(11,{amount:-1000,day:1,month:1,description:'Compra',installment:1,total:2},6,true);a.equal(b.value(10,5),-10);a.equal(b.cell(11,9).v,-10);b.openCard(10,'actual');b.insert(15,{amount:-500,day:1,month:1,description:'Pago',installment:1,total:2},5,true);a.equal(b.value(10,6),-5);a.equal(b.cell(15,8).v,0);
});
test('copia e recorta uma mesclagem completa entre áreas, inclusive ao selecionar só sua origem',()=>{
 const b=book();b.setCardType(10,'dual',{plannedOnly:true});b.openCard(10,'planned');b.edit(11,5,23);b.mergeCells(11,5,11,6);const copy=b.cellBlock(11,5,11,5);a.equal(copy.width,2);b.openCard(10,'actual');b.pasteCells(copy,15,5);a.ok(b.sheet.merges.includes('E15:F15'));a.equal(b.value(10,6),23);a.equal(b.value(10,5),23);
 const cut=b.cellBlock(15,5,15,5,true);b.openCard(10,'planned');b.pasteCells(cut,12,8,true);a.ok(!b.sheet.merges.includes('E15:F15'));a.ok(b.sheet.merges.includes('H12:I12'));a.equal(b.value(10,6),0);a.equal(b.cell(12,8).v,23);
});
