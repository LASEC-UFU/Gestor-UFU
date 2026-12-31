const {test}=require('node:test');
const assert=require('node:assert/strict');
const {Book}=require('../../assets/contas/engine.js');

function fixture(){
  const s=Book.emptySheet('2027');s.cells={B4:{v:'-'},C4:{v:'Despesas'},C5:{v:'Conta'},E5:{v:2},F5:{f:'E5*2'},H5:{f:'ROUND(F5/10,0)'},I5:{f:'H5+1'},K5:{f:'100+1'}};
  s.dimension='A1:AM10';s.panelRowsEnsured=true;s.panelVisibilityMigrated=true;
  const b=new Book({sheets:[s],styles:[{}],settings:{},active:0});b.takeChanges();
  const counts=new Map(),formula=b.formula;b.formula=function(source,...args){counts.set(source,(counts.get(source)||0)+1);return formula.call(this,source,...args);};
  return {b,counts};
}

test('monthly merge visibility index follows layouts, merge edits and reset',()=>{
  const {b}=fixture();b.sheet.cells.B4.presentationColumns='planned';
  b.sheet.merges=['E5:F5','H5:I6'];b.reset();
  assert.equal(b.cellValueVisible(5,6),true);
  assert.equal(b.cellValueVisible(6,9),true);
  assert.equal(b.cellValueVisible(6,6),false);
  const index=b.mergeVisibilityCache.get(b.sheet);
  for(let i=0;i<100;i++)assert.equal(b.cellValueVisible(5,6),true);
  assert.equal(b.mergeVisibilityCache.get(b.sheet),index);
  b.sheet.merges=[];
  assert.equal(b.cellValueVisible(5,6),false);
  b.sheet.merges.push('E5:F5');
  assert.equal(b.cellValueVisible(5,6),true);
  b.sheet.merges[0]='H5:I5';b.reset();
  assert.equal(b.cellValueVisible(5,6),false);
});

test('recalculates only dependents, stops when an intermediate result is unchanged',()=>{
  const {b,counts}=fixture();assert.equal(b.value(5,9),1);assert.equal(b.value(5,11),101);
  counts.clear();b.edit(5,5,2.1);
  assert.equal(b.value(5,9),1);assert.equal(b.value(5,11),101);
  assert.equal(counts.get('E5*2'),1);assert.equal(counts.get('ROUND(F5/10,0)'),1);
  assert.equal(counts.get('H5+1'),undefined);assert.equal(counts.get('100+1'),undefined);
  counts.clear();b.edit(5,5,10);assert.equal(b.value(5,9),3);
  assert.equal(counts.get('H5+1'),1);assert.equal(counts.get('100+1'),undefined);
  assert.equal(b.takeChanges().full,false);
});

test('same value, note-only and formatting edits do not recalculate formulas',()=>{
  const {b,counts}=fixture();b.value(5,9);counts.clear();
  b.edit(5,5,2,'note');b.value(5,9);assert.equal(counts.size,0);
  b.edit(5,5,undefined,'new note');b.formatRange(5,5,5,5,{align:'left'});b.value(5,9);assert.equal(counts.size,0);
});

test('formula replacement removes old dependencies and registers new dependencies',()=>{
  const {b,counts}=fixture();b.value(5,6);b.edit(5,6,'=K5+1');assert.equal(b.value(5,6),102);
  counts.clear();b.edit(5,5,100);b.value(5,6);assert.equal(counts.size,0);
  b.edit(5,11,10);assert.equal(b.value(5,6),11);assert.equal(counts.get('K5+1'),1);
});

test('conditional formatting follows its value dependencies and keeps unrelated styles',()=>{
  const {b}=fixture();b.sheet.cf=[{type:'expression',formula:['E5>5'],ranges:'F5:F5',priority:1,style:{fg:'#ff0000'}}];b.reset();
  const other=b.style(5,11),before=b.style(5,6);assert.equal(before.fg,undefined);
  b.edit(5,5,10);assert.equal(b.style(5,6).fg,'#ff0000');assert.equal(b.style(5,11),other);
  b.edit(5,5,2);assert.equal(b.style(5,6).fg,undefined);
});

test('cross-sheet ranges propagate and formula errors recover without global reset',()=>{
  const {b}=fixture();const other=Book.emptySheet('2028');other.cells={E5:{f:"SUM('2027'!E5:F5)"},F5:{f:'1/E5'}};b.data.sheets.push(other);
  assert.equal(b.value(5,5,other),6);b.edit(5,5,0);assert.equal(b.value(5,5,other),0);
  assert.throws(()=>b.value(5,6,other),/zero/);b.edit(5,5,2);assert.equal(b.value(5,6,other),1/6);
  b.edit(5,5,'=F5');assert.throws(()=>b.value(5,5),/circular/);
  b.edit(5,5,3);assert.equal(b.value(5,6),6);
});

test('incremental results and conditional styles match a clean evaluation after mixed edits',()=>{
  const {b}=fixture();b.sheet.cf=[{type:'cellIs',operator:'greaterThan',formula:['10'],ranges:'F5:I5',priority:1,style:{fg:'#ff0000'}}];b.reset();
  const actual=book=>[5,6,8,9,11].map(c=>{try{return {value:book.value(5,c),style:book.style(5,c)};}catch(e){return {error:e.message};}});
  for(let i=0;i<80;i++){
    actual(b);
    if(i%7===0)b.edit(5,6,i%14===0?'=E5*3':'=K5+E5');
    else if(i%11===0)b.formatRange(5,6,5,6,{align:i%2?'left':'right'});
    else b.edit(5,5,i%13===0?'=1/0':(i*17)%29, 'note '+i);
    const clean=new Book(JSON.parse(JSON.stringify(b.data)));
    assert.deepEqual(actual(b),actual(clean),'iteration '+i);
  }
});
