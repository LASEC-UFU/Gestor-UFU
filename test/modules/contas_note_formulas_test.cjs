const {test}=require('node:test');
const assert=require('node:assert/strict');
const {Book}=require('../../assets/contas/engine.js');
const fixture=()=>new Book({active:0,styles:[{}],sheets:[{name:'2027',cells:{E7:{v:10},E8:{v:3},H7:{v:7,note:'Original',custom:{bg:'#abcdef'}}},dimension:'A1:AM9',cols:{},rows:{},merges:[],cf:[],collapsed:[]}],rules:[],pending:[],seen:[]});

test('prévia mostra valores atuais e descrições sem expor fórmulas ou alterar notas',()=>{
 const b=fixture(),note='=SUM(E7:E8) - 01/02 - Descontos UFU - 01/01\n=SUMIF(E7:E8,">0",E7:E8) - 01/02 - Crédito - 02/03\n-2.50 - 01/02 - Fixo - 01/01';
 b.cell(7,8).note=note;const before=JSON.stringify(b.data),preview=b.notePreview(note).replace(/\u00a0/g,' ');
 assert.equal(preview,'R$ 13,00 — Descontos UFU\nR$ 13,00 — Crédito · 2/3\n-R$ 2,50 — Fixo');
 assert.equal(JSON.stringify(b.data),before);assert.equal(b.cell(7,8).note,note);
 b.edit(7,5,20);assert.match(b.notePreview(note),/23,00/);assert.equal(b.cell(7,8).note,note);
});

test('prévia conserva texto livre e sinaliza fórmula inválida sem publicar a expressão',()=>{
 const b=fixture(),note='Observação livre\n=E7/0 - 01/02 - Conferir - 01/01\n=process.exit(1) - 01/02 - Inválido - 01/01';
 const before=JSON.stringify(b.data);assert.equal(b.notePreview(note),'Observação livre\nValor indisponível — Conferir\nValor indisponível — Inválido');assert.equal(JSON.stringify(b.data),before);
});

test('prévia calcula no contexto da aba informada',()=>{
 const b=fixture(),other={name:'2028',cells:{E7:{v:99}},rows:{},cols:{},dimension:'A1:AM9'};b.data.sheets.push(other);
 const note='=E7 - 01/02 - Valor - 01/01';assert.match(b.notePreview(note,other),/99,00/);assert.match(b.notePreview(note),/10,00/);
});
test('item com fórmula e metadados faz roundtrip sem executar código',()=>{
 const b=fixture(),line='=SUM(E7:E8) - 01/02 - Exemplo - 02/03 - Banco - Tipo - origem';
 const item=b.parseNotes(line)[0];assert.equal(item.formula,'SUM(E7:E8)');assert.equal(item.id,'origem');
 assert.equal(b.noteLine(item),line);assert.equal(item.description,'Exemplo');
});
test('valor agregado mistura fórmulas e quantias e continua calculado após mudar origem',()=>{
 const b=fixture(),note='=SUM(E7:E8) - 01/02 - Fórmula - 01/01\n2.50 - 01/02 - Fixo - 01/01\nObservação livre';
 assert.equal(b.applyAnnotatedValue(7,8,note),15.5);assert.ok(b.cell(7,8).f);
 b.edit(7,5,20);assert.equal(b.value(7,8),25.5);assert.equal(b.cell(7,8).note,note);
 assert.equal(new Book(JSON.parse(JSON.stringify(b.data))).value(7,8),25.5);
});
test('referência circular, expressão inválida e função indevida não gravam nada',()=>{
 const b=fixture(),before=JSON.stringify(b.data);
 for(const formula of ['H7+1','process.exit(1)','SUM(','E7/0']){
  assert.throws(()=>b.applyAnnotatedValue(7,8,`=${formula} - 01/02 - Erro - 01/01`));
  assert.equal(JSON.stringify(b.data),before);
 }
});
test('cálculo explícito da célula preserva notas e estilos',()=>{
 const b=fixture(),note='12.00 - 01/02 - Detalhe - 01/01\nTexto livre';
 b.applyAnnotatedValue(7,8,note,'=E7*2');assert.equal(b.value(7,8),20);assert.equal(b.cell(7,8).f,'E7*2');
 assert.equal(b.cell(7,8).note,note);assert.equal(b.cell(7,8).custom.bg,'#abcdef');
 b.applyAnnotatedValue(7,8,note,'50,25');assert.equal(b.value(7,8),50.25);assert.equal(b.cell(7,8).f,undefined);
});
test('quantias são somadas em centavos e parcelas projetadas usam valor calculado',()=>{
 const b=fixture();b.applyAnnotatedValue(7,8,'0.10 - 01/02 - A - 01/01\n0.20 - 01/02 - B - 01/01');assert.equal(b.value(7,8),0.3);
 b.edit(7,8,undefined,'=E7 - 01/02 - Parcela - 01/02');b.recalcNotes(7,8,true);
 assert.equal(b.value(7,8),10);assert.equal(b.value(7,11),10);assert.equal(b.cell(7,11).f,undefined);
});
test('Realizado nunca projeta parcelas, mesmo se solicitado por chamada antiga',()=>{
 const b=fixture();b.edit(7,9,undefined,'10.00 - 01/02 - Realizado - 01/03');
 b.recalcNotes(7,9,true);assert.equal(b.value(7,9),10);assert.equal(b.value(7,12),'');
});
