const {test}=require('node:test');
const assert=require('node:assert/strict');
const C=require('../../assets/contas/engine.js');
const clone=value=>JSON.parse(JSON.stringify(value));
function fixture(year='2027'){
  const sheet={name:year,cells:{C7:{v:'Conta'},C8:{v:'Base'},B1:{v:2}},rows:{},cols:{},dimension:'A1:AM9',merges:[],cf:[],collapsed:[],panelRowsEnsured:true,panelVisibilityMigrated:true};
  for(let month=0;month<12;month++)for(const offset of [0,1]){sheet.cells[C.ref(7,5+3*month+offset)]={v:10+month+offset,custom:{bg:'#abcdef'}};sheet.cells[C.ref(8,5+3*month+offset)]={v:100+month};}
  return new C.Book({version:1,active:0,styles:[{}],rules:[],pending:[],seen:[],sheets:[sheet,{...clone(sheet),name:String(Number(year)+1)}]});
}
const edit=value=>({kind:'edit',writeValue:true,value});
function annotated(b,column,note,override){b.applyAnnotatedValue(7,column,note,override);}
function prepareNotes(b,note){return b.prepareFutureMonthChanges(7,5,clone(b.cell(7,5)),{kind:'annotated',note});}

test('prévia não grava; aplica até dezembro na mesma área, preserva estilo, ano seguinte e undo',()=>{
  const b=fixture();b.cell(7,5).custom.bg='#ff0000';const before=JSON.stringify(b.data),plan=b.prepareFutureMonthChanges(7,5,clone(b.cell(7,5)),{...edit(42),format:{size:20}});
  assert.equal(JSON.stringify(b.data),before);assert.equal(plan.reports.length,11);
  b.checkpoint();assert.equal(b.applyFutureMonthChanges(plan),11);
  for(let month=0;month<12;month++){assert.equal(b.value(7,5+3*month),42);assert.equal(b.value(7,6+3*month),11+month);assert.equal(b.cell(7,5+3*month).custom.bg,month?'#abcdef':'#ff0000');if(month)assert.equal(b.cell(7,5+3*month).custom.size,undefined);}
  assert.equal(JSON.stringify(b.data.sheets[1]),JSON.stringify(JSON.parse(before).sheets[1]));
  b.undo();assert.equal(JSON.stringify(b.data),before);
});

test('Realizado só altera Realizado; dezembro não passa para outra aba',()=>{
  const b=fixture(),plan=b.prepareFutureMonthChanges(7,6,clone(b.cell(7,6)),edit(0));b.applyFutureMonthChanges(plan);
  for(let month=0;month<12;month++){assert.equal(b.value(7,6+3*month),0);assert.equal(b.value(7,5+3*month),10+month);}
  const before=JSON.stringify(b.data);assert.throws(()=>b.prepareFutureMonthChanges(7,38,clone(b.cell(7,38)),edit(9)),/Dezembro/);assert.equal(JSON.stringify(b.data),before);
});

test('fórmulas A1 relativas e referências mensais por nome acompanham o mês',()=>{
  const b=fixture();let plan=b.prepareFutureMonthChanges(7,5,clone(b.cell(7,5)),edit('=E8+$B$1'));b.applyFutureMonthChanges(plan);
  assert.equal(b.cell(7,8).f,'H8+$B$1');assert.equal(b.value(7,8),103);assert.equal(b.cell(7,38).f,'AL8+$B$1');
  plan=b.prepareFutureMonthChanges(7,5,clone(b.cell(7,5)),edit("='2027'!base.janeiro.previsto"));b.applyFutureMonthChanges(plan);
  assert.equal(b.value(7,38),111);assert.match(b.cell(7,38).f,/'2027'!\$AL\$8/);
});

