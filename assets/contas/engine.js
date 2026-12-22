'use strict';
// Motor independente da interface. Nunca executa VBA ou expressões JavaScript da planilha.
const Contas = (() => {
  const col = n => { let s=''; for(;n>0;n=Math.floor((n-1)/26)) s=String.fromCharCode(65+(n-1)%26)+s; return s; };
  const coord = ref => { const m=/^\$?([A-Z]+)\$?(\d+)$/i.exec(ref); if(!m) throw Error('Referência inválida: '+ref); return [Number(m[2]), [...m[1].toUpperCase()].reduce((n,c)=>n*26+c.charCodeAt(0)-64,0)]; };
  const ref = (r,c) => col(c)+r;
  const range = text => { const a=text.split(':').map(coord); return [a[0],a[1]||a[0]]; };
  const money = text => { let s=String(text).replace(/R\$|\s/g,''); if(s.includes(',')) s=s.replace(/\./g,'').replace(',','.'); if(!/^[+-]?\d+(\.\d{1,2})?$/.test(s)) throw Error('Valor monetário inválido.'); return Math.round(Number(s)*100); };
  const normalized = s => String(s).replace(/\s/g,'').toUpperCase();
  const clone = value => JSON.parse(JSON.stringify(value));
  class Book {
    constructor(data) { if(!data||!Array.isArray(data.sheets)||!data.sheets.length)throw Error('Pasta inválida.');this.data=data;data.rules??=[];data.pending??=[];data.seen??=[];data.styles??=[{}];this.undoStack=[];this.redoStack=[];this.reset();this.migrateLegacy();this.linkYearBalances();this.migratePanelVisibility(); }
    get sheet() { return this.data.sheets[this.data.active||0]; }
    reset() { this.cache=new Map(); this.visiting=new Set();this.styleCache=new Map();this.ruleIndex=null; }
    migrateLegacy() {
      const aux=this.data.sheets.find(s=>s.name==='BDados');this.data.settings??={};if(!aux)return;
      const val=(r,c)=>this.cell(r,c,aux).v;
      const activeName=this.sheet.name==='BDados'?String(val(1,2)):this.sheet.name;
      this.data.settings={statementPath:String(val(3,2)||''),firstCategoryRow:Number(val(6,2))||1,lastCategoryRow:Number(val(7,2))||9999,selectedRow:Number(val(4,2))||7,selectedColumn:Number(val(5,2))||5,...this.data.settings};
      if(!this.data.legacyMigrated){
      const count=Number(val(2,13))||0;
      for(let r=3;r<3+count;r++){const amount=val(r,4);if(amount===''||amount===undefined)continue;this.data.pending.push({amount:money(amount),day:+val(r,5),month:+val(r,6),description:String(val(r,7)||''),installment:+val(r,8)||1,total:+val(r,9)||1,bank:String(val(r,10)||''),type:String(val(r,11)||''),id:String(val(r,12)||'')});}
      for(let r=3;r<=70;r++){const pattern=val(r,15),label=val(r,16);if(!pattern||!label)continue;const item=Object.entries(this.sheet.cells).find(([key,v])=>/^C\d+$/.test(key)&&normalized(v.v)===normalized(label));if(item)this.data.rules.push({pattern:String(pattern),row:coord(item[0])[0],sheet:this.sheet.name});}
      }
      this.data.sheets=this.data.sheets.filter(s=>s.name!=='BDados');
      if(!this.data.sheets.length)throw Error('O arquivo contém somente dados auxiliares, sem uma aba financeira.');
      this.data.active=Math.max(0,this.data.sheets.findIndex(s=>s.name===activeName));
      this.data.legacyMigrated=true;
      this.reset();
    }
    checkpoint() { this.undoStack.push(JSON.stringify(this.data)); if(this.undoStack.length>40)this.undoStack.shift();this.redoStack=[]; }
    undo(redo=false) { const from=redo?this.redoStack:this.undoStack,to=redo?this.undoStack:this.redoStack;if(!from.length)return;to.push(JSON.stringify(this.data));this.data=JSON.parse(from.pop());this.reset(); }
    cell(r,c,s=this.sheet) { return s.cells[ref(r,c)]||{v:'',s:0}; }
    edit(r,c,value,note,style) { const old=this.cell(r,c); const next={...old}; if(value!==undefined){if(typeof value==='string'&&value.startsWith('=')){next.f=value.slice(1);next.v='';}else{delete next.f;next.v=value;}} if(note!==undefined)next.note=note;if(style)next.custom={...next.custom,...style};this.sheet.cells[ref(r,c)]=next;this.reset(); }
    previousMonthValue(r,c) {
      if(r<=3||c<5||c>39||(c-5)%3===2)throw Error('Selecione uma célula de previsto ou realizado.');
      let source=this.sheet,column=c-3;
      if(c<8){source=this.data.sheets.find(s=>s.name===String(Number(this.sheet.name)-1));column=c+33;if(!source)throw Error('Janeiro exige a aba do ano anterior para copiar dezembro. Informe um valor novo.');}
      const value=this.value(r,column,source);
      if(typeof value!=='number'||!Number.isFinite(value))throw Error('A mesma linha no mês anterior não contém um valor numérico.');
      return value;
    }
    copyPreviousMonth(r,c) {this.edit(r,c,this.previousMonthValue(r,c));}
    linkYearBalances() {
      for(const sheet of this.data.sheets){if(!/^\d{4}$/.test(sheet.name))continue;const previous=this.data.sheets.find(s=>s.name===String(Number(sheet.name)-1));if(!previous)continue;
        for(const c of [5,6]){const key=ref(4,c);sheet.cells[key]={...(sheet.cells[key]||{s:0,v:''}),f:`${ref(5,c)}+'${previous.name}'!${ref(4,c+33)}`};}
        sheet.openingBalanceSource=previous.name;
      }this.reset();
    }
    clearRange(r1,c1,r2,c2) {
      let count=0;
      for(let r=Math.min(r1,r2);r<=Math.max(r1,r2);r++){if(r<=5||['+','-'].includes(this.cell(r,2).v))continue;for(let c=Math.min(c1,c2);c<=Math.max(c1,c2);c++){if(c<5||c>39||(c-5)%3===2)continue;this.edit(r,c,'','');count++;}}
      return count;
    }
    value(r,c,s=this.sheet) {
      const key=s.name+'!'+ref(r,c);if(this.cache.has(key))return this.cache.get(key);
      if(this.visiting.has(key))throw Error('Referência circular em '+key);
      const cell=this.cell(r,c,s);if(!cell.f)return cell.v??'';
      this.visiting.add(key);
      try { const v=this.formula(cell.f,s);this.cache.set(key,v);return v; } finally {this.visiting.delete(key);}
    }
    formula(source,s=this.sheet) {
      const tokens=source.match(/"(?:[^"]|"")*"|(?:'[^']+'|[A-Za-z_][\w ]*)!\$?[A-Z]+\$?\d+(?::\$?[A-Z]+\$?\d+)?|\$?[A-Z]+\$?\d+(?::\$?[A-Z]+\$?\d+)?|\d+(?:\.\d+)?(?:[Ee][+-]?\d+)?|[A-Za-z_][\w.]*|<>|<=|>=|[()+\-*/^,;=<>]/g)||[];
      if(tokens.join('').replace(/\s/g,'')!==source.replace(/\s/g,''))throw Error('Fórmula não suportada: '+source);
      let at=0;
      const scalar=v=>Array.isArray(v)?Number(v[0]?.v||0):typeof v==='string'?(Number(v)||0):Number(v||0);
      const flatten=v=>Array.isArray(v)?v.map(x=>x.v):[v];
      const cells=t=>{let sheet=s,addr=t;if(t.includes('!')){const i=t.lastIndexOf('!');sheet=this.data.sheets.find(x=>x.name===t.slice(0,i).replace(/^'|'$/g,''));addr=t.slice(i+1);if(!sheet)throw Error('Aba ausente');}const [a,b]=range(addr);const values=[];for(let r=a[0];r<=b[0];r++)for(let c=a[1];c<=b[1];c++)values.push({v:this.value(r,c,sheet),r,c,s:sheet});return values;};
      const atom=()=>{
        const t=tokens[at++];if(!t)throw Error('Fórmula incompleta');
        if(t==='+'||t==='-')return (t==='-'?-1:1)*scalar(atom());
        if(t==='('){const v=expr(0);if(tokens[at++]!==')')throw Error('Parêntese ausente');return v;}
        if(t.startsWith('"'))return t.slice(1,-1).replace(/""/g,'"');
        if(/^\d/.test(t))return Number(t);
        if(tokens[at]==='('){at++;const args=[];if(tokens[at]!==')')do{args.push(expr(0));}while(tokens[at]===','||tokens[at]===';' ? (at++,true):false);if(tokens[at++]!==')')throw Error('Parêntese ausente');
          const f=t.toUpperCase();if(f==='SUM')return args.flatMap(flatten).reduce((n,v)=>n+(Number(v)||0),0);
          if(f==='SUMIF'){const test=args[0],criterion=args[1],sum=args[2]||test;if(!Array.isArray(test)||!Array.isArray(sum))throw Error('SUMIF exige intervalos');
            // Excel redimensiona sum_range ao tamanho de range, mesmo se ele tiver duas colunas.
            const first=sum[0],base=test[0];return test.reduce((n,item)=>n+(this.matches(item.v,criterion)?Number(this.value(first.r+item.r-base.r,first.c+item.c-base.c,first.s))||0:0),0);}
          if(f==='ABS')return Math.abs(scalar(args[0]));if(f==='ROUND')return Number(scalar(args[0]).toFixed(scalar(args[1])));
          if(f==='MIN')return Math.min(...args.flatMap(flatten).map(Number));if(f==='MAX')return Math.max(...args.flatMap(flatten).map(Number));
          throw Error('Função não suportada: '+f);
        }
        if(/\d$/.test(t)){const v=cells(t);return t.includes(':')?v:v[0].v;}
        throw Error('Termo não suportado: '+t);
      };
      const prec={'=':1,'<>':1,'<':1,'>':1,'<=':1,'>=':1,'+':2,'-':2,'*':3,'/':3,'^':4};
      const expr=min=>{let left=atom();while(at<tokens.length&&prec[tokens[at]]>=min){const op=tokens[at++],right=expr(prec[op]+(op==='^'?0:1)),a=scalar(left),b=scalar(right);left=op==='+'?a+b:op==='-'?a-b:op==='*'?a*b:op==='/'?(b===0?(()=>{throw Error('Divisão por zero');})():a/b):op==='^'?a**b:op==='='?String(left).toUpperCase()===String(right).toUpperCase():op==='<>'?String(left)!==String(right):op==='<'?a<b:op==='>'?a>b:op==='<='?a<=b:a>=b;}return left;};
      const result=expr(0);if(at!==tokens.length)throw Error('Fórmula inválida: '+source);return Array.isArray(result)?scalar(result):result;
    }
    matches(value,criterion) {
      const text=String(criterion),m=/^(>=|<=|<>|>|<|=)(.*)$/.exec(text);
      if(m){const a=Number(value),b=Number(m[2]);if(!Number.isNaN(a)&&!Number.isNaN(b))return m[1]==='>'?a>b:m[1]==='<'?a<b:m[1]==='>='?a>=b:m[1]==='<='?a<=b:m[1]==='<>'?a!==b:a===b;}
      const pattern=text.replace(/[.+^${}()|[\]\\]/g,'\\$&').replace(/\*/g,'.*').replace(/\?/g,'.');return new RegExp('^'+pattern+'$','i').test(String(value));
    }
    style(r,c) {
      const key=ref(r,c);if(this.styleCache.has(key))return this.styleCache.get(key);
      const s=this.sheet,cell=this.cell(r,c),base={...(this.data.styles[cell.s||0]||{})};
      if(!this.ruleIndex){this.ruleIndex=new Map();for(const rule of [...(s.cf||[])].sort((a,b)=>b.priority-a.priority)){for(const text of rule.ranges.split(/\s+/)){const[a,b]=range(text);for(let rr=a[0];rr<=b[0];rr++)for(let cc=a[1];cc<=b[1];cc++){const key=ref(rr,cc),list=this.ruleIndex.get(key)||[];if(!list.includes(rule))list.push(rule);this.ruleIndex.set(key,list);}}}}
      const rules=this.ruleIndex.get(key)||[];
      for(const rule of rules){let applies=false;
          try{if(rule.type==='cellIs'){const n=Number(this.value(r,c)),v=Number(rule.formula[0]);applies=rule.operator==='lessThan'?n<v:rule.operator==='greaterThan'?n>v:rule.operator==='equal'?n===v:false;}
          else if(rule.type==='expression'){const origin=range(rule.ranges.split(/\s+/)[0])[0];const formula=rule.formula[0].replace(/(\$?)([A-Z]+)(\$?)(\d+)/g,(_,ac,cc,ar,rr)=>ref(ar?Number(rr):Number(rr)+r-origin[0],ac?coord(cc+'1')[1]:coord(cc+'1')[1]+c-origin[1]));applies=Boolean(this.formula(formula));}}catch(_){/* Preserve invalid legacy #REF rules without applying them. */}
        if(applies)for(const[k,v]of Object.entries(rule.style))if(v!==null)base[k]=v;
      }
      const result={...base,...cell.custom};this.styleCache.set(key,result);return result;
    }
    migratePanelVisibility() {
      for(const s of this.data.sheets){if(s.panelVisibilityMigrated)continue;
        const starts=Object.entries(s.cells).filter(([k,v])=>/^B\d+$/.test(k)&&['+','-'].includes(v.v)).map(([k])=>coord(k)[0]).sort((a,b)=>a-b),collapsed=new Set(s.collapsed||[]);
        const last=Math.max(range(s.dimension)[1][0],...Object.keys(s.cells).map(k=>coord(k)[0]));
        starts.forEach((start,i)=>{const end=starts[i+1]||last+1,children=[];for(let r=start+1;r<end;r++)if(this.cell(r,3,s).v!=='')children.push(r);
          if(children.length&&children.every(r=>s.rows?.[r]?.hidden))collapsed.add(start);
        });s.collapsed=[...collapsed];s.panelVisibilityMigrated=true;
      }
    }
    toggle(row) {const a=new Set(this.sheet.collapsed||[]);if(a.has(row))a.delete(row);else a.add(row);this.sheet.collapsed=[...a];}
    visibleRows() {
      const s=this.sheet,limit=Math.max(range(s.dimension)[1][0],...Object.keys(s.cells).map(k=>coord(k)[0]));const out=[];let hide=false,inPanel=false;
      for(let r=1;r<=limit;r++){const marker=this.cell(r,2).v;if(marker==='+'||marker==='-'){inPanel=true;out.push(r);hide=(s.collapsed||[]).includes(r);}else if(!hide&&(inPanel||!s.rows?.[r]?.hidden))out.push(r);}return out;
    }
    addPanel(name,labels,bg,fg) {
      if(!name.trim()||!labels.length)throw Error('Informe nome e contas do painel.');
      let r=Math.max(range(this.sheet.dimension)[1][0],...Object.keys(this.sheet.cells).map(k=>coord(k)[0]))+2;
      this.edit(r,2,'-');this.edit(r,3,name,undefined,{bg,fg,bold:true});
      for(let m=0;m<12;m++){for(let offset=0;offset<2;offset++){const c=5+3*m+offset;this.edit(r,c,`=SUM(${ref(r+1,c)}:${ref(r+labels.length,c)})`,undefined,{bg,fg,bold:true});
        const balance=this.cell(5,c);this.edit(5,c,`=(${balance.f||balance.v||0})+${ref(r,c)}`);
        if(!this.cell(4,c).f)this.edit(4,c,`=${ref(5,c)}${m?'+SUM('+ref(4,c-3)+')':''}`);
      }}
      if(!this.cell(4,3).v)this.edit(4,3,'Balanço Geral');if(!this.cell(5,3).v)this.edit(5,3,'Balanço do Mês');
      labels.forEach((name,i)=>{this.edit(r+i+1,3,name,undefined,{bg,fg});for(let m=0;m<12;m++)this.edit(r+i+1,5+3*m,0);});
      this.sheet.dimension='A1:AM'+(r+labels.length);return r;
    }
    parseNotes(text) {
      return text.split(/\r?\n/).filter(x=>x.trim()).map(line=>{
        const m=/^\s*([+-]?\d+(?:[.,]\d+)?)\s+-\s+(\d{1,2})\/(\d{1,2})\s+-\s+(.+?)(?:\s+-\s+(\d+)\/(\d+))?(?:\s+-\s+(.*?)\s+-\s+(.*?)\s+-\s+(.*))?\s*$/.exec(line);
        return m?{amount:money(m[1]),day:+m[2],month:+m[3],description:m[4],installment:+m[5]||1,total:+m[6]||1,bank:m[7]||'',type:m[8]||'',id:m[9]||''}:null;
      });
    }
    noteLine(t) {return `${(t.amount/100).toFixed(2)} - ${String(t.day).padStart(2,'0')}/${String(t.month).padStart(2,'0')} - ${t.description} - ${String(t.installment).padStart(2,'0')}/${String(t.total).padStart(2,'0')}${t.bank||t.id?' - '+t.bank+' - '+t.type+' - '+t.id:''}`;}
    recalcNotes(row,column,project=false) {
      const cell=this.cell(row,column),items=this.parseNotes(cell.note||'');
      if(items.some(t=>!t))throw Error('Há linhas de anotação fora do padrão valor - dia/mês - descrição - parcela/total. Corrija-as antes de recalcular.');
      this.edit(row,column,items.reduce((n,t)=>n+t.amount,0)/100);
      if(project)for(const t of items){if(t.installment<t.total)this.insert(row,{...t,installment:t.installment+1},column+3,true);}
    }
    insert(row,t,column=5+3*(t.month-1),project=true) {
      if(!Number.isInteger(t.amount)||!t.description.trim()||t.month<1||t.month>12||t.day<1||t.day>31||t.installment<1||t.installment>t.total||t.total>600)throw Error('Confira valor, data e parcelas (máximo 600).');
      const target=new Date(Number(this.sheet.name.match(/\d{4}/)?.[0]||2027),t.month-1,t.day);if(target.getMonth()!==t.month-1)throw Error('Data inválida.');
      if(column>39) {const year=Number(this.sheet.name.match(/\d{4}/)?.[0]||new Date().getFullYear())+1;const future={...t,month:1,year,reason:'Parcela no próximo ano: selecione a aba de destino.'};if(!this.data.pending.some(x=>x.year===year&&x.id===future.id&&x.description===future.description&&x.installment===future.installment&&x.amount===future.amount&&x.day===future.day&&x.bank===future.bank))this.data.pending.push(future);return;}
      const old=this.cell(row,column),line=this.noteLine(t),lines=(old.note||'').split(/\r?\n/).filter(Boolean);
      if(!lines.some(x=>normalized(x)===normalized(line))){lines.push(line);lines.sort((a,b)=>{const x=this.parseNotes(a)[0],y=this.parseNotes(b)[0];return x&&y?(x.month*31+x.day)-(y.month*31+y.day):0;});this.edit(row,column,undefined,lines.join('\n'));this.recalcNotes(row,column);}
      if(project&&t.installment<t.total)this.insert(row,{...t,installment:t.installment+1},column+3,true);
    }
    importOfx(text) {
      const tag=(block,name)=>new RegExp('<'+name+'>([^<\\r\\n]*)','i').exec(block)?.[1]?.trim()||'';
      const bank=tag(text,'ORG')||tag(text,'BANKID'),account=tag(text,'ACCTID');let added=0,duplicates=0;
      for(const match of text.matchAll(/<STMTTRN>([\s\S]*?)<\/STMTTRN>/gi)) {
        const block=match[1],date=tag(block,'DTPOSTED'),id=tag(block,'FITID'),description=tag(block,'MEMO')||tag(block,'NAME'),parts=/(?:\s|\u00a0)(\d{1,3})\/(\d{1,3})(?:\s|$)/.exec(description);
        if(!/^\d{8}/.test(date))throw Error('OFX contém data inválida.');
        const t={amount:money(tag(block,'TRNAMT')),day:+date.slice(6,8),month:+date.slice(4,6),year:+date.slice(0,4),description,installment:parts?+parts[1]:1,total:parts?+parts[2]:1,bank,type:tag(block,'TRNTYPE'),id};
        const key=[bank,account,id||[date,t.amount,description].join('|')].join('|');
        if(this.data.seen.includes(key)){duplicates++;continue;}
        this.data.seen.push(key);const rule=this.data.rules.find(r=>(!r.sheet||r.sheet===this.sheet.name)&&this.matches(normalized(description),normalized(r.pattern)));
        const wrongYear=String(this.sheet.name).match(/\d{4}/)?.[0]!==String(t.year);
        if(rule&&!wrongYear)this.insert(rule.row,t);else this.data.pending.push({...t,reason:wrongYear?'Ano diferente da aba selecionada.':''});added++;
      }
      if(!added&&!duplicates)throw Error('Nenhuma transação OFX encontrada.');return {added,duplicates};
    }
    classify(index,row,remember) {
      const t=this.data.pending[index];if(!t)throw Error('Lançamento não encontrado.');
      const year=Number(this.sheet.name.match(/\d{4}/)?.[0]);if(t.year&&year&&t.year!==year)throw Error('Selecione a aba do ano '+t.year+' antes de classificar.');
      if(remember)this.data.rules.push({pattern:t.description,row,sheet:this.sheet.name});
      this.insert(row,t);this.data.pending.splice(index,1);
    }
    importCsv(text) {
      const records=[];let row=[],field='',quoted=false;const separator=text.split(/\r?\n/)[0].includes(';')?';':',';
      for(let i=0;i<text.length;i++){const ch=text[i];if(ch==='"'){if(quoted&&text[i+1]==='"'){field+='"';i++;}else quoted=!quoted;}else if(!quoted&&(ch===separator||ch==='\n')){row.push(field.replace(/\r$/,''));field='';if(ch==='\n'){records.push(row);row=[];}}else field+=ch;}if(quoted)throw Error('CSV contém aspas sem fechamento.');if(field||row.length){row.push(field);records.push(row);}
      const header=(records.shift()||[]).map(h=>h.replace(/^\uFEFF/,'').trim().toLowerCase());for(const key of ['data','valor','descricao'])if(!header.includes(key))throw Error('CSV exige cabeçalho data;valor;descricao.');
      let added=0,duplicates=0;
      for(const row of records.filter(r=>r.some(x=>x.trim()))){const get=k=>row[header.indexOf(k)]||'',m=/^(\d{2})\/(\d{2})\/(\d{4})$/.exec(get('data')),iso=/^(\d{4})-(\d{2})-(\d{2})$/.exec(get('data'));if(!m&&!iso)throw Error('Data CSV inválida (dd/mm/aaaa ou aaaa-mm-dd).');
        const t={amount:money(get('valor')),day:+(m?m[1]:iso[3]),month:+(m?m[2]:iso[2]),year:+(m?m[3]:iso[1]),description:get('descricao'),bank:get('banco'),type:get('tipo'),id:get('id'),installment:+get('parcela')||1,total:+get('total')||1};
        const date=new Date(t.year,t.month-1,t.day);if(date.getFullYear()!==t.year||date.getMonth()!==t.month-1||date.getDate()!==t.day)throw Error('Data CSV inválida.');const key=['csv',t.bank,t.id||[get('data'),t.amount,t.description].join('|')].join('|');if(this.data.seen.includes(key)){duplicates++;continue;}this.data.seen.push(key);this.data.pending.push(t);added++;
      }return{added,duplicates};
    }
    cloneSheet(name,clear=false) {
      if(!name.trim()||this.data.sheets.some(s=>s.name===name))throw Error('Nome de aba vazio ou já existente.');
      const sheet=clone(this.sheet);sheet.name=name;if(clear)for(const cell of Object.values(sheet.cells)){if(typeof cell.v==='number'&&!cell.f)cell.v=0;delete cell.note;}
      this.data.sheets.push(sheet);this.data.active=this.data.sheets.length-1;this.linkYearBalances();
    }
  }
  return {Book,coord,ref,col,range,money};
})();
if(typeof module!=='undefined')module.exports=Contas;
