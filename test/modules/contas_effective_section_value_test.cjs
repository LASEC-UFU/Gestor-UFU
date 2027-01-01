const {test}=require('node:test');
const assert=require('node:assert/strict');
const C=require('../../assets/contas/engine.js');

function fixture(year='2027') {
  const cells={B4:{v:'-',cardModel:{id:'section-test',type:'dual',view:'planned',preservePlanned:Array(12).fill(true),preserveActual:Array(12).fill(true)}},C4:{v:'Seção'},C5:{v:'Conta'},E5:{v:17}};
  for(let m=0;m<12;m++){
    cells[C.ref(4,5+3*m)]={v:-100-m};
    cells[C.ref(4,6+3*m)]={v:-80-m};
  }
  return new C.Book({version:1,active:0,styles:[{}],settings:{},sheets:[{name:year,cells,rows:{},cols:{},dimension:'A1:AM5',panelEnds:{4:6},panelRowsEnsured:true,panelVisibilityMigrated:true,merges:[],collapsed:[]}]});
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