test('só modifica a anotação alterada e insere quando falta, preservando as demais',()=>{
  const b=fixture();annotated(b,5,'10.00 - 01/01 - Internet - 01/01\n5.00 - 01/01 - Outro - 01/01');
  annotated(b,8,'12.00 - 03/02 - Internet - 01/01\n99.00 - 08/02 - Outro - 01/01');
  annotated(b,11,'7.00 - 01/03 - Outro - 01/01');
  const before=JSON.stringify(b.data),plan=prepareNotes(b,'20.00 - 01/01 - Internet - 01/01\n5.00 - 01/01 - Outro - 01/01');
  assert.equal(JSON.stringify(b.data),before);b.applyFutureMonthChanges(plan);
  assert.equal(b.value(7,8),119);assert.equal(b.value(7,11),27);
  assert.match(b.cell(7,8).note,/20.00 - 03\/02 - Internet/);assert.match(b.cell(7,8).note,/99.00 - 08\/02 - Outro/);
  assert.match(b.cell(7,11).note,/20.00 - 01\/03 - Internet/);assert.equal(b.parseNotes(b.cell(7,11).note).filter(line=>line?.description==='Internet').length,1);
  assert.equal(b.cell(7,8).custom.bg,'#abcdef');
});

test('alterar só descrição preserva o valor diferente de cada mês',()=>{
  const b=fixture();annotated(b,5,'10.00 - 01/01 - Internet - 01/01');annotated(b,8,'77.00 - 02/02 - Internet - 01/01');
  b.applyFutureMonthChanges(prepareNotes(b,'10.00 - 01/01 - Internet residencial - 01/01'));
  assert.equal(b.value(7,8),77);assert.match(b.cell(7,8).note,/77.00 - 02\/02 - Internet residencial/);
});

test('duplicidade de descrição cancela a operação inteira, inclusive a célula editada',()=>{
  const b=fixture();annotated(b,5,'10.00 - 01/01 - Internet - 01/01');annotated(b,11,'11.00 - 01/03 - Internet - 01/01\n12.00 - 02/03 - Internet - 01/01');
  const before=JSON.stringify(b.data);assert.throws(()=>prepareNotes(b,'20.00 - 01/01 - Internet - 01/01'),/Mais de uma anotação.*Março/);assert.equal(JSON.stringify(b.data),before);
});

test('preserva valor manual de destino ao alterar somente uma anotação',()=>{
  const b=fixture();annotated(b,5,'10.00 - 01/01 - Internet - 01/01');annotated(b,8,'12.00 - 01/02 - Internet - 01/01','123');
  const plan=prepareNotes(b,'20.00 - 01/01 - Internet - 01/01');assert.equal(plan.reports[0].manualValuePreserved,true);b.applyFutureMonthChanges(plan);
  assert.equal(b.value(7,8),123);assert.match(b.cell(7,8).note,/20.00/);
});

test('anotação ausente em célula sem notas passa a definir o valor da célula',()=>{
  const b=fixture();annotated(b,5,'10.00 - 01/01 - Internet - 01/01');
  b.applyFutureMonthChanges(prepareNotes(b,'20.00 - 01/01 - Internet - 01/01'));
  assert.equal(b.value(7,8),20);assert.match(b.cell(7,8).note,/20.00 - 01\/02 - Internet/);
});

test('remoção de uma anotação não apaga outra e texto livre é preservado',()=>{
  const b=fixture();annotated(b,5,'10.00 - 01/01 - Internet - 01/01\n5.00 - 01/01 - Outro - 01/01');annotated(b,8,'12.00 - 01/02 - Internet - 01/01\n8.00 - 01/02 - Outro - 01/01\nLembrete');
  b.applyFutureMonthChanges(prepareNotes(b,'5.00 - 01/01 - Outro - 01/01'));
  assert.equal(b.value(7,8),8);assert.equal(b.cell(7,8).note,'8.00 - 01/02 - Outro - 01/01\nLembrete');
});

test('datas de novas anotações respeitam fevereiro e parcelas não ultrapassam seu fim',()=>{
  for(const [year,days]of [['2027',28],['2028',29]]){
    const b=fixture(year);for(let c=8;c<=38;c+=3)b.edit(7,c,'','');annotated(b,5,'10.00 - 31/01 - Parcela - 01/03');
    const plan=prepareNotes(b,'20.00 - 31/01 - Parcela - 01/03');b.applyFutureMonthChanges(plan);
    assert.match(b.cell(7,8).note,new RegExp(days+'/02 - Parcela - 02/03'));assert.match(b.cell(7,11).note,/03\/03$/);assert.equal(b.value(7,14),'');assert.equal(plan.reports[2].skipped,1);
  }
});

