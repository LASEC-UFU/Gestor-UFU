const {test}=require('node:test');
const assert=require('node:assert/strict');
const C=require('../../assets/contas/engine.js');

function fixture(year='2027',options={}) {
  const cells={B4:{v:'-',cardModel:{id:'section-test',type:'dual',view:'planned',preservePlanned:Array(12).fill(true),preserveActual:Array(12).fill(true)}},C4:{v:'Seção'},C5:{v:'Conta'},E5:{v:17}};
  for(let m=0;m<12;m++){
    cells[C.ref(4,5+3*m)]={v:-100-m};
    cells[C.ref(4,6+3*m)]={v:-80-m};
  }
  return new C.Book({version:1,active:0,styles:[{}],settings:{},sheets:[{name:year,cells,rows:{},cols:{},dimension:'A1:AM5',panelEnds:{4:6},panelRowsEnsured:true,panelVisibilityMigrated:true,merges:[],collapsed:[]}]},options);
}

test('seção usa Previsto no mês corrente e futuro, mesmo com Realizado preenchido',()=>{
  const b=fixture(),now=new Date(2027,0,31,23,59,59);
  assert.equal(b.cardEffectiveValue(4,5,b.sheet,now),-100);
  assert.equal(b.cardEffectiveValue(4,6,b.sheet,now),-100);
  assert.equal(b.cardEffectiveValue(4,8,b.sheet,now),-101);
  assert.equal(b.value(4,5),-100);
  assert.equal(b.value(4,6),-80);
});

test('mês encerrado usa Realizado não zero, incluindo valores negativos e positivos',()=>{
  const b=fixture(),now=new Date(2027,1,1);
  assert.equal(b.cardEffectiveValue(4,5,b.sheet,now),-80);
  b.edit(4,6,12);
  assert.equal(b.cardEffectiveValue(4,5,b.sheet,now),12);
});

test('Realizado zero ou vazio mantém Previsto após encerrar o mês',()=>{
  const b=fixture(),now=new Date(2027,1,1);
  for(const value of [0,'',-0]){
    b.edit(4,6,value);
    assert.equal(b.cardEffectiveValue(4,5,b.sheet,now),-100);
  }
});

test('considera o ano da aba e a passagem de dezembro para janeiro',()=>{
  const now=new Date(2027,0,1),past=fixture('2026'),future=fixture('2028');
  assert.equal(past.cardEffectiveValue(4,38,past.sheet,now),-91);
  assert.equal(future.cardEffectiveValue(4,5,future.sheet,now),-100);
});

test('não altera lançamentos, totais originais ou contas comuns',()=>{
  const b=fixture(),before=JSON.stringify(b.data),now=new Date(2027,1,1);
  assert.equal(b.cardEffectiveValue(5,5,b.sheet,now),17);
  assert.equal(b.cardEffectiveValue(4,5,b.sheet,now),-80);
  assert.equal(JSON.stringify(b.data),before);
  const unknown=fixture('Sem ano');
  assert.equal(unknown.cardEffectiveValue(4,5,unknown.sheet,now),-100);
});

test('referências fixas continuam literais e a automática acompanha a virada do mês sem editar',()=>{
  let now=new Date(2027,0,31,23,59,59);
  const b=fixture('2027',{now:()=>now});
  b.edit(5,8,'=seção.janeiro.automatico');
  b.edit(5,9,'=seção.janeiro.previsto');
  b.edit(5,11,'=seção.janeiro.realizado');
  assert.equal(b.value(5,8),-100);
  assert.equal(b.value(5,9),-100);
  assert.equal(b.value(5,11),-80);
  const before=JSON.stringify(b.data);
  now=new Date(2027,1,1);
  assert.equal(b.value(5,8),-80);
  assert.equal(b.value(5,9),-100);
  assert.equal(b.value(5,11),-80);
  assert.equal(JSON.stringify(b.data),before);
  const restored=new C.Book(JSON.parse(before),{now:()=>now});
  assert.equal(restored.value(5,8),-80);
  assert.equal(restored.value(5,9),-100);
  assert.equal(restored.value(5,11),-80);
  assert.equal(b.displayNamedFormula(b.cell(5,8).f),'seção.janeiro.automatico');
  assert.equal(b.automaticCardReference(4,6),'seção.janeiro.automatico');
  assert.equal(b.formula('seção.janeiro.automático'),-80);
});

test('automática reage às alterações do Realizado e ao retorno a zero',()=>{
  const b=fixture('2027',{now:()=>new Date(2027,1,1)});
  b.edit(4,6,'=F6');b.edit(6,6,-80);b.edit(5,8,'=seção.janeiro.automatico');
  assert.equal(b.value(5,8),-80);
  b.edit(6,6,-77);
  assert.equal(b.value(5,8),-77);
  b.edit(6,6,0);
  assert.equal(b.value(5,8),-100);
  assert.equal(b.formula('seção.janeiro.previsto'),-100);
  assert.equal(b.formula('seção.janeiro.realizado'),0);
});

test('automática mantém referência ao mover linhas e permite referência entre anos',()=>{
  const b=fixture('2027',{now:()=>new Date(2027,1,1)});
  b.edit(5,8,'=seção.janeiro.automatico');
  b.insertPanelRow(4,'below');
  assert.equal(b.value(6,8),-80);
  assert.equal(b.displayNamedFormula(b.cell(6,8).f),'seção.janeiro.automatico');
  const other=fixture('2026').sheet;b.data.sheets.push(other);b.reset();
  assert.equal(b.formula("AUTOMATICO('2026'!$AL$4:$AL$4)"),-91);
  const reference=b.automaticCardReference(4,38,other,true);
  assert.equal(reference,"'2026'!seção.dezembro.automatico");
  b.edit(6,11,'='+reference);
  assert.equal(b.value(6,11),-91);
  assert.equal(b.displayNamedFormula(b.cell(6,11).f),reference);
});

test('recusa referência automática inválida ou circular sem esconder o erro',()=>{
  const b=fixture('2027',{now:()=>new Date(2027,1,1)});
  assert.throws(()=>b.formula('conta.janeiro.automatico'),/seção Previsto\/Realizado/);
  assert.throws(()=>b.formula('AUTOMATICO(E4:F4)'),/único total/);
  assert.throws(()=>b.formula('AUTOMATICO(E5:E5)'),/seção Previsto\/Realizado/);
  b.edit(4,6,'=seção.janeiro.automatico');
  assert.throws(()=>b.value(4,6),/circular/);
});