test('prévia vencida e fórmula inválida não deixam alterações parciais',()=>{
  const b=fixture(),baseline=clone(b.cell(7,5)),before=JSON.stringify(b.data);
  assert.throws(()=>b.prepareFutureMonthChanges(7,5,baseline,edit('=E8/0')),/zero/);assert.equal(JSON.stringify(b.data),before);
  const plan=b.prepareFutureMonthChanges(7,5,baseline,edit(42));b.edit(7,11,999);const changed=JSON.stringify(b.data);
  assert.throws(()=>b.applyFutureMonthChanges(plan),/meses mudou/);assert.equal(JSON.stringify(b.data),changed);
});

test('prévia calcula os resultados depois de ajustar todos os meses, incluindo referências futuras',()=>{
  const b=fixture(),plan=b.prepareFutureMonthChanges(7,5,clone(b.cell(7,5)),edit('=H7'));
  assert.ok(plan.reports.every(report=>report.afterValue===''));
  b.applyFutureMonthChanges(plan);for(const report of plan.reports)assert.equal(b.value(7,report.column),report.afterValue);
});

test('não altera anotação com o mesmo nome depois do fim das parcelas',()=>{
  const b=fixture();annotated(b,5,'10.00 - 01/01 - Compra - 01/03');annotated(b,14,'99.00 - 01/04 - Compra - 01/01');
  b.applyFutureMonthChanges(prepareNotes(b,'20.00 - 01/01 - Compra - 01/03'));assert.equal(b.value(7,14),99);
});

test('erro em mês posterior e mudança do mês da prévia não gravam dados',()=>{
  const b=fixture(),before=JSON.stringify(b.data);
  assert.throws(()=>b.prepareFutureMonthChanges(7,5,clone(b.cell(7,5)),edit('=10/(E8-103)')),/zero/);assert.equal(JSON.stringify(b.data),before);
  let now=new Date(2027,0,31);b.now=()=>now;const plan=b.prepareFutureMonthChanges(7,5,clone(b.cell(7,5)),edit(42));now=new Date(2027,1,1);
  assert.throws(()=>b.applyFutureMonthChanges(plan),/mês mudou/);assert.equal(JSON.stringify(b.data),before);
});

test('referência automática é projetada para o mês correspondente',()=>{
  const b=fixture();b.now=()=>new Date(2027,0,15);b.sheet.cells.B8={v:'-',cardModel:{id:'base',type:'dual',view:'planned',preservePlanned:Array(12).fill(true),preserveActual:Array(12).fill(true)}};b.reset();
  b.applyFutureMonthChanges(b.prepareFutureMonthChanges(7,5,clone(b.cell(7,5)),edit("='2027'!base.janeiro.automatico")));
  assert.equal(b.value(7,8),101);assert.equal(b.displayNamedFormula(b.cell(7,8).f),"'2027'!base.fevereiro.automatico");
});

test('fórmula da anotação acompanha o mês; renomear não substitui fórmulas diferentes já existentes',()=>{
  const b=fixture();annotated(b,5,'10.00 - 01/01 - Internet - 01/01\n5.00 - 01/01 - Outro - 01/01');annotated(b,8,'12.00 - 03/02 - Internet - 01/01\n99.00 - 08/02 - Outro - 01/01');
  b.applyFutureMonthChanges(prepareNotes(b,'=E8 - 01/01 - Internet - 01/01\n5.00 - 01/01 - Outro - 01/01'));
  assert.equal(b.value(7,8),200);assert.match(b.cell(7,8).note,/=H8 - 03\/02 - Internet/);
  annotated(b,8,'=H8*2 - 03/02 - Internet - 01/01\n99.00 - 08/02 - Outro - 01/01');
  b.applyFutureMonthChanges(prepareNotes(b,'=E8 - 01/01 - Internet residencial - 01/01\n5.00 - 01/01 - Outro - 01/01'));
  assert.match(b.cell(7,8).note,/=H8\*2 - 03\/02 - Internet residencial/);assert.equal(b.value(7,8),301);
});
