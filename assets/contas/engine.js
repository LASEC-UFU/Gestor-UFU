'use strict';
// Motor independente da interface. Nunca executa VBA ou expressões JavaScript da planilha.
const Contas = (() => {
  const col = n => { let s=''; for(;n>0;n=Math.floor((n-1)/26)) s=String.fromCharCode(65+(n-1)%26)+s; return s; };
  const coord = ref => { const m=/^\$?([A-Z]+)\$?(\d+)$/i.exec(ref); if(!m) throw Error('Referência inválida: '+ref); return [Number(m[2]), [...m[1].toUpperCase()].reduce((n,c)=>n*26+c.charCodeAt(0)-64,0)]; };
  const ref = (r,c) => col(c)+r;
  const range = text => { const a=text.split(':').map(coord); return [a[0],a[1]||a[0]]; };
  const money = text => { let s=String(text).replace(/R\$|\s/g,''); if(s.includes(',')) s=s.replace(/\./g,'').replace(',','.'); if(!/^[+-]?\d+(\.\d{1,2})?$/.test(s)) throw Error('Valor monetário inválido.'); return Math.round(Number(s)*100); };
  const normalized = s => String(s).replace(/\s/g,'').toUpperCase();
  const months = ['Janeiro','Fevereiro','Março','Abril','Maio','Junho','Julho','Agosto','Setembro','Outubro','Novembro','Dezembro'];
  const referenceName = name => String(name??'').normalize('NFC').trim().toLowerCase().replace(/[^\p{L}\p{N}_]+/gu,'_').replace(/^_+|_+$/g,'');
  const referenceKey = name => name.normalize('NFD').replace(/\p{M}/gu,'').toLowerCase();
  const monthColumns = ['previsto','realizado'];
  const namedReference = /^(?<name>[\p{L}\p{N}_]+(?:\.[\p{L}\p{N}_]+)*)\.(?<month>\p{L}+)\.(?<period>previsto|realizado|automatico|automático)$/iu;
  const clone = value => JSON.parse(JSON.stringify(value));
  // Lazy computed state, with dynamic dependency edges and per-node versions.
  // Downstream nodes are evaluated only when a dependency's result changed.
  class ReactiveCells {
    constructor(){this.nodes=new Map();this.reverse=new Map();this.active=null;}
    read(key,compute,equal=Object.is){
      let node=this.nodes.get(key);
      if(!node){node={compute,equal,dirty:true,forced:true,version:0,deps:new Map()};this.nodes.set(key,node);}
      const parent=this.active;
      if(node.evaluating){if(parent)parent.deps.set(key,node.version);throw Error('Referência circular em '+key);}
      node.evaluating=true;
      try{
        if(node.dirty){
          let changed=node.forced;
          if(!changed)for(const[dep,version]of node.deps){if(this.nodes.get(dep).evaluating){changed=true;break;}try{this.read(dep,this.nodes.get(dep).compute);}catch(_){}if(this.nodes.get(dep).version!==version){changed=true;break;}}
          if(changed){
            for(const dep of node.deps.keys())this.reverse.get(dep)?.delete(key);
            const deps=new Map();this.active={key,deps};let value,error;
            try{value=compute();}catch(e){error=e;}
            finally{this.active=parent;}
            if(node.version===0||!node.equal(node.value,value)||String(node.error?.message||'')!==String(error?.message||''))node.version++;
            node.value=value;node.error=error;node.deps=deps;
            for(const dep of deps.keys()){if(!this.reverse.has(dep))this.reverse.set(dep,new Set());this.reverse.get(dep).add(key);}
          }
          node.dirty=false;node.forced=false;
        }
        if(parent)parent.deps.set(key,node.version);
        if(node.error)throw node.error;
        return node.value;
      }finally{node.evaluating=false;}
    }
    invalidate(key){
      const affected=new Set(),visit=(id,force=false)=>{if(affected.has(id))return;affected.add(id);const node=this.nodes.get(id);if(node){node.dirty=true;node.forced||=force;}for(const dep of this.reverse.get(id)||[])visit(dep);};
      visit(key,true);return affected;
    }
  }
  const cardId = () => typeof globalThis.crypto.randomUUID==='function'?globalThis.crypto.randomUUID():'10000000-1000-4000-8000-100000000000'.replace(/[018]/g,c=>(Number(c)^globalThis.crypto.getRandomValues(new Uint8Array(1))[0]&15>>Number(c)/4).toString(16));
  class Book {
    constructor(data,{now=()=>new Date()}={}) { if(!data||!Array.isArray(data.sheets)||!data.sheets.length)throw Error('Pasta inválida.');this.now=now;this.hasAutomaticReferences=false;this.referenceDate=now();this.referencePeriod=this.referenceDate.getFullYear()*12+this.referenceDate.getMonth();this.data=data;data.rules??=[];data.pending??=[];data.seen??=[];data.styles??=[{}];this.undoStack=[];this.redoStack=[];this.reset();this.migrateLegacy();for(const sheet of data.sheets)this.markBalanceRows(sheet);this.linkYearBalances();this.migratePanelVisibility();this.ensurePanelRows();this.applyCardConversions(); }
    applyCardConversions() {
      this.cardConversionErrors=[];const active=this.data.active;
      try{for(let i=0;i<this.data.sheets.length;i++){
        const request=this.data.sheets[i].pendingCardConversion;if(!request)continue;this.data.active=i;
        try{const headers=Object.entries(this.sheet.cells).filter(([key,cell])=>/^B\d+$/.test(key)&&['+','-'].includes(cell.v)&&this.cell(Number(key.slice(1)),3).v===request.displayName);if(headers.length!==1)throw Error('O nome do card deve identificar um único destino.');
          this.setCardType(Number(headers[0][0].slice(1)),request.type==='dual-planned-only'?'dual':request.type,{plannedOnly:request.type==='dual-planned-only'});delete this.sheet.pendingCardConversion;this.cardConversionsApplied=true;
        }catch(error){this.cardConversionErrors.push(this.sheet.name+': '+error.message);}
      }}finally{this.data.active=active;this.reset();}
    }
    get sheet() { return this.data.sheets[this.data.active||0]; }
    reset() { this.cache=new Map(); this.visiting=new Set();this.styleCache=new Map();this.areaScopeCache=new Map();this.mergeVisibilityCache=new WeakMap();this.structureCache=new WeakMap();this.namedReferenceCache=new WeakMap();this.ruleIndex=null;this.reactive=new ReactiveCells();this.changes={full:true,cells:new Set()};this.syncDualTotals(); }
    cellStateKey(r,c,s=this.sheet){return s.name+'!'+ref(r,c);}
    invalidateCell(r,c,{value=true,style=true}={}){
      const key=this.cellStateKey(r,c);
      for(const type of [value?'value:':null,style?'style:':null].filter(Boolean))for(const id of this.reactive.invalidate(type+key)){
        const address=id.slice(id.indexOf(':')+1);this.changes.cells.add(address);
        if(id.startsWith('value:'))this.cache.delete(address);
        if(id.startsWith('style:')&&address.startsWith(this.sheet.name+'!'))this.styleCache.delete(address.slice(this.sheet.name.length+1));
      }
      this.changes.cells.add(key);
    }
    takeChanges(){const changes=this.changes;this.changes={full:false,cells:new Set()};return changes;}
    structure(s=this.sheet) {
      const old=this.structureCache.get(s);if(old&&old.cells===s.cells&&old.dimension===s.dimension&&old.parents===s.panelParents)return old;
      const keys=Object.keys(s.cells||{}),headers=keys.filter(key=>/^B\d+$/.test(key)&&['+','-'].includes(s.cells[key].v)).map(key=>Number(key.slice(1))).sort((a,b)=>a-b),limit=keys.reduce((n,key)=>Math.max(n,coord(key)[0]),range(s.dimension)[1][0]);
      const ends=new Map();for(let i=0;i<headers.length;i++){const start=headers[i],level=this.panelLevel(start,s);ends.set(start,headers.slice(i+1).find(r=>this.panelLevel(r,s)<=level)||limit+1);}
      const value={cells:s.cells,dimension:s.dimension,parents:s.panelParents,headers,limit,ends};this.structureCache.set(s,value);return value;
    }
    formatRange(r1,c1,r2,c2,style,columns=null) {
      const top=Math.min(r1,r2),bottom=Math.max(r1,r2),cols=columns||Array.from({length:Math.abs(c2-c1)+1},(_,i)=>Math.min(c1,c2)+i);
      if(top<1||bottom>10000||(bottom-top+1)*cols.length>100000)throw Error('Selecione até 100.000 células para formatar.');
      const changed=new Set();for(let r=top;r<=bottom;r++)for(const c of cols)changed.add(ref(r,c));
      for(const text of this.sheet.merges||[]){const[a,b]=range(text);if(a[0]<=bottom&&b[0]>=top&&cols.some(c=>c>=a[1]&&c<=b[1]))for(let r=a[0];r<=b[0];r++)for(let c=a[1];c<=b[1];c++)changed.add(ref(r,c));}
      for(const key of changed){const[r,c]=coord(key),cell=this.cell(r,c);this.sheet.cells[key]={...cell,custom:{...cell.custom,...style}};this.invalidateCell(r,c,{value:false});}return changed;
    }
    setColumnWidths(columns,pixels) {
      if(!Number.isFinite(pixels)||pixels<20||pixels>2000)throw Error('Largura: 20 a 2000 pixels.');this.sheet.cols??={};
      for(const column of columns){this.sheet.cols[column]={...this.sheet.cols[column],width:pixels};}
    }
    setRowHeights(rows,pixels) {
      if(!Number.isFinite(pixels)||pixels<25||pixels>1000)throw Error('Altura: 25 a 1000 pixels.');this.sheet.rows??={};
      for(const row of rows){this.sheet.rows[row]={...this.sheet.rows[row],height:pixels/1.333};}
    }
    cardModel(row,s=this.sheet) { return this.cell(row,2,s).cardModel; }
    refreshReferencePeriod() {
      const now=this.now(),period=now.getFullYear()*12+now.getMonth();this.referenceDate=now;
      if(period===this.referencePeriod)return false;
      this.referencePeriod=period;this.referencePeriodDirty=true;
      for(const key of this.reactive.invalidate('calendar:period')){
        if(!key.startsWith('value:')&&!key.startsWith('style:'))continue;
        const address=key.slice(key.indexOf(':')+1);this.changes.cells.add(address);
        if(key.startsWith('value:'))this.cache.delete(address);
        else if(address.startsWith(this.sheet.name+'!'))this.styleCache.delete(address.slice(this.sheet.name.length+1));
      }
      return true;
    }
    cardEffectiveValue(row,column,s=this.sheet,asOf=new Date()) {
      const month=Math.floor((column-5)/3),offset=(column-5)%3;
      if(this.cardModel(row,s)?.type!=='dual'||month<0||month>=12||offset>1)return this.value(row,column,s);
      const plannedColumn=5+3*month,year=s.name.match(/(?:^|\D)(\d{4})(?=\D|$)/)?.[1];
      if(!year||Number(year)*12+month>=asOf.getFullYear()*12+asOf.getMonth())return this.value(row,plannedColumn,s);
      const actual=Number(this.value(row,plannedColumn+1,s));
      if(!Number.isFinite(actual))throw Error('O total Realizado da seção deve ser um valor numérico.');
      return actual!==0?actual:this.value(row,plannedColumn,s);
    }
    renewCardAreaId(marker,ids) {
      const old=marker.cardModel?.id||marker.singleCardAreaId;
      if(!old)return;
      const id=cardId();
      if(marker.cardModel)marker.cardModel.id=id;
      else marker.singleCardAreaId=id;
      ids.set(old,id);
    }
    cardOwner(row,s=this.sheet) {
      return ['+','-'].includes(this.cell(row,2,s).v)?row:this.panelBounds(row,s)?.start;
    }
    setCardColumns(start,layout,header='follow') {
      const layouts=['original','both','planned','actual'];
      if(this.cardOwner(start)!==start||!layouts.includes(layout)||![...layouts,'follow','active'].includes(header))throw Error('Escolha a quantidade de colunas do card.');
      const s=this.sheet,marker=this.cell(start,2);
      if(layout==='original')delete marker.presentationColumns;
      else marker.presentationColumns=layout;
      if(header==='follow')delete marker.presentationHeaderColumns;
      else marker.presentationHeaderColumns=header;
      const headerLayout=header==='follow'?layout:header;
      const unmerge=mode=>['both','actual','active'].includes(mode);
      if(unmerge(layout)||unmerge(headerLayout))s.merges=(s.merges||[]).filter(text=>{
        const [[r,c],[end,right]]=range(text);
        const monthPair=r===end&&c>=5&&c<=38&&(c-5)%3===0&&right===c+1;
        return !monthPair||!unmerge(r===start?headerLayout:layout)||this.cardOwner(r,s)!==start;
      });
    }
    cardColumns(row,s=this.sheet) {
      if(this.balanceRole(row,s))return null;
      const owner=this.cardOwner(row,s);
      if(owner===undefined)return undefined;
      const marker=this.cell(owner,2,s);
      const layout=row===owner?(marker.presentationHeaderColumns||marker.presentationColumns):marker.presentationColumns;
      if(layout)return layout==='active'?(marker.cardModel?.view||'planned'):layout;
      if(s.entryLayoutPolicy?.plannedMonthlyColumns===1){
        const scopes=this.cardScopes(row,s),parent=scopes[scopes.length-1];
        if(parent!==undefined&&this.cardArea(row,parent,s)==='planned')return 'planned';
      }
      return layout;
    }
    formulaNames(s) {
      if(this.namedReferenceCache.has(s))return this.namedReferenceCache.get(s);
      const byName=new Map(),byRow=new Map();
      const rowName=r=>referenceName(this.cell(r,3,s).v);
      for(const address of Object.keys(s.cells)){
        if(!/^C\d+$/.test(address))continue;
        const row=Number(address.slice(1)),name=rowName(row);
        if(row<4||!name||(s.removedPanelRows||[]).includes(row))continue;
        const path=[name];
        for(let parent=this.panelBounds(row,s)?.start;parent!==undefined;parent=this.panelBounds(parent,s)?.start){
          const parentName=rowName(parent);
          if(parentName)path.unshift(parentName);
        }
        const qualified=path.join('.');
        byRow.set(row,{name,qualified});
        for(const label of new Set([name,qualified].map(referenceKey))){
          if(!byName.has(label))byName.set(label,[]);
          byName.get(label).push(row);
        }
      }
      const result={byName,byRow};
      this.namedReferenceCache.set(s,result);
      return result;
    }
    namedCell(row,column,s=this.sheet) {
      const month=months[Math.floor((column-5)/3)],period=monthColumns[(column-5)%3];
      if(!month||!period)return null;
      const {byName,byRow}=this.formulaNames(s),names=byRow.get(row);
      if(!names)return null;
      for(const name of [names.name,names.qualified]){
        if(byName.get(referenceKey(name))?.length===1)return [name,month.toLowerCase(),period].join('.');
      }
      return null;
    }
    automaticCardReference(row,column,s=this.sheet,qualified=false) {
      if(this.cardModel(row,s)?.type!=='dual')return null;
      const first=5+3*Math.floor((column-5)/3),name=this.namedCell(row,first,s);
      return name?(qualified?"'"+s.name.replace(/'/g,"''")+"'!":'')+name.replace(/\.previsto$/u,'.automatico'):null;
    }
    resolveNamedCell(token,s=this.sheet) {
      const match=namedReference.exec(token);
      if(!match)return null;
      const {name,month,period}=match.groups;
      const monthIndex=months.findIndex(label=>referenceKey(label)===referenceKey(month));
      if(monthIndex<0)throw Error('Mês desconhecido na referência '+token+'.');
      const rows=this.formulaNames(s).byName.get(referenceKey(name))||[];
      if(!rows.length)throw Error('Conta ou card não encontrado na referência '+token+'.');
      if(rows.length>1)throw Error('Nome de conta ou card ambíguo em '+token+'. Use o nome do card antes da conta ou diferencie os nomes.');
      const automatic=referenceKey(period)==='automatico';
      if(automatic&&this.cardModel(rows[0],s)?.type!=='dual')throw Error('A referência automática exige uma seção Previsto/Realizado.');
      return [rows[0],5+3*monthIndex+(automatic?0:monthColumns.indexOf(period.toLowerCase()))];
    }
    compileNamedFormula(source,s=this.sheet) {
      if(!source.includes('.'))return source;
      return source.replace(/"(?:[^"]|"")*"|(?:(?:'(?:[^']|'')+'|[A-Za-z_][\w ]*)!)?[\p{L}\p{N}_]+(?:\.[\p{L}\p{N}_]+)+|'(?:[^']|'')*'/gu,token=>{
        if(token.startsWith('"'))return token;
        const bang=token.lastIndexOf('!'),qualified=bang>=0,name=qualified?token.slice(bang+1):token;
        const sheetName=qualified?token.slice(0,bang).replace(/^'|'$/g,'').replace(/''/g,"'"):s.name;
        const sheet=qualified?this.data.sheets.find(value=>value.name.toLowerCase()===sheetName.toLowerCase()):s;
        if(!sheet)throw Error('Aba ausente: '+sheetName);
        const cell=this.resolveNamedCell(name,sheet);
        if(!cell)return token;
        const prefix=qualified?"'"+sheet.name.replace(/'/g,"''")+"'!":'',address='$'+col(cell[1])+'$'+cell[0];
        if(referenceKey(name.split('.').at(-1))==='automatico'){this.hasAutomaticReferences=true;return 'AUTOMATICO('+prefix+address+':'+address+')';}
        return prefix+address;
      });
    }
    displayNamedFormula(source,s=this.sheet) {
      source=source.split(/("(?:[^"]|"")*")/).map((part,i)=>i%2?part:part.replace(/\bAUTOMATICO\(\s*((?:'(?:[^']|'')+'|[A-Za-z_][\w ]*)!)?(\$?[A-Z]+\$?\d+)\s*:\s*\2\s*\)/gi,(token,prefix,address)=>{const name=prefix?.slice(0,-1).replace(/^'|'$/g,'').replace(/''/g,"'"),sheet=prefix?this.data.sheets.find(value=>value.name.toLowerCase()===name.toLowerCase()):s;return sheet?this.automaticCardReference(...coord(address),sheet,Boolean(prefix))||token:token;})).join('');
      if(!source.includes('$'))return source;
      return this.rewriteCellReferences(source,s.name,s.name,({sheet,a,b,qualified})=>{
        if(qualified||sheet!==s.name||b||!/^\$[A-Z]+\$\d+$/.test(a))return null;
        const name=this.namedCell(...coord(a),s);
        return name?{sheet,a:name}:null;
      });
    }
    cardScopes(row,s=this.sheet) {
      const key=s.name+'!'+row;if(this.areaScopeCache.has(key))return this.areaScopeCache.get(key);
      const scopes=this.structure(s).headers.filter(start=>this.cardModel(start,s)?.type==='dual'&&row>start&&row<this.panelRange(start,s).end);this.areaScopeCache.set(key,scopes);return scopes;
    }
    cardArea(row,start,s=this.sheet) { const model=this.cardModel(start,s),area=s.rows?.[row]?.cardAreas?.[model?.id]||'planned';return area==='both'?(model.view||'planned'):area; }
    areaContains(row,start,kind,s=this.sheet) { const area=s.rows?.[row]?.cardAreas?.[this.cardModel(start,s)?.id]||'planned';return area===kind||area==='both'; }
    rowAreaVisible(row,s=this.sheet) { return this.cardScopes(row,s).every(start=>this.cardArea(row,start,s)===(this.cardModel(start,s).view||'planned')); }
    cellArea(row,column,s=this.sheet) {
      if(this.balanceRole(row,s))return null;
      const scopes=this.cardScopes(row,s),start=scopes[scopes.length-1];
      if(start===undefined)return s.rows?.[row]?.entryLayout==='description-value'?s.rows[row].entryArea||null:null;
      if(s.rows?.[row]?.cardAreas?.[this.cardModel(start,s)?.id]==='both')return null;
      return this.cardArea(row,start,s);
    }
    cellEditable(row,column,s=this.sheet) {
      if(column<5||column>39||(column-5)%3===2)return true;
      if(this.cardModel(row,s)?.type==='dual')return false;
      return true;
    }
    mergedMonthMask(row,s=this.sheet) {
      this.mergeVisibilityCache??=new WeakMap();
      const source=s.merges,length=source?.length||0,old=this.mergeVisibilityCache.get(s);
      let index=old;
      if(!index||index.source!==source||index.length!==length){index={source,length,bounds:(source||[]).map(range),rows:new Map()};this.mergeVisibilityCache.set(s,index);}
      if(index.rows.has(row))return index.rows.get(row);
      let mask=0;
      for(const[a,b]of index.bounds)if(a[0]<=row&&b[0]>=row)for(let m=0;m<12;m++)if(a[1]<=6+3*m&&b[1]>=5+3*m)mask|=1<<m;
      index.rows.set(row,mask);return mask;
    }
    cellValueVisible(row,column,s=this.sheet,layout) {
      const first=column-(column-5)%3;
      if(column<5||column>39||column-first===2)return true;
      layout??=this.cardColumns(row,s);
      if(layout!=='planned'&&layout!=='actual')return true;
      if(column===first+(layout==='actual'?1:0)||s.cols?.[first]?.hidden||s.cols?.[first+1]?.hidden)return true;
      // An existing merge takes precedence over a one-column presentation.
      return Boolean(this.mergedMonthMask(row,s)&(1<<((first-5)/3)));
    }
    projectsFrom(row,column) { const area=this.cellArea(row,column);return area?area==='planned':(column-5)%3===0; }
    directCardRows(start,s=this.sheet) {
      const end=this.panelRange(start,s).end,rows=[];for(let r=start+1;r<end;r++){if((s.removedPanelRows||[]).includes(r)||this.balanceRole(r,s))continue;rows.push(r);if(['+','-'].includes(this.cell(r,2,s).v))r=this.panelRange(r,s).end-1;}return rows;
    }
    syncDualTotals() {
      for(const s of this.data.sheets||[])for(const[key,marker]of Object.entries(s.cells||{})){
        if(!/^B\d+$/.test(key)||marker.cardModel?.type!=='dual')continue;
        const start=Number(key.slice(1)),rows=this.directCardRows(start,s);
        for(let m=0;m<12;m++)for(let offset=0;offset<2;offset++){
          if((offset===0?marker.cardModel.preservePlanned:marker.cardModel.preserveActual)?.[m])continue;
          const c=5+3*m+offset,kind=offset?'actual':'planned',children=rows.filter(r=>!this.cell(r,2,s).excludeFromTotals&&this.areaContains(r,start,kind,s)),cell={...this.cell(start,c,s)};
          const terms=children.map(r=>s.rows?.[r]?.cardAreas?.[marker.cardModel.id]==='both'||this.cardModel(r,s)?.type==='dual'?ref(r,c):ref(r,5+3*m)+':'+ref(r,6+3*m));
          cell.f=terms.length?'SUM('+terms.join(',')+')':'0';delete cell.emptyRowFormula;s.cells[ref(start,c)]=cell;
        }
      }
    }
    initialCardAreas(start,rows,s=this.sheet) {
      const areas=new Map();
      for(const row of rows){
        const nested=this.cardOwner(row,s)===row;
        const end=nested?this.panelRange(row,s).end:row+1;
        const present=[false,false];
        for(let r=row;r<end;r++){
          const header=['+','-'].includes(this.cell(r,2,s).v);
          for(let m=0;m<12;m++)for(let offset=0;offset<2;offset++){
            if(present[offset])continue;
            const c=5+3*m+offset,cell=this.cell(r,c,s);
            const formulaOnItem=!header&&cell.f&&!/^[+-]?0+(?:\.0+)?$/.test(cell.f.trim());
            const value=cell.f?(header?this.value(r,c,s):0):cell.v;
            present[offset]=Boolean(cell.note||formulaOnItem||value!=null&&String(value).trim()!==''&&Number(value)!==0);
          }
        }
        const area=present[1]?(present[0]?'both':'actual'):'planned';
        for(let r=row;r<end;r++)areas.set(r,area);
      }
      return areas;
    }
    setCardType(start,type,options={}) {
      if(!['single','dual'].includes(type)||!['+','-'].includes(this.cell(start,2).v))throw Error('Selecione o cabeçalho de um card.');
      const s=this.sheet,before=clone(this.data),old=this.cardModel(start);if((old?.type||'single')===type)return;
      try{
        if(type==='single'){
          // Keep the formulas and the area assignments for a later conversion back.
          const marker=this.cell(start,2);
          marker.singleCardAreaId=old.id;
          delete marker.cardModel;this.reset();return;
        }
        // Preserve custom calculations instead of replacing them with a generic sum.
        const rows=this.directCardRows(start),totals=[],actualTotals=[],preservePlanned=[],preserveActual=[];for(let m=0;m<12;m++)for(let offset=0;offset<2;offset++){
          const c=5+3*m+offset,value=Number(this.value(start,c))||0,sum=rows.reduce((n,r)=>n+(Number(this.value(r,c))||0),0);
          const formula=this.cell(start,c).f,custom=formula&&formula.replace(/\bSUM(?=\s*\()/gi,'').replace(/\$?[A-Z]+\$?\d+(?::\$?[A-Z]+\$?\d+)?/gi,'r').replace(/[r0(),;+\s]/g,'');(offset?preserveActual:preservePlanned).push(Boolean(custom)||Math.abs(value-sum)>0.005);(offset?actualTotals:totals).push(value);
        }
        const marker=this.cell(start,2),previousId=marker.singleCardAreaId,id=previousId||cardId();
        const end=this.panelRange(start).end,ancestors=this.cardScopes(start).filter(parent=>s.panelEnds?.[parent]===end);
        if(options.plannedOnly){if(actualTotals.some(value=>Math.abs(value)>0.005)||Object.keys(s.cells).some(key=>{const[r,c]=coord(key);return r>start&&r<end&&c>=6&&c<=39&&(c-6)%3===0&&Math.abs(Number(this.value(r,c))||0)>0.005;}))throw Error('Já existem valores no Realizado; confira antes de iniciar uma área vazia.');preserveActual.fill(false);}
        const areas=options.plannedOnly?new Map():this.initialCardAreas(start,rows,s);
        if(previousId&&!options.plannedOnly)for(let r=start+1;r<end;r++){
          const previous=s.rows?.[r]?.cardAreas?.[id];
          if(previous)areas.set(r,previous);
        }
        const addActualRow=!previousId||!rows.some(r=>areas.get(r)==='actual');
        if(addActualRow){
          this.shiftSheetRows(end,1,s);
          for(const parent of ancestors)s.panelEnds[parent]++;
          s.panelEnds??={};s.panelEnds[start]=end+1;
        }
        s.rows??={};
        for(let r=start+1;r<end;r++){s.rows[r]??={};s.rows[r].cardAreas={...s.rows[r].cardAreas,[id]:areas.get(r)||'planned'};}
        if(addActualRow){
          this.setEmptyPanelRow(end,s,Math.max(start+1,end-1));s.rows[end]??={};s.rows[end].cardAreas={};
          for(const parent of this.cardScopes(start,s))s.rows[end].cardAreas[this.cardModel(parent,s).id]=this.cardArea(start,parent,s);
          s.rows[end].cardAreas[id]='actual';
        }
        delete marker.singleCardAreaId;
        marker.cardModel={id,type:'dual',view:'planned',preservePlanned,preserveActual};s.collapsed=[...new Set([...(s.collapsed||[]),start])];
        this.reset();for(let m=0;m<12;m++)if(Math.abs(Number(this.value(start,5+3*m))-totals[m])>0.005||Math.abs(Number(this.value(start,6+3*m))-actualTotals[m])>0.005)throw Error('A conversão alteraria os totais do card.');
      }catch(error){this.data=before;this.reset();throw error;}
    }
    openCard(start,area='planned') {
      const model=this.cardModel(start);if(model?.type==='dual'){if(!['planned','actual'].includes(area))throw Error('Escolha Previsto ou Realizado.');model.view=area;}
      this.sheet.collapsed=(this.sheet.collapsed||[]).filter(r=>r!==start);
    }
    assignInsertedArea(row,source) {
      const s=this.sheet;s.rows??={};s.rows[row]??={};s.rows[row].cardAreas={};
      for(const start of this.cardScopes(row))s.rows[row].cardAreas[this.cardModel(start).id]=source===undefined?(this.cardModel(start).view||'planned'):this.cardArea(source,start);
    }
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
    edit(r,c,value,note,style) { const old=this.cell(r,c),first=c>=5&&c<=39?c-(c-5)%3:c,paired=this.sheet.rows?.[r]?.entryLayout==='description-value',previousPair=paired?[this.cell(r,first),this.cell(r,first+1)]:null; const next={...old}; if(value!==undefined){if(typeof value==='string'&&value.startsWith('=')){next.f=this.compileNamedFormula(value.slice(1));next.v='';}else{delete next.f;next.v=value;}} if(note!==undefined)next.note=this.rewriteNoteFormulas(note,formula=>this.compileNamedFormula(formula));if(style)next.custom={...next.custom,...style};this.sheet.cells[ref(r,c)]=next;this.syncEntryDescription(r,c);if(c===3&&value!==undefined){if(String(value).trim())this.sheet.panelEmptyRows=(this.sheet.panelEmptyRows||[]).filter(row=>row!==r);else{const bounds=this.panelBounds(r);if(bounds&&this.panelAccountRows(bounds).length<=1)this.sheet.panelEmptyRows=[...new Set([...(this.sheet.panelEmptyRows||[]),r])];}}if(c<5||r<4||this.cardOwner(r)===r){this.reset();}else{this.invalidateCell(r,c,{value:old.v!==next.v||old.f!==next.f,style:JSON.stringify(old.custom)!==JSON.stringify(next.custom)});if(previousPair)for(let i=0;i<2;i++){const current=this.cell(r,first+i),previous=previousPair[i];if(current!==previous)this.invalidateCell(r,first+i,{value:current.v!==previous.v||current.f!==previous.f});}} }
    syncEntryDescription(row,column) {
      if(this.sheet.rows?.[row]?.entryLayout!=='description-value'||column<5||column>39||(column-5)%3===2)return;
      const first=column-(column-5)%3,left=this.cell(row,first),right=this.cell(row,first+1);
      const lines=String(right.note||'').split(/\r?\n/).filter(line=>line.trim());
      if(lines.length!==1||left.f)return;
      const item=this.parseNotes(lines[0])[0];
      if(!item)return;
      if(column===first){
        if(typeof left.v!=='string'||!left.v.trim())return;
        this.sheet.cells[ref(row,first+1)]={...right,note:this.noteLine({...item,description:left.v.trim()})};
      }else{
        this.sheet.cells[ref(row,first)]={...left,v:item.description};
      }
    }
    balanceRole(row,s=this.sheet) {
      const saved=s.rows?.[row]?.balanceRole;
      if(saved==='general'||saved==='monthly')return saved;
      if(row<4||['+','-'].includes(this.cell(row,2,s).v))return;
      const label=referenceKey(String(this.cell(row,3,s).v??'').replace(/\s/g,''));
      if(label==='balancogeral')return 'general';
      if(label==='balancodomes')return 'monthly';
    }
    balanceRows(s=this.sheet) {
      const rows={};
      for(const [row,style] of Object.entries(s.rows||{})){
        if(style.balanceRole==='general'||style.balanceRole==='monthly')rows[style.balanceRole]=Number(row);
      }
      for(const key of Object.keys(s.cells)){
        if(!/^C\d+$/.test(key))continue;
        const row=Number(key.slice(1)),role=this.balanceRole(row,s);
        if(role)rows[role]??=row;
      }
      return rows;
    }
    markBalanceRows(s) {
      s.rows??={};
      for(const [role,row] of Object.entries(this.balanceRows(s))){
        s.rows[row]??={};
        s.rows[row].balanceRole=role;
      }
    }
    previousMonthValue(r,c) {
      if(r<=3||c<5||c>39||(c-5)%3===2)throw Error('Selecione uma célula de previsto ou realizado.');
      let source=this.sheet,column=c-3;
      if(c<8){source=this.data.sheets.find(s=>s.name===String(Number(this.sheet.name)-1));column=c+33;if(!source)throw Error('Janeiro exige a aba do ano anterior para copiar dezembro. Informe um valor novo.');}
      const role=this.balanceRole(r),sourceRow=role?this.balanceRows(source)[role]??r:r;
      const value=this.value(sourceRow,column,source);
      if(typeof value!=='number'||!Number.isFinite(value))throw Error('A mesma linha no mês anterior não contém um valor numérico.');
      return value;
    }
    copyPreviousMonth(r,c) {this.edit(r,c,this.previousMonthValue(r,c));}
    futureMonthFormula(formula,delta) {
      // Named monthly references advance with the destination month. Other
      // A1 references retain normal relative/absolute spreadsheet behavior.
      const displayed=this.displayNamedFormula(formula),source=this.rewriteCellReferences(displayed,this.sheet.name,this.sheet.name,({sheet,a,b})=>{
        if(b||!/^\$[A-Z]+\$\d+$/.test(a))return null;
        const target=this.data.sheets.find(value=>value.name===sheet),name=target&&this.namedCell(...coord(a),target);
        return name?{sheet,a:name}:null;
      });
      const shifted=source.replace(/"(?:[^"]|"")*"|(?:(?:'(?:[^']|'')+'|[A-Za-z_][\w ]*)!)?[\p{L}\p{N}_]+(?:\.[\p{L}\p{N}_]+)+/gu,token=>{
        if(token.startsWith('"'))return token;
        const bang=token.lastIndexOf('!'),prefix=bang>=0?token.slice(0,bang+1):'',name=bang>=0?token.slice(bang+1):token,match=namedReference.exec(name);
        if(!match)return token;
        const month=months.findIndex(value=>referenceKey(value)===referenceKey(match.groups.month)),next=month+delta/3;
        if(next<0||next>=12)throw Error('Uma referência mensal da fórmula ultrapassaria o ano. Confira a fórmula antes de aplicar.');
        return prefix+match.groups.name+'.'+months[next].toLowerCase()+'.'+match.groups.period;
      });
      return this.copyCellFormula(shifted,this.sheet.name,0,delta);
    }
    futureNoteChanges(before,after) {
      const lines=text=>String(text||'').split(/\r?\n/).filter(raw=>raw.trim()).map(raw=>({raw,item:this.parseNotes(raw)[0]}));
      const canonical=line=>line.item?JSON.stringify({...line.item,...(line.item.formula?{formula:this.compileNamedFormula(line.item.formula)}:{})}):line.raw;
      const old=lines(before),next=lines(after),changes=[];
      for(let i=old.length-1;i>=0;i--){const at=next.findIndex(line=>canonical(line)===canonical(old[i]));if(at>=0){old.splice(i,1);next.splice(at,1);}}
      const name=line=>line.item?referenceKey(line.item.description.trim().replace(/\s+/g,' ')):null;
      for(let i=old.length-1;i>=0;i--){const key=name(old[i]);if(key===null)continue;const matches=next.map((line,index)=>name(line)===key?index:-1).filter(index=>index>=0);if(matches.length>1)throw Error('Há descrições duplicadas nas anotações alteradas. Aplique cada alteração separadamente.');if(matches.length===1)changes.push({before:old.splice(i,1)[0],after:next.splice(matches[0],1)[0]});}
      if(old.length===1&&next.length===1&&Boolean(old[0].item)===Boolean(next[0].item))changes.push({before:old.pop(),after:next.pop()});
      if(old.length&&next.length)throw Error('Não foi possível identificar quais anotações foram renomeadas. Aplique essas alterações separadamente.');
      return [...changes,...old.map(before=>({before,after:null})),...next.map(after=>({before:null,after}))];
    }
    noteValueOverride(row,column) {
      const cell=this.cell(row,column),items=this.parseNotes(cell.note||'').filter(Boolean),generated=this.noteItemsFormula(items);
      if(!String(cell.note||'').trim())return undefined;
      if(cell.f)return generated&&this.compileNamedFormula(generated)===cell.f?undefined:'='+cell.f;
      if(cell.v===undefined||cell.v==='')return undefined;
      const total=generated?this.formula(generated):items.reduce((sum,item)=>sum+item.amount,0)/100;
      return typeof cell.v==='number'&&Number.isFinite(total)&&Math.round(cell.v*100)===Math.round(total*100)?undefined:String(cell.v);
    }
    prepareFutureMonthChanges(row,column,baseline,operation) {
      if(!Number.isInteger(column)||column<5||column>39||(column-5)%3===2||row<4||!this.cellEditable(row,column))throw Error('Selecione um valor ou uma anotação mensal que possa ser editada.');
      const sourceMonth=Math.floor((column-5)/3);
      if(sourceMonth===11)throw Error('Dezembro não tem próximos meses nesta aba.');
      const scratch=new Book(clone(this.data),{now:this.now}),originalSource=clone(this.cell(row,column));
      const applySource=()=>{
        if(operation.kind==='annotated')scratch.applyAnnotatedValue(row,column,operation.note,operation.value||undefined);
        else if(operation.kind==='edit')scratch.edit(row,column,operation.writeValue?operation.value:undefined,operation.note);
        if(operation.format&&Object.keys(operation.format).length)scratch.formatRange(row,column,row,column,operation.format);
      };
      applySource();scratch.value(row,column);
      const source=clone(scratch.cell(row,column)),simple=note=>{const lines=String(note||'').split(/\r?\n/).filter(line=>line.trim());return !lines.length||lines.length===1&&scratch.parseNotes(lines[0])[0]?.description==='Valor da célula';};
      const simpleMode=simple(baseline.note)&&simple(source.note),valueMode=Boolean(operation.propagateValue)||simpleMode,changes=simpleMode?[]:scratch.futureNoteChanges(baseline.note,source.note);
      if(!valueMode&&!changes.length)throw Error('Não há alteração de valor ou anotação para aplicar aos próximos meses.');
      const entries=[],expected=[],reports=[],same=(a,b)=>JSON.stringify(a)===JSON.stringify(b),year=Number(this.sheet.name.match(/\d{4}/)?.[0]||this.now().getFullYear());
      if(!same(originalSource,source))entries.push({column,before:originalSource,after:source});
      for(let target=column+3;target<=39;target+=3){
        if(!scratch.cellEditable(row,target))throw Error('Há uma célula protegida nos próximos meses. Nenhuma alteração foi aplicada.');
        const month=Math.floor((target-5)/3),before=clone(this.cell(row,target)),counts={updated:0,inserted:0,removed:0,skipped:0,manualValuePreserved:false};
        expected.push({column:target,before});
        let beforeValue;try{beforeValue=this.value(row,target);}catch(_){beforeValue='#ERRO';}
        if(changes.length){
          const override=scratch.noteValueOverride(row,target),lines=String(before.note||'').split(/\r?\n/),touched=new Set();
          const key=line=>line?.item?referenceKey(line.item.description.trim().replace(/\s+/g,' ')):line?.raw.trim();
          for(const change of changes){
            const schedule=change.after?.item||change.before?.item;
            if(schedule?.total>1&&schedule.installment+month-sourceMonth>schedule.total){counts.skipped++;continue;}
            const candidates=[];
            for(let index=0;index<lines.length;index++){if(lines[index]===null||!lines[index].trim())continue;const line={raw:lines[index],item:scratch.parseNotes(lines[index])[0]};if(Boolean(line.item)!==Boolean(change.before?.item||change.after?.item))continue;if([key(change.before),key(change.after)].filter(value=>value!==undefined).includes(key(line)))candidates.push(index);}
            if(candidates.length>1)throw Error('Mais de uma anotação com a descrição "'+(change.before?.item?.description||change.after?.item?.description||change.before?.raw||change.after.raw)+'" em '+months[month]+'. Nenhuma alteração foi aplicada.');
            const at=candidates[0];if(at!==undefined&&touched.has(at))throw Error('Duas alterações apontam para a mesma anotação em '+months[month]+'. Confira as descrições.');
            if(!change.after){if(at!==undefined){lines[at]=null;touched.add(at);counts.removed++;}continue;}
            if(!change.after.item){if(at===undefined){lines.push(change.after.raw);counts.inserted++;}else{lines[at]=change.after.raw;touched.add(at);counts.updated++;}continue;}
            const old=change.before?.item,next=change.after.item,existing=at===undefined?null:scratch.parseNotes(lines[at])[0],item=existing?{...existing}:{...next};
            if(!existing){
              if(next.total>1){item.installment=next.installment+month-sourceMonth;if(item.installment>item.total){counts.skipped++;continue;}}
              item.month=month+1;item.day=Math.min(next.day,new Date(year,month+1,0).getDate());
              if(item.formula)item.formula=scratch.futureMonthFormula(item.formula,target-column);
            }else{
              const expression=value=>value?.formula?'='+scratch.compileNamedFormula(value.formula):value?.amount;
              if(!old||expression(old)!==expression(next)){if(next.formula){item.formula=scratch.futureMonthFormula(next.formula,target-column);delete item.amount;}else{item.amount=next.amount;delete item.formula;}}
              for(const field of ['description','day','total','bank','type','id'])if(!old||old[field]!==next[field])item[field]=next[field];
              if(!old||old.installment!==next.installment)item.installment=next.total>1?next.installment+month-sourceMonth:1;
              if(item.installment>item.total){counts.skipped++;continue;}
              item.day=Math.min(item.day,new Date(year,month+1,0).getDate());
            }
            const raw=scratch.noteLine(item);
            if(at===undefined){lines.push(raw);counts.inserted++;}else{if(raw!==lines[at])counts.updated++;lines[at]=raw;touched.add(at);}
          }
          if(counts.updated||counts.inserted||counts.removed){scratch.applyAnnotatedValue(row,target,lines.filter(line=>line!==null).join('\n'),override);counts.manualValuePreserved=override!==undefined;}
        }
        if(valueMode){const value=source.f?'='+scratch.futureMonthFormula(operation.rawFormula||source.f,target-column):source.v??'';scratch.edit(row,target,value);counts.manualValuePreserved=false;}
        const after=clone(scratch.cell(row,target)),afterValue=scratch.value(row,target),changed=!same(before,after);
        if(typeof afterValue==='number'&&!Number.isFinite(afterValue))throw Error('A fórmula resultaria em um valor inválido em '+months[month]+'.');
        if(changed)entries.push({column:target,before,after});
        reports.push({month,column:target,beforeValue,afterValue,changed,...counts});
      }
      scratch.value(row,column);
      for(const report of reports){report.afterValue=scratch.value(row,report.column);if(typeof report.afterValue==='number'&&!Number.isFinite(report.afterValue))throw Error('A fórmula resultaria em um valor inválido em '+months[report.month]+'.');}
      const now=this.now(),plan={row,column,sheet:this.sheet.name,period:now.getFullYear()*12+now.getMonth(),area:this.cellArea(row,column)||((column-5)%3===0?'planned':'actual'),valueMode,entries,expected,reports,sourceExpected:originalSource,sourceAfter:source};
      this.futureMonthPlans??=new WeakMap();this.futureMonthPlans.set(plan,this.data);return plan;
    }
    applyFutureMonthChanges(plan) {
      const now=this.now();if(now.getFullYear()*12+now.getMonth()!==plan.period)throw Error('O mês mudou depois da prévia. Confira os valores novamente antes de aplicar.');
      if(this.futureMonthPlans?.get(plan)!==this.data||plan.sheet!==this.sheet.name||JSON.stringify(this.cell(plan.row,plan.column))!==JSON.stringify(plan.sourceExpected))throw Error('A planilha mudou. Abra uma nova prévia antes de aplicar.');
      for(const entry of plan.expected)if(JSON.stringify(this.cell(plan.row,entry.column))!==JSON.stringify(entry.before))throw Error('Um dos meses mudou depois da prévia. Nenhuma alteração foi aplicada.');
      const before=clone(this.data);
      try{for(const entry of plan.entries)this.sheet.cells[ref(plan.row,entry.column)]=clone(entry.after);this.reset();for(const entry of plan.entries)this.value(plan.row,entry.column);}
      catch(error){this.data=before;this.reset();throw error;}
      this.futureMonthPlans.delete(plan);return plan.reports.filter(report=>report.changed).length;
    }
    linkYearBalances() {
      for(const sheet of this.data.sheets){
        if(!/^\d{4}$/.test(sheet.name))continue;
        const {general=4,monthly=5}=this.balanceRows(sheet);
        if(monthly===general)continue;
        if(sheet.planningPolicy?.carryOpeningBalance===false){
          for(const c of [5,6]){
            const key=ref(general,c);
            sheet.cells[key]={...(sheet.cells[key]||{s:0}),v:'',f:ref(monthly,c)};
          }
          delete sheet.openingBalanceSource;
          continue;
        }
        const previous=this.data.sheets.find(s=>s.name===String(Number(sheet.name)-1));
        if(!previous)continue;
        const {general:previousGeneral=4}=this.balanceRows(previous);
        for(const c of sheet.planningPolicy?.plannedOnly?[5]:[5,6]){
          const key=ref(general,c);
          sheet.cells[key]={...(sheet.cells[key]||{s:0,v:''}),f:`${ref(monthly,c)}+'${previous.name}'!${ref(previousGeneral,c+33)}`};
        }
        sheet.openingBalanceSource=previous.name;
      }this.reset();
    }
    clearRange(r1,c1,r2,c2) {
      let count=0;
      for(let r=Math.min(r1,r2);r<=Math.max(r1,r2);r++){if(r<4||this.balanceRole(r)||['+','-'].includes(this.cell(r,2).v))continue;for(let c=Math.min(c1,c2);c<=Math.max(c1,c2);c++){if(c<5||c>39||(c-5)%3===2||!this.rowAreaVisible(r)||!this.cellEditable(r,c)||!this.cellValueVisible(r,c))continue;this.edit(r,c,'','');count++;}}
      return count;
    }
    selectionStats(r1,c1,r2,c2,columns=null,visibleRows=null) {
      const visible=visibleRows??new Set(this.visibleRows());let sum=0,correction=0,count=0,errors=0;
      for(let r=Math.min(r1,r2);r<=Math.max(r1,r2);r++)if(visible.has(r)){const layout=this.cardColumns(r)||'';for(let c=Math.min(c1,c2);c<=Math.max(c1,c2);c++){
        if(columns&&!columns.includes(c)||this.sheet.cols?.[c]?.hidden||!this.cellValueVisible(r,c,this.sheet,layout))continue;
        try{const value=this.value(r,c);if(typeof value==='number'&&Number.isFinite(value)){const delta=value-correction,next=sum+delta;correction=(next-sum)-delta;sum=next;count++;}}catch(_){errors++;}
      }}return {sum,count,errors};
    }
    mergeInfo(r1,c1,r2,c2) {
      const top=Math.min(r1,r2),bottom=Math.max(r1,r2),left=Math.min(c1,c2),right=Math.max(c1,c2),visible=new Set(this.visibleRows());let discard=0;
      if(top<4||left<3||right>39||(bottom-top+1)*(right-left+1)>20000)throw Error('Selecione um intervalo de dados com até 20.000 células.');
      const owner=this.panelBounds(top)?.start;
      for(let r=top;r<=bottom;r++){if(!visible.has(r)||this.panelBounds(r)?.start!==owner||['+','-'].includes(this.cell(r,2).v))throw Error('Não é possível mesclar cabeçalhos nem atravessar cards ou áreas ocultas.');
        for(let c=left;c<=right;c++){const cell=this.cell(r,c);if((r!==top||c!==left)&&(cell.f||cell.note||cell.v!==''&&cell.v!=null&&cell.v!==0))discard++;}}
      for(const text of this.sheet.merges||[]){const[a,b]=range(text),intersects=a[0]<=bottom&&b[0]>=top&&a[1]<=right&&b[1]>=left;if(intersects&&!(a[0]>=top&&b[0]<=bottom&&a[1]>=left&&b[1]<=right))throw Error('Desmescle a mesclagem existente antes de selecionar um trecho parcial.');}
      return {top,bottom,left,right,discard,address:ref(top,left)+':'+ref(bottom,right)};
    }
    mergeCells(r1,c1,r2,c2,allowDiscard=false) {
      const info=this.mergeInfo(r1,c1,r2,c2),{top,bottom,left,right}=info;if(top===bottom&&left===right)return info;
      if(info.discard&&!allowDiscard)throw Error('Mesclar mantém apenas o conteúdo da primeira célula. Confirme a exclusão dos demais conteúdos.');
      this.sheet.merges=(this.sheet.merges||[]).filter(text=>{const[a,b]=range(text);return !(a[0]>=top&&b[0]<=bottom&&a[1]>=left&&b[1]<=right);});this.sheet.merges.push(info.address);
      for(let r=top;r<=bottom;r++)for(let c=left;c<=right;c++)if(r!==top||c!==left){const next={...this.cell(r,c),v:''};delete next.f;delete next.note;this.sheet.cells[ref(r,c)]=next;}
      this.reset();return info;
    }
    unmergeCells(r1,c1,r2,c2) {
      const top=Math.min(r1,r2),bottom=Math.max(r1,r2),left=Math.min(c1,c2),right=Math.max(c1,c2),before=(this.sheet.merges||[]).length;
      this.sheet.merges=(this.sheet.merges||[]).filter(text=>{const[a,b]=range(text);return !(a[0]<=bottom&&b[0]>=top&&a[1]<=right&&b[1]>=left);});this.reset();return before-this.sheet.merges.length;
    }
    rewriteCellReferences(formula,owner,finalOwner,transform) {
      return String(formula).split(/("(?:[^"]|"")*")/).map((part,i)=>i%2?part:part.replace(/((?:'(?:[^']|'')+'|[A-Za-z_][\w ]*)!)?(\$?[A-Z]{1,3}\$?\d+)(?::(\$?[A-Z]{1,3}\$?\d+))?/g,(token,prefix='',a,b,offset,whole)=>{
        if(whole[offset+token.length]==='(')return token;
        const sheet=prefix?prefix.slice(0,-1).replace(/^'|'$/g,'').replace(/''/g,"'"):owner;
        const next=transform({sheet,a,b,qualified:Boolean(prefix)});if(!next)return token;
        const targetPrefix=next.sheet===finalOwner&&!prefix?'':next.sheet===sheet&&prefix?prefix:"'"+next.sheet.replace(/'/g,"''")+"'!";
        return targetPrefix+next.a+(next.b?':'+next.b:'');
      })).join('');
    }
    copyCellFormula(formula,owner,rowDelta,colDelta) {
      const shift=text=>{const[r,c]=coord(text),absoluteCol=text.startsWith('$'),absoluteRow=/\$\d+$/.test(text),row=r+(absoluteRow?0:rowDelta),column=c+(absoluteCol?0:colDelta);if(row<1||row>1048576||column<1||column>16384)throw Error('A cópia criaria uma referência fora da planilha.');return(absoluteCol?'$':'')+col(column)+(absoluteRow?'$':'')+row;};
      return this.rewriteCellReferences(formula,owner,owner,({sheet,a,b})=>({sheet,a:shift(a),...(b?{b:shift(b)}:{})}));
    }
    cellClipboardFingerprint(block) {
      const s=this.data.sheets.find(s=>s.name===block.sheet);if(!s)throw Error('A aba de origem não existe mais.');
      return JSON.stringify([block.entries.map(entry=>[entry.r,entry.c,this.cell(entry.r,entry.c,s)]),s.dimension,s.panelParents,s.panelEnds,s.rows,s.merges]);
    }
    cellBlock(r1,c1,r2,c2,cut=false) {
      const s=this.sheet,visible=new Set(this.visibleRows()),rows=[],cols=[];
      if(r1===r2&&c1===c2)for(const text of s.merges||[]){const[a,b]=range(text);if(a[0]===r1&&a[1]===c1){r2=b[0];c2=b[1];break;}}
      for(let r=Math.min(r1,r2);r<=Math.max(r1,r2);r++)if(visible.has(r))rows.push(r);
      for(let c=Math.min(c1,c2);c<=Math.max(c1,c2);c++)if(!s.cols?.[c]?.hidden)cols.push(c);
      if(!rows.length||!cols.length||rows.length*cols.length>20000)throw Error('Selecione até 20.000 células visíveis.');
      const entries=[],text=rows.map(()=>cols.map(()=>'')),merges=[],sourceMerges=[];
      for(const value of s.merges||[]){const[a,b]=range(value);if(a[0]>rows[rows.length-1]||b[0]<rows[0]||a[1]>cols[cols.length-1]||b[1]<cols[0])continue;
        if(a[0]<rows[0]||b[0]>rows[rows.length-1]||a[1]<cols[0]||b[1]>cols[cols.length-1]||b[0]-a[0]!==rows.indexOf(b[0])-rows.indexOf(a[0])||b[1]-a[1]!==cols.indexOf(b[1])-cols.indexOf(a[1]))throw Error('Selecione a mesclagem inteira para copiar ou recortar.');
        merges.push({top:rows.indexOf(a[0]),bottom:rows.indexOf(b[0]),left:cols.indexOf(a[1]),right:cols.indexOf(b[1])});sourceMerges.push(value);
      }
      rows.forEach((r,i)=>cols.forEach((c,j)=>{
        if(c<3||c===4||c>=5&&c<=39&&(c-5)%3===2||!this.cellValueVisible(r,c))return;
        if(cut&&(r<4||this.balanceRole(r)||['+','-'].includes(this.cell(r,2).v)))throw Error('Subtotais e cabeçalhos podem ser copiados, mas não recortados como células.');
        const cell=clone(this.cell(r,c));entries.push({row:i,column:j,r,c,cell});const value=this.value(r,c);text[i][j]=String(value??'');
      }));
      if(!entries.length)throw Error('A seleção não contém células disponíveis para copiar.');
      const quote=value=>/[\t\r\n"]/.test(value)?'"'+value.replace(/"/g,'""')+'"':value;
      const block={id:cardId(),sheet:s.name,height:rows.length,width:cols.length,entries,merges,sourceMerges,text:text.map(row=>row.map(quote).join('\t')).join('\r\n')};block.fingerprint=this.cellClipboardFingerprint(block);return block;
    }
    parseCellText(text) {
      const rows=[];let row=[],value='',quoted=false;const input=String(text).replace(/\r\n/g,'\n').replace(/\r/g,'\n');
      if(input.length>2000000)throw Error('Conteúdo grande demais para colar.');
      for(let i=0;i<input.length;i++){const ch=input[i];if(ch==='"'&&(quoted||value==='')){if(quoted&&input[i+1]==='"'){value+='"';i++;}else quoted=!quoted;}else if(!quoted&&(ch==='\t'||ch==='\n')){row.push(value);value='';if(ch==='\n'){rows.push(row);row=[];}}else value+=ch;}
      if(quoted)throw Error('O texto copiado contém aspas sem fechamento.');if(value||row.length||!rows.length){row.push(value);rows.push(row);}
      const width=Math.max(...rows.map(row=>row.length));if(rows.length*width>20000)throw Error('Cole até 20.000 células por vez.');
      const entries=[];rows.forEach((row,r)=>{for(let c=0;c<width;c++){const text=row[c]||'';let cell={v:text};if(text.startsWith('='))cell={v:'',f:text.slice(1)};else if(text.trim()){try{cell={v:money(text)/100};}catch(_){}}
        entries.push({row:r,column:c,r:0,c:0,cell});}});return {sheet:null,height:rows.length,width,entries,external:true,text:String(text)};
    }
    pasteCells(block,row,column,cut=false) {
      const before=clone(this.data);try{
        const dest=this.sheet;if(!Number.isInteger(row)||!Number.isInteger(column)||row<4||column<3||row+block.height>10001||column+block.width>257)throw Error('Destino inválido ou intervalo grande demais.');
        if(cut&&this.cellClipboardFingerprint(block)!==block.fingerprint)throw Error('A origem mudou depois do recorte. Recorte novamente; nada foi apagado.');
        const placements=block.entries.map(entry=>({...entry,toRow:row+entry.row,toCol:column+entry.column})).filter(entry=>!(block.external&&entry.cell.v===''&&!entry.cell.f&&(entry.toCol===4||entry.toCol>=5&&entry.toCol<=39&&(entry.toCol-5)%3===2)));
        for(const entry of placements){const r=entry.toRow,c=entry.toCol;
          if(c<3||c===4||c>=5&&c<=39&&(c-5)%3===2||this.balanceRole(r)||['+','-'].includes(this.cell(r,2).v)||dest.cols?.[c]?.hidden||!this.rowAreaVisible(r)||!this.cellEditable(r,c)||(dest.removedPanelRows||[]).includes(r))throw Error('O destino contém cabeçalho, separador ou células de outra área. Escolha um intervalo de dados disponível.');
          if(!this.cellValueVisible(r,c))throw Error('A colagem alcança uma coluna oculta neste card. Abra as duas colunas em Tipo do card.');
          for(const text of dest.merges||[]){const[a,b]=range(text);if(r>=a[0]&&r<=b[0]&&c>=a[1]&&c<=b[1]&&(a[0]!==r||a[1]!==c)&&!(a[0]>=row&&b[0]<row+block.height&&a[1]>=column&&b[1]<column+block.width))throw Error('O destino atravessa uma célula mesclada.');}
          if(block.external&&!this.cellArea(r,c)&&c>=5&&c<=39&&typeof entry.cell.v==='string'&&entry.cell.v!==''&&!entry.cell.f)throw Error('Uma célula de valor recebeu texto. Confira o intervalo e as quantias.');
        }
        const moved=new Map(placements.map(entry=>[ref(entry.r,entry.c),[entry.toRow,entry.toCol]]));
        const moveFormula=(formula,owner,finalOwner)=>this.rewriteCellReferences(formula,owner,finalOwner,({sheet,a,b})=>{
          const relocate=text=>{const[r,c]=coord(text),to=sheet===block.sheet?moved.get(ref(r,c)):null;return to?{sheet:dest.name,text:(text.startsWith('$')?'$':'')+col(to[1])+(/\$\d+$/.test(text)?'$':'')+to[0]}:{sheet,text};};
          const first=relocate(a),last=b?relocate(b):null;
          if(b){const[x,y]=range(a+':'+b),count=(y[0]-x[0]+1)*(y[1]-x[1]+1);let included=0;if(sheet===block.sheet)for(const key of moved.keys()){const[r,c]=coord(key);if(r>=x[0]&&r<=y[0]&&c>=x[1]&&c<=y[1])included++;}if(included!==count)return {sheet,a,b};}
          return {sheet:first.sheet,a:first.text,...(last?{b:last.text}:{})};
        });
        const rewriteNotes=(note,rewrite)=>this.rewriteNoteFormulas(note,rewrite);
        const changed=[];
        if(cut){for(const s of this.data.sheets)for(const[key,cell]of Object.entries(s.cells)){if(cell.f){const next=moveFormula(cell.f,s.name,s.name);if(next!==cell.f){cell.f=next;changed.push([s,key]);}}if(cell.note)cell.note=rewriteNotes(cell.note,f=>moveFormula(f,s.name,s.name));}
          const source=this.data.sheets.find(s=>s.name===block.sheet);source.merges=(source.merges||[]).filter(text=>!(block.sourceMerges||[]).includes(text));for(const entry of block.entries){const cell={...this.cell(entry.r,entry.c,source),v:''};delete cell.f;delete cell.note;source.cells[ref(entry.r,entry.c)]=cell;}
        }
        for(const entry of placements){const cell=clone(entry.cell),rewrite=f=>cut?moveFormula(f,block.sheet,dest.name):block.external?this.compileNamedFormula(f,dest):this.copyCellFormula(f,block.sheet,entry.toRow-entry.r,entry.toCol-entry.c);
          if(cell.f)cell.f=rewrite(cell.f);if(cell.note)cell.note=rewriteNotes(cell.note,rewrite);
          if(block.external){const old=this.cell(entry.toRow,entry.toCol);cell.s=old.s||0;if(old.custom)cell.custom=clone(old.custom);}
          dest.cells[ref(entry.toRow,entry.toCol)]=cell;changed.push([dest,ref(entry.toRow,entry.toCol)]);
        }
        dest.merges=(dest.merges||[]).filter(text=>{const[a,b]=range(text);return !(a[0]>=row&&b[0]<row+block.height&&a[1]>=column&&b[1]<column+block.width);});for(const merged of block.merges||[])dest.merges.push(ref(row+merged.top,column+merged.left)+':'+ref(row+merged.bottom,column+merged.right));
        const end=range(dest.dimension)[1];dest.dimension=ref(1,1)+':'+ref(Math.max(end[0],row+block.height-1),Math.max(end[1],column+block.width-1));this.reset();
        for(const[s,key]of changed)if(s.cells[key]?.f){const[r,c]=coord(key),value=this.value(r,c,s);if(typeof value==='number'&&!Number.isFinite(value))throw Error('A fórmula colada deve retornar um valor finito.');}
        return {row,column,height:block.height,width:block.width,count:placements.length};
      }catch(error){this.data=before;this.reset();throw error;}
    }
    value(r,c,s=this.sheet) {
      if(this.hasAutomaticReferences&&!this.reactive.active)this.refreshReferencePeriod();
      const key=this.cellStateKey(r,c,s);
      return this.reactive.read('value:'+key,()=>{const cell=this.cell(r,c,s),value=cell.f?this.formula(cell.f,s):cell.v??'';this.cache.set(key,value);return value;});
    }
    formula(source,s=this.sheet) {
      source=this.compileNamedFormula(source,s);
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
          const f=t.toUpperCase();
          if(f==='AUTOMATICO'){
            const cells=args[0];if(args.length!==1||!Array.isArray(cells)||cells.length!==1)throw Error('AUTOMATICO exige a referência a um único total de seção.');
            const target=cells[0];if(this.cardModel(target.r,target.s)?.type!=='dual'||target.c<5||target.c>39||(target.c-5)%3===2)throw Error('AUTOMATICO exige o total mensal de uma seção Previsto/Realizado.');
            this.hasAutomaticReferences=true;this.refreshReferencePeriod();this.reactive.read('calendar:period',()=>this.referencePeriod);
            return this.cardEffectiveValue(target.r,target.c,target.s,this.referenceDate);
          }
          if(f==='SUM')return args.flatMap(flatten).reduce((n,v)=>n+(Number(v)||0),0);
          if(f==='ROWSET'){const rows=args.flatMap(v=>Array.isArray(v)?v:[{v}]);rows.rowSet=true;return rows;}
          if(f==='SUMIF'){const test=args[0],criterion=args[1],sum=args[2]||test;if(!Array.isArray(test)||!Array.isArray(sum))throw Error('SUMIF exige intervalos');
            if(test.rowSet||sum.rowSet){const testWidth=new Set(test.map(x=>x.c)).size||1,sumWidth=new Set(sum.map(x=>x.c)).size||1;return test.reduce((n,item,i)=>n+(this.matches(item.v,criterion)?Number(sum[Math.floor(i/testWidth)*sumWidth+i%testWidth]?.v)||0:0),0);}
            // Excel redimensiona sum_range ao tamanho de range, mesmo se ele tiver duas colunas.
            const first=sum[0],base=test[0];return test.reduce((n,item)=>n+(this.matches(item.v,criterion)?Number(this.value(first.r+item.r-base.r,first.c+item.c-base.c,first.s))||0:0),0);}
          if(f==='ABS')return Math.abs(scalar(args[0]));if(f==='ROUND')return Number(scalar(args[0]).toFixed(scalar(args[1])));
          if(f==='MIN'||f==='MAX'){const values=args.flatMap(flatten).map(Number);return values.length?(f==='MIN'?Math.min(...values):Math.max(...values)):0;}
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
      const key=ref(r,c);return this.reactive.read('style:'+this.cellStateKey(r,c),()=>{
      const s=this.sheet,cell=this.cell(r,c),base={...(this.data.styles[cell.s||0]||{})};
      if(!this.ruleIndex){this.ruleIndex=new Map();for(const rule of [...(s.cf||[])].sort((a,b)=>b.priority-a.priority)){for(const text of rule.ranges.split(/\s+/)){const[a,b]=range(text);for(let rr=a[0];rr<=b[0];rr++)for(let cc=a[1];cc<=b[1];cc++){const key=ref(rr,cc),list=this.ruleIndex.get(key)||[];if(!list.includes(rule))list.push(rule);this.ruleIndex.set(key,list);}}}}
      const rules=this.ruleIndex.get(key)||[];
      for(const rule of rules){let applies=false;
          try{if(rule.type==='cellIs'){const n=Number(this.value(r,c)),v=Number(rule.formula[0]);applies=rule.operator==='lessThan'?n<v:rule.operator==='greaterThan'?n>v:rule.operator==='equal'?n===v:false;}
          else if(rule.type==='expression'){const origin=range(rule.ranges.split(/\s+/)[0])[0];const formula=rule.formula[0].replace(/(\$?)([A-Z]+)(\$?)(\d+)/g,(_,ac,cc,ar,rr)=>ref(ar?Number(rr):Number(rr)+r-origin[0],ac?coord(cc+'1')[1]:coord(cc+'1')[1]+c-origin[1]));applies=Boolean(this.formula(formula));}}catch(_){/* Preserve invalid legacy #REF rules without applying them. */}
        if(applies)for(const[k,v]of Object.entries(rule.style))if(v!==null)base[k]=v;
      }
      const result={...base,...cell.custom};this.styleCache.set(key,result);return result;
      },(a,b)=>JSON.stringify(a)===JSON.stringify(b));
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
    toggle(row) {const a=new Set(this.sheet.collapsed||[]);if(a.has(row)){a.delete(row);const model=this.cardModel(row);if(model?.type==='dual')model.view='planned';}else a.add(row);this.sheet.collapsed=[...a];}
    visibleRows() {
      const s=this.sheet,limit=this.structure(s).limit;const out=[];let inPanel=false;const hidden=[];
      const removed=new Set(s.removedPanelRows||[]);
      for(let r=1;r<=limit;r++){if(removed.has(r))continue;while(hidden.length&&r>=hidden[hidden.length-1])hidden.pop();const marker=this.cell(r,2).v;if(marker==='+'||marker==='-'){inPanel=true;if(!hidden.length&&this.rowAreaVisible(r,s))out.push(r);if((s.collapsed||[]).includes(r))hidden.push(this.panelRange(r,s).end);}else if(!hidden.length&&this.rowAreaVisible(r,s)&&(inPanel||!s.rows?.[r]?.hidden))out.push(r);}return out;
    }
    panelLevel(row,s=this.sheet) {let level=0,seen=new Set([row]);while(s.panelParents?.[row]){row=Number(s.panelParents[row]);if(seen.has(row))throw Error('Estrutura de cards circular.');seen.add(row);level++;}return level;}
    panelRange(start,s=this.sheet) {
      const structure=this.structure(s),end=structure.ends.get(start)||structure.limit+1;
      return {start,end:Math.min(end,Number(s.panelEnds?.[start])||end)};
    }
    panelBounds(row,s=this.sheet) {
      const starts=this.structure(s).headers;
      const start=starts.filter(start=>start<row&&row<this.panelRange(start,s).end).pop();return start===undefined?null:this.panelRange(start,s);
    }
    rowBlock(first,last=first,{allowExpandedCard=false}={}) {
      const s=this.sheet,limit=Math.max(range(s.dimension)[1][0],...Object.keys(s.cells).map(k=>coord(k)[0]));
      if(!Number.isInteger(first)||!Number.isInteger(last)||first<4||last<first||last>limit)throw Error('Selecione as linhas de dados que deseja mover.');
      if(first===last&&['+','-'].includes(this.cell(first,2).v)){
        if(!allowExpandedCard&&!(s.collapsed||[]).includes(first))throw Error('Recolha o card para recortar ou copiar o card inteiro.');last=this.panelRange(first).end-1;
      }
      for(const[k,cell]of Object.entries(s.cells)){const r=coord(k)[0];if(/^B\d+$/.test(k)&&['+','-'].includes(cell.v)&&r>=first&&r<=last&&this.panelRange(r).end-1>last)throw Error('A seleção corta um card. Recolha-o e selecione seu número de linha.');}
      for(const text of s.merges||[]){const[a,b]=range(text);if(a[0]<=last&&b[0]>=first&&(a[0]<first||b[0]>last))throw Error('A seleção corta uma mesclagem. Selecione todas as suas linhas.');}
      return {sheet:s.name,first,last,signature:JSON.stringify(s),kind:['+','-'].includes(this.cell(first,2).v)?'card':'rows'};
    }
    rowNeighbors(row,visibleRows) {
      if(row<4)return {};
      const parent=this.panelBounds(row)?.start;
      const siblings=visibleRows.filter(r=>r>=4&&this.panelBounds(r)?.start===parent);
      const index=siblings.indexOf(row);
      return index<0?{}:{up:siblings[index-1],down:siblings[index+1]};
    }
    moveRow(row,direction,visibleRows) {
      const neighbor=this.rowNeighbors(row,visibleRows)[direction];
      if(neighbor===undefined)throw Error('Não há outra linha nessa direção dentro do mesmo nível.');
      const upper=Math.min(row,neighbor),lower=Math.max(row,neighbor);
      const isCard=this.cardOwner(lower)===lower;
      const last=isCard?this.panelRange(lower).end-1:lower;
      for(const text of this.sheet.merges||[]){
        const [a,b]=range(text);
        if(a[0]<=last&&b[0]>=lower&&(a[0]<lower||b[0]>last))throw Error('A operação dividiria uma mesclagem. Desfaça-a antes de mover.');
      }
      const block={sheet:this.sheet.name,first:lower,last,signature:JSON.stringify(this.sheet),kind:isCard?'card':'rows'};
      const result=this.transferRows(block,upper,'insert',true,{reorder:true});
      return row===lower?result.first:row+result.count;
    }
    moveCard(start,destination,position) {
      if(this.cardOwner(start)!==start)throw Error('Selecione um card válido para mover.');
      return this.moveEntry(start,destination,position,this.panelRange(start).end);
    }
    moveAccountRow(row,destination,position) {
      if(this.cardOwner(row)===row)throw Error('Selecione uma linha de conta.');
      return this.moveEntry(row,destination,position,row+1);
    }
    moveEntry(start,destination,position,end) {
      const destinationIsCard=this.cardOwner(destination)===destination;
      if(!['before','after','inside'].includes(position)||!Number.isInteger(destination)||start<4||
        destination<4||destination>this.structure().limit||position==='inside'&&!destinationIsCard)
        throw Error('Selecione uma linha ou um card de destino válido.');
      if(destination>=start&&destination<end)throw Error('Escolha um destino fora do card ou da linha que será movida.');
      const sourceParent=this.panelBounds(start)?.start??null;
      const parent=position==='inside'?destination:this.panelBounds(destination)?.start??null;
      const target=position==='inside'?destination+1:position==='before'?destination:
        destinationIsCard?this.panelRange(destination).end:destination+1;
      if(parent===sourceParent&&(target===start||target===end))return start;
      const block=this.rowBlock(start,end-1,{allowExpandedCard:true});
      return this.transferRows(block,target,'insert',true,{targetParent:parent,referenceCard:destination}).first;
    }
    remapRowFormula(formula,owner,target,map,relative=0) {
      return String(formula).split(/("(?:[^"]|"")*")/).map((part,i)=>i%2?part:part.replace(/((?:'(?:[^']|'')+'|[A-Za-z_][\w ]*)!)?(\$?[A-Z]{1,3})(\$?)(\d+)(?::(\$?[A-Z]{1,3})(\$?)(\d+))?/g,(token,prefix='',c,abs,n,c2,abs2,n2)=>{
        const name=prefix?prefix.slice(0,-1).replace(/^'|'$/g,'').replace(/''/g,"'"):owner;
        if(name.toLowerCase()!==target.toLowerCase())return token;
        const at=(r,a)=>{const next=map(Number(r));if(next==null)return null;const value=next+(a?0:relative);if(value<1)throw Error('A cópia criaria uma referência acima da primeira linha.');return value;};
        if(!n2){const row=at(n,abs);return row==null?'0':`${prefix}${c}${abs}${row}`;}
        if(Number(n2)-Number(n)>10000)throw Error('Intervalo grande demais para reorganizar com segurança.');
        const rows=[];for(let r=Number(n);r<=Number(n2);r++){const next=at(r,abs);if(next!=null)rows.push(next);}
        if(!rows.length)return 'ROWSET()';const groups=[];for(const r of rows){const g=groups[groups.length-1];if(g&&r===g[1]+1)g[1]=r;else groups.push([r,r]);}
        const refs=groups.map(([a,b])=>`${prefix}${c}${abs}${a}:${c2}${abs2}${b}`);return refs.length===1?refs[0]:'ROWSET('+refs.join(',')+')';
      })).join('');
    }
    transferRows(block,target,mode='insert',cut=false,options={}) {
      const before=clone(this.data);try{return this._transferRows(block,target,mode,cut,options);}catch(error){this.data=before;this.reset();throw error;}
    }
    _transferRows(block,target,mode,cut,{reorder=false,targetParent:parentOverride,referenceCard}={}) {
      const s=this.sheet;if(block.sheet!==s.name||block.signature!==JSON.stringify(s))throw Error('A aba mudou desde a cópia. Selecione e recorte/copie novamente.');
      if(!['insert','replace'].includes(mode)||!Number.isInteger(target)||target<4)throw Error('Escolha uma linha de dados como destino.');
      const {first,last}=block,count=last-first+1,limit=Math.max(range(s.dimension)[1][0],...Object.keys(s.cells).map(k=>coord(k)[0]));
      if(target>limit+1||target>=first&&target<=last)throw Error('Escolha um destino fora do trecho de origem.');
      let end=target+1;if(mode==='replace'&&['+','-'].includes(this.cell(target,2).v)){if(!(s.collapsed||[]).includes(target))throw Error('Recolha o card de destino antes de substituí-lo.');end=this.panelRange(target).end;}
      const balances=Object.values(this.balanceRows(s));
      if(!cut&&balances.some(row=>row>=first&&row<=last))throw Error('Os balanços podem ser movidos, mas não duplicados.');
      if(mode==='replace'&&balances.some(row=>row>=target&&row<end))throw Error('Escolha um destino que não substitua uma linha de balanço.');
      this.markBalanceRows(s);
      if(mode==='replace'&&target<=last&&end>first)throw Error('Origem e destino se sobrepõem.');
      for(const text of s.merges||[]){const[a,b]=range(text);if(a[0]<target&&b[0]>=target||mode==='replace'&&a[0]<end&&b[0]>=end)throw Error('O destino corta uma mesclagem. Escolha outra linha.');}
      const explicitParent=parentOverride!==undefined;
      const targetParent=explicitParent?parentOverride:s.panelParents?.[target]||this.panelBounds(target)?.start||null;
      if(targetParent>=first&&targetParent<=last)throw Error('Não é possível colar um card dentro dele mesmo.');
      const tokens=Array.from({length:limit},(_,i)=>({old:i+1})).filter(t=>!(cut&&t.old>=first&&t.old<=last)&&!(mode==='replace'&&t.old>=target&&t.old<end));
      let at=tokens.findIndex(t=>t.old>=target);if(at<0)at=tokens.length;
      const incoming=Array.from({length:count},(_,i)=>({old:first+i,copy:!cut}));tokens.splice(at,0,...incoming);
      if(tokens.length>10000)throw Error('A reorganização excede o limite de 10.000 linhas.');
      const mapping=new Map();tokens.forEach((t,i)=>{if(!t.copy)mapping.set(t.old,i+1);});
      if(mode==='replace')for(let r=target;r<end;r++)mapping.set(r,at+Math.min(r-target,count-1)+1);
      const map=r=>r>limit?r+tokens.length-limit:mapping.get(r),source=clone(s),sumHeaders=new Set();
      const occupiedRows=new Set();
      if(explicitParent)for(const [key,cell] of Object.entries(source.cells)){
        const [r,c]=coord(key);
        const hasValue=cell.v!==undefined&&cell.v!==null&&cell.v!==''&&cell.v!==0;
        if(c===2&&['+','-'].includes(cell.v)||c>=3&&(hasValue||cell.note||cell.f&&!/^[+-]?0+(?:\.0+)?$/.test(cell.f.trim())))occupiedRows.add(r);
      }
      for(const[k,cell]of Object.entries(source.cells)){
        const[r,c]=coord(k);
        if(!['+','-'].includes(this.cell(r,2,source).v)||!cell.f)continue;
        const bounds=this.panelRange(r,source),refs=(cell.f.match(/\$?[A-Z]+\$?\d+(?::\$?[A-Z]+\$?\d+)?/g)||[]).map(range);
        if(explicitParent&&block.kind==='rows'&&cell.f==='0'&&!this.directCardRows(r,source).length&&c>=5&&c<=39&&(c-5)%3<2){
          sumHeaders.add(k);continue;
        }
        if(!/^SUM\([A-Z$0-9:,; ]+\)$/i.test(cell.f))continue;
        if(!refs.length||!refs.every(([a,b])=>a[1]===c&&b[1]===c&&a[0]>r&&b[0]<bounds.end))continue;
        if(explicitParent){
          const direct=new Set(this.directCardRows(r,source));
          let coversOnlyChildren=true;
          for(const [a,b] of refs)for(let child=a[0];child<=b[0];child++){
            if(!direct.delete(child))coversOnlyChildren=false;
          }
          // Imported sheets and newly created cards can have an empty spacer
          // between cards that the original subtotal correctly leaves out.
          if(!coversOnlyChildren||[...direct].some(child=>occupiedRows.has(child)))continue;
        }
        sumHeaders.add(k);
      }
      const rewriteCell=(cell,owner,delta=0)=>{const next=clone(cell);if(next.f)next.f=this.remapRowFormula(next.f,owner,s.name,map,delta);if(next.note){next.note=next.note.split(/(\r?\n)/).map((line,i)=>{if(i%2)return line;const item=this.parseNotes(line)[0];if(!item?.formula)return line;const formula=this.remapRowFormula(item.formula,owner,s.name,map,delta);return formula===item.formula?line:this.noteLine({...item,formula});}).join('');}return next;};
      for(const sheet of this.data.sheets)if(sheet!==s)for(const[k,cell]of Object.entries(sheet.cells))sheet.cells[k]=rewriteCell(cell,sheet.name);
      s.cells={};s.rows={};s.panelParents={};s.panelEnds={};s.collapsed=[];s.panelEmptyRows=[];s.removedPanelRows=[];
      const sourceCells=new Map();for(const[k,cell]of Object.entries(source.cells)){const[r,c]=coord(k);if(!sourceCells.has(r))sourceCells.set(r,[]);sourceCells.get(r).push([c,cell]);}
      tokens.forEach((token,i)=>{const row=i+1,delta=token.copy?row-map(token.old):0;
        for(const[c,cell]of sourceCells.get(token.old)||[])s.cells[ref(row,c)]=rewriteCell(cell,s.name,delta);
        if(source.rows?.[token.old])s.rows[row]=clone(source.rows[token.old]);
        for(const name of ['collapsed','panelEmptyRows','removedPanelRows'])if((source[name]||[]).includes(token.old))s[name].push(row);
        if(['+','-'].includes(this.cell(token.old,2,source).v)){
          let parent=source.panelParents?.[token.old];
          if(!reorder&&token.old===first&&block.kind==='card'&&(token.copy||cut))parent=targetParent;
          if(parent){const nested=token.copy&&parent>=first&&parent<=last?at+parent-first+1:map(Number(parent));if(nested&&nested!==row)s.panelParents[row]=nested;}
          if(token.old===first&&block.kind==='card')s.panelEnds[row]=at+count+1;
          else if(source.panelEnds?.[token.old]){const end=Number(source.panelEnds[token.old]);
            if(i>=at&&i<at+count&&end<=last+1)s.panelEnds[row]=at+end-first;
            else{const boundary=tokens.findIndex((t,j)=>!(j>=at&&j<at+count)&&!t.copy&&t.old>=end);s.panelEnds[row]=boundary<0?tokens.length+1:boundary+1;}
          }
        }
      });
      if(explicitParent&&block.kind==='rows'){
        // A regular row has no marker delimiting a card. Keep each card's
        // existing boundary and add the transferred row only to its new ancestors.
        const receivers=new Set();
        for(let r=targetParent;r!=null;r=this.panelBounds(r,source)?.start)receivers.add(r);
        for(const header of this.structure(source).headers){
          const end=this.panelRange(header,source).end;
          const last=map(end-1===first?end-2:end-1);
          s.panelEnds[map(header)]=(receivers.has(header)?Math.max(last,map(first)):last)+1;
        }
      }
      // Copied cards receive their own identity; copied line metadata follows it.
      const copiedIds=new Map();if(!cut)for(let r=at+1;r<=at+count;r++)this.renewCardAreaId(this.cell(r,2),copiedIds);
      this.areaScopeCache.clear();const mappedTargetParent=targetParent?map(Number(targetParent)):null;
      const movedAncestors=explicitParent?this.cardScopes(first,source):[];
      const areaReference=referenceCard==null||referenceCard===targetParent?null:map(referenceCard);
      for(let r=at+1;r<=at+count;r++){
        const areas=s.rows[r]?.cardAreas;if(areas)for(const[old,id]of copiedIds)if(areas[old]){areas[id]=areas[old];delete areas[old];}
        if(explicitParent&&areas)for(const ancestor of movedAncestors)delete areas[this.cardModel(ancestor,source).id];
        if(!reorder&&mappedTargetParent){
          const parents=[...this.cardScopes(mappedTargetParent),...(this.cardModel(mappedTargetParent)?.type==='dual'?[mappedTargetParent]:[])];
          for(const parent of parents){
            s.rows[r]??={};s.rows[r].cardAreas??={};
            const model=this.cardModel(parent);
            const referenceArea=areaReference===null?undefined:s.rows?.[areaReference]?.cardAreas?.[model.id];
            s.rows[r].cardAreas[model.id]=referenceArea||(parent===mappedTargetParent?(model.view||'planned'):this.cardArea(mappedTargetParent,parent));
          }
        }
      }
      const intervals=(text,mapper)=>{const[a,b]=range(text),rows=[];for(let r=a[0];r<=b[0];r++){const n=mapper(r);if(n!=null)rows.push(n);}rows.sort((a,b)=>a-b);const groups=[];for(const r of rows){const g=groups[groups.length-1];if(g&&r===g[1]+1)g[1]=r;else if(!g||r!==g[1])groups.push([r,r]);}return groups.map(([x,y])=>`${ref(x,a[1])}:${ref(y,b[1])}`);};
      s.merges=[];for(const text of source.merges||[]){const[a,b]=range(text);if(mode==='replace'&&a[0]>=target&&b[0]<end)continue;const mapped=intervals(text,map);if(mapped.length>1)throw Error('A operação dividiria uma mesclagem. Desfaça-a antes de mover.');s.merges.push(...mapped);if(!cut&&a[0]>=first&&b[0]<=last)s.merges.push(...intervals(text,r=>at+r-first+1));}
      s.cf=(source.cf||[]).flatMap(rule=>{const result=[],mapped=clone(rule);mapped.ranges=String(rule.ranges||'').split(/\s+/).flatMap(t=>intervals(t,r=>mode==='replace'&&r>=target&&r<end?null:map(r))).join(' ');mapped.formula=(mapped.formula||[]).map(f=>this.remapRowFormula(f,s.name,s.name,map));if(mapped.ranges)result.push(mapped);
        if(!cut){const copied=clone(rule);copied.ranges=String(rule.ranges||'').split(/\s+/).flatMap(t=>intervals(t,r=>r>=first&&r<=last?at+r-first+1:null)).join(' ');copied.formula=(copied.formula||[]).map(f=>this.remapRowFormula(f,s.name,s.name,map,at+1-map(first)));if(copied.ranges)result.push(copied);}return result;});
      this.data.rules=this.data.rules.flatMap(rule=>{if(rule.sheet&&rule.sheet!==s.name)return [rule];if(mode==='replace'&&rule.row>=target&&rule.row<end)return [];const result=[],row=map(rule.row);if(row)result.push({...rule,row});if(!cut&&rule.row>=first&&rule.row<=last)result.push({...rule,row:at+rule.row-first+1});return result;});
      for(const key of ['selectedRow','firstCategoryRow','lastCategoryRow'])if(Number.isInteger(this.data.settings?.[key]))this.data.settings[key]=map(this.data.settings[key])||this.data.settings[key];
      s.dimension=`A1:${col(Math.max(39,range(source.dimension)[1][1]))}${tokens.length}`;
      if(reorder){this.reset();return {first:at+1,last:at+count,count};}
      // Rebuild only simple card subtotals, summing direct children once.
      tokens.forEach((token,i)=>{const row=i+1;if(!['+','-'].includes(this.cell(row,2).v))return;const children=this.directCardRows(row);
        for(let c=5;c<=39;c++)if(sumHeaders.has(ref(token.old,c))){const cell=this.cell(row,c);cell.f=children.length?'SUM('+children.map(r=>ref(r,c)).join(',')+')':'0';}
      });
      // The monthly balance must not count a nested subtotal again beside
      // its parent. Limit this change to its simple same-column additive form.
      const automaticSubtotal=(oldRow,column)=>{
        const model=this.cardModel(oldRow,source),offset=(column-5)%3,month=Math.floor((column-5)/3);
        if(model?.type==='dual'&&offset<2)return !(offset===0?model.preservePlanned: model.preserveActual)?.[month];
        return sumHeaders.has(ref(oldRow,column));
      };
      const monthly=this.balanceRows(s).monthly;
      if(monthly)for(let c=5;c<=39;c++){
        const cell=this.cell(monthly,c),formula=String(cell.f||'').replace(/\s/g,'');
        const simple=explicitParent?formula.replace(/[()]/g,''):formula;
        // Creating a card can wrap the previous balance in parentheses.
        // Only flatten sums of cell references and zeroes, without changing custom calculations.
        if(/[A-Z0-9$]\(|\)[A-Z0-9$]/i.test(formula)||
          !/^(?:0|\$?[A-Z]+\$?\d+)(?:\+(?:0|\$?[A-Z]+\$?\d+))*$/i.test(simple))continue;
        const terms=simple.split('+').filter(term=>term!=='0');
        if(!terms.length||!terms.every(t=>coord(t)[1]===c))continue;
        const originalTerms=terms.join('+'),rows=new Set(terms.map(t=>coord(t)[0]));
        if(explicitParent&&!this.balanceRole(first,source)){
          const moved=map(first);
          let oldParent=this.panelBounds(first,source)?.start,wasCounted=rows.has(moved);
          while(oldParent!==undefined&&automaticSubtotal(oldParent,c)){
            if(rows.has(map(oldParent))){wasCounted=true;break;}
            oldParent=this.panelBounds(oldParent,source)?.start;
          }
          if(wasCounted&&!rows.has(moved)){terms.push(ref(moved,c));rows.add(moved);}
        }
        const adjusted=terms.filter(t=>{
          let row=coord(t)[0];const seen=new Set();
          let parent=explicitParent&&block.kind==='rows'&&row===map(first)
            ?this.panelBounds(row)?.start:s.panelParents?.[row];
          while(parent){
            row=Number(parent);
            if(seen.has(row))throw Error('Estrutura de cards circular.');
            seen.add(row);
            if(explicitParent&&!automaticSubtotal(tokens[row-1].old,c))break;
            if(rows.has(row))return false;
            parent=s.panelParents?.[row];
          }
          return true;
        }).join('+')||'0';
        if(adjusted!==originalTerms)cell.f=adjusted;
      }
      this.reset();return {first:at+1,last:at+count,count,kind:block.kind,sourceFirst:map(first),sourceLast:map(last)};
    }
    panelLineRows(bounds,s=this.sheet) {
      const empty=new Set(s.panelEmptyRows||[]),rows=[];for(let row=bounds.start+1;row<bounds.end;row++)if(String(this.cell(row,3,s).v??'').trim()||empty.has(row))rows.push(row);return rows;
    }
    panelAccountRows(bounds,s=this.sheet) {
      const rows=[];for(let row=bounds.start+1;row<bounds.end;row++)if(String(this.cell(row,3,s).v??'').trim())rows.push(row);return rows;
    }
    adjustFormulaRows(formula,ownerName,targetName,at,delta) {
      formula=String(formula);const protectedRanges=[];
      if(delta<0&&ownerName.toLocaleLowerCase()===targetName.toLocaleLowerCase())formula=formula.replace(/(\$?[A-Z]{1,3})(\$?)(\d+):(\$?[A-Z]{1,3})(\$?)(\d+)/g,(token,startCol,startAbs,startNum,endCol,endAbs,endNum,offset,source)=>{
        if((source.slice(0,offset).match(/(?<!")"/g)||[]).length%2)return token;const start=Number(startNum),end=Number(endNum);let nextStart=start,nextEnd=end;
        if(at<start){nextStart--;nextEnd--;}else if(at<=end)nextEnd=Math.max(start,end-1);
        const value=`${startCol}${startAbs}${nextStart}:${endCol}${endAbs}${nextEnd}`,id=protectedRanges.push(value)-1;return `__ROW_RANGE_${id}__`;
      });
      formula=formula.replace(/((?:'[^']+'|[A-Za-z_][\w ]*)!)?(\$?[A-Z]{1,3})(\$?)(\d+)/g,(token,prefix='',column='',absolute='',number,offset,source)=>{
        if((source.slice(0,offset).match(/(?<!")"/g)||[]).length%2)return token;
        const referenced=(prefix?prefix.slice(0,-1).replace(/^'|'$/g,'').replace(/''/g,"'"):ownerName);
        if(referenced.toLocaleLowerCase()!==targetName.toLocaleLowerCase())return token;
        const row=Number(number);if(row<at)return token;return `${prefix}${column}${absolute}${Math.max(1,row+delta)}`;
      });
      return formula.replace(/__ROW_RANGE_(\d+)__/g,(_,id)=>protectedRanges[Number(id)]);
    }
    shiftSheetRows(at,delta,s=this.sheet) {
      if(delta===-1){this.removeSheetRow(at,s);return;}
      const targetName=s.name;
      for(const sheet of this.data.sheets)for(const cell of Object.values(sheet.cells||{})){
        const adjust=formula=>this.adjustFormulaRows(formula,sheet.name,targetName,at,delta);
        if(cell.f)cell.f=adjust(cell.f);
        if(cell.note)cell.note=this.rewriteNoteFormulas(cell.note,adjust);
      }
      const cells={};for(const[key,cell]of Object.entries(s.cells||{})){const[row,column]=coord(key),next=row>=at?row+delta:row;if(next>0)cells[ref(next,column)]=cell;}s.cells=cells;
      const rows={};for(const[key,value]of Object.entries(s.rows||{})){const row=Number(key),next=row>=at?row+delta:row;if(next>0)rows[next]=value;}s.rows=rows;
      const mapRange=text=>{const[a,b]=range(text),first=[a[0],a[1]],last=[b[0],b[1]];if(delta>0){if(first[0]>=at)first[0]+=delta;if(last[0]>=at)last[0]+=delta;}else{if(first[0]>at)first[0]+=delta;if(last[0]>at)last[0]+=delta;}return `${ref(...first)}:${ref(...last)}`;};
      s.merges=(s.merges||[]).map(mapRange);for(const rule of s.cf||[]){if(rule.ranges)rule.ranges=rule.ranges.split(/\s+/).map(mapRange).join(' ');if(rule.formula)rule.formula=rule.formula.map(formula=>this.adjustFormulaRows(formula,s.name,targetName,at,delta));}
      s.collapsed=(s.collapsed||[]).map(row=>row>=at?row+delta:row);
      s.panelParents=Object.fromEntries(Object.entries(s.panelParents||{}).filter(([row,parent])=>delta>0||Number(row)!==at&&Number(parent)!==at).map(([row,parent])=>[Number(row)>=at?Number(row)+delta:Number(row),Number(parent)>=at?Number(parent)+delta:Number(parent)]));
      s.panelEnds=Object.fromEntries(Object.entries(s.panelEnds||{}).filter(([row])=>delta>0||Number(row)!==at).map(([row,end])=>[Number(row)>=at?Number(row)+delta:Number(row),Number(end)>at?Number(end)+delta:Number(end)]));
      s.panelEmptyRows=(s.panelEmptyRows||[]).flatMap(row=>delta>0?(row>=at?[row+delta]:[row]):(row>at?[row+delta]:row===at?[]:[row]));
      s.removedPanelRows=(s.removedPanelRows||[]).flatMap(row=>delta>0?(row>=at?[row+delta]:[row]):(row>at?[row+delta]:row===at?[]:[row]));
      const dimension=/^(.*?)(\d+)$/.exec(s.dimension||'A1');if(dimension)s.dimension=dimension[1]+Math.max(1,Number(dimension[2])+delta);
      for(const rule of this.data.rules||[])if((!rule.sheet||rule.sheet===s.name)&&rule.row>=at)rule.row+=delta;this.reset();
    }
    removeSheetRow(at,s=this.sheet) {
      const target=s.name,map=r=>r===at?null:r>at?r-1:r;
      const rewrite=(formula,owner)=>this.remapRowFormula(formula,owner,target,map);
      for(const sheet of this.data.sheets)for(const[key,cell]of Object.entries(sheet.cells||{})){
        if(cell.f){
          if(sheet===s&&['+','-'].includes(this.cell(coord(key)[0],2,s).v)){
            const refs=cell.f.split(/("(?:[^"]|"")*")/).filter((_,i)=>i%2===0).join('').match(/\$?[A-Z]+\$?\d+/g)||[];
            if(!cell.f.includes('!')&&refs.length&&refs.every(text=>coord(text)[0]===at))cell.emptyRowFormula={formula:cell.f,row:at};
          }
          cell.f=rewrite(cell.f,sheet.name);
        }
        if(cell.note)cell.note=cell.note.split(/(\r?\n)/).map((line,i)=>{if(i%2)return line;const item=this.parseNotes(line)[0];if(!item?.formula)return line;const formula=rewrite(item.formula,sheet.name);return formula===item.formula?line:this.noteLine({...item,formula});}).join('');
      }
      s.cells=Object.fromEntries(Object.entries(s.cells).filter(([key])=>coord(key)[0]!==at).map(([key,cell])=>{const[r,c]=coord(key);return[ref(map(r),c),cell];}));
      s.rows=Object.fromEntries(Object.entries(s.rows||{}).filter(([row])=>Number(row)!==at).map(([row,value])=>[map(Number(row)),value]));
      const rangeAfter=text=>{const[a,b]=range(text);if(a[0]===at&&b[0]===at)return null;const start=a[0]>at?a[0]-1:a[0],end=b[0]>=at?b[0]-1:b[0];return start>end?null:`${ref(start,a[1])}:${ref(end,b[1])}`;};
      s.merges=(s.merges||[]).map(rangeAfter).filter(Boolean);
      s.cf=(s.cf||[]).flatMap(rule=>{const ranges=String(rule.ranges||'').split(/\s+/).filter(Boolean).map(rangeAfter).filter(Boolean).join(' ');return ranges?[{...rule,ranges,...(rule.formula?{formula:rule.formula.map(f=>rewrite(f,s.name))}:{})}]:[];});
      for(const key of ['collapsed','panelEmptyRows','removedPanelRows'])s[key]=(s[key]||[]).filter(row=>row!==at).map(map);
      s.panelParents=Object.fromEntries(Object.entries(s.panelParents||{}).filter(([row,parent])=>Number(row)!==at&&Number(parent)!==at).map(([row,parent])=>[map(Number(row)),map(Number(parent))]));
      s.panelEnds=Object.fromEntries(Object.entries(s.panelEnds||{}).filter(([row])=>Number(row)!==at).map(([row,end])=>[map(Number(row)),Number(end)>at?Number(end)-1:Number(end)]));
      this.data.rules=(this.data.rules||[]).filter(rule=>!((!rule.sheet||rule.sheet===s.name)&&rule.row===at)).map(rule=>(!rule.sheet||rule.sheet===s.name)&&rule.row>at?{...rule,row:rule.row-1}:rule);
      const end=range(s.dimension)[1];s.dimension=`A1:${ref(Math.max(1,end[0]-1),end[1])}`;
      for(const key of ['selectedRow','firstCategoryRow','lastCategoryRow'])if(Number.isInteger(this.data.settings?.[key])&&this.data.settings[key]>at)this.data.settings[key]--;
      s.panelRowsEnsured=true;this.reset();
    }
    setEmptyPanelRow(row,s=this.sheet,copyRow=row) {
      const copy=(column,value)=>{const old=this.cell(copyRow,column,s);s.cells[ref(row,column)]={v:value,s:old.s||0,...(old.custom?{custom:{...old.custom}}:{})};};
      copy(2,'');copy(3,'');copy(4,'');for(let month=0;month<12;month++){copy(5+month*3,0);copy(6+month*3,0);copy(7+month*3,'');}
      const layout=s.rows?.[copyRow]?.entryLayout||this.cell(copyRow,2,s).entryLayout;
      if(layout==='description-value'){
        s.rows??={};s.rows[row]??={};s.rows[row].entryLayout=layout;s.rows[row].entryArea=s.rows[copyRow]?.entryArea||'actual';
        for(let month=0;month<12;month++){s.cells[ref(row,5+month*3)].v='';s.cells[ref(row,6+month*3)].v='';}
      }
      s.panelEmptyRows=[...new Set([...(s.panelEmptyRows||[]),row])];
    }
    ensurePanelRows() {
      for(const s of this.data.sheets){if(s.panelRowsEnsured)continue;const starts=Object.entries(s.cells||{}).filter(([key,cell])=>/^B\d+$/.test(key)&&['+','-'].includes(cell.v)).map(([key])=>coord(key)[0]).sort((a,b)=>b-a);
        for(const start of starts){const bounds=this.panelRange(start,s);if(!this.panelLineRows(bounds,s).length){const row=start+1;this.shiftSheetRows(row,1,s);this.setEmptyPanelRow(row,s,row+1);}}
        s.panelRowsEnsured=true;
      }
    }
    insertPanelRow(row,position='below') {
      const header=['+','-'].includes(this.cell(row,2).v),bounds=header&&position==='below'?this.panelRange(row):this.panelBounds(row);if(!bounds)throw Error('Clique com o botão direito em uma linha dentro de um card.');
      const target=position==='above'?row:row+1,source=Math.min(row,bounds.end-1),extend=this.sheet.panelEnds?.[bounds.start]===target;this.shiftSheetRows(target,1,this.sheet);if(extend)this.sheet.panelEnds[bounds.start]++;this.setEmptyPanelRow(target,this.sheet,source>=target?source+1:source);
      if(header)for(const[key,cell]of Object.entries(this.sheet.cells))if(coord(key)[0]===row&&cell.emptyRowFormula){const template=cell.emptyRowFormula;cell.f=this.remapRowFormula(template.formula,this.sheet.name,this.sheet.name,r=>r===template.row?target:r);delete cell.emptyRowFormula;}
      this.assignInsertedArea(target);this.reset();return target;
    }
    deletePanelRow(row) {
      if(this.balanceRole(row))throw Error('Mova a linha de balanço para reorganizá-la.');
      if(['+','-'].includes(this.cell(row,2).v))throw Error('Use Excluir card inteiro para remover o cabeçalho e seus itens.');
      const bounds=this.panelBounds(row);if(!bounds)throw Error('A linha selecionada não pertence a um card.');
      const before=clone(this.data);try{this.shiftSheetRows(row,-1,this.sheet);return {deleted:true,selectRow:Math.max(bounds.start,Math.min(row,this.panelRange(bounds.start).end-1))};}catch(error){this.data=before;this.reset();throw error;}
    }
    panelForDeletion(row) {
      const s=this.sheet,bounds=['+','-'].includes(this.cell(row,2,s).v)?this.panelRange(row,s):this.panelBounds(row,s);
      if(!bounds||!Number.isInteger(row)||row>=bounds.end||bounds.start<4)throw Error('Selecione uma célula dentro do card que deseja excluir.');
      return {...bounds,name:String(this.cell(bounds.start,3,s).v||'Card'),accounts:this.panelLineRows(bounds,s).length};
    }
    deletePanel(row) {
      const s=this.sheet,bounds=this.panelForDeletion(row),inside=r=>r>=bounds.start&&r<bounds.end;
      if(Object.values(this.balanceRows(s)).some(inside))throw Error('Mova as linhas de balanço para fora do card antes de excluí-lo.');
      // Keep other coordinates stable: deleted cells become empty references,
      // and only their now-empty visual rows are omitted from the grid.
      for(const text of s.merges||[]){const[a,b]=range(text);if(a[0]<bounds.end&&b[0]>=bounds.start&&!(inside(a[0])&&inside(b[0])))throw Error('Uma mesclagem atravessa o limite deste card. Desfaça essa mesclagem antes de excluir.');}
      s.cells=Object.fromEntries(Object.entries(s.cells).filter(([key])=>!inside(coord(key)[0])));
      s.rows=Object.fromEntries(Object.entries(s.rows||{}).filter(([row])=>!inside(Number(row))));
      s.merges=(s.merges||[]).filter(text=>!inside(range(text)[0][0]));
      s.cf=(s.cf||[]).flatMap(rule=>{const ranges=String(rule.ranges||'').split(/\s+/).filter(Boolean).filter(text=>{const[a,b]=range(text);return !(inside(a[0])&&inside(b[0]));});return ranges.length?[{...rule,ranges:ranges.join(' ')}]:[];});
      s.collapsed=(s.collapsed||[]).filter(row=>!inside(row));
      s.panelParents=Object.fromEntries(Object.entries(s.panelParents||{}).filter(([row,parent])=>!inside(Number(row))&&!inside(Number(parent))));
      s.panelEnds=Object.fromEntries(Object.entries(s.panelEnds||{}).filter(([row])=>!inside(Number(row))));
      s.panelEmptyRows=(s.panelEmptyRows||[]).filter(row=>!inside(row));
      s.removedPanelRows=[...new Set([...(s.removedPanelRows||[]),...Array.from({length:bounds.end-bounds.start},(_,i)=>bounds.start+i)])];
      this.data.rules=(this.data.rules||[]).filter(rule=>!((!rule.sheet||rule.sheet===s.name)&&inside(rule.row)));
      this.reset();return bounds;
    }
    addPanel(name,labels,bg,fg) {
      if(!name.trim())throw Error('Informe o nome do painel.');
      labels=labels.map(value=>String(value).trim()).filter(Boolean);if(!labels.length)labels=[''];
      let r=Math.max(range(this.sheet.dimension)[1][0],...Object.keys(this.sheet.cells).map(k=>coord(k)[0]),...(this.sheet.removedPanelRows||[]))+2;
      const balances=this.balanceRows(),labelsByRole={general:'Balanço Geral',monthly:'Balanço do Mês'};
      for(const [role,preferred] of [['general',4],['monthly',5]]){
        if(balances[role])continue;
        const occupied=Object.values(balances).includes(preferred)||this.cell(preferred,3).v||this.panelBounds(preferred)||['+','-'].includes(this.cell(preferred,2).v);
        const row=occupied?r++:preferred;
        balances[role]=row;
        this.edit(row,3,labelsByRole[role]);
      }
      this.markBalanceRows(this.sheet);
      const {general,monthly}=balances;
      this.edit(r,2,'-');this.edit(r,3,name,undefined,{bg,fg,bold:true});
      for(let m=0;m<12;m++){for(let offset=0;offset<2;offset++){const c=5+3*m+offset;this.edit(r,c,`=SUM(${ref(r+1,c)}:${ref(r+labels.length,c)})`,undefined,{bg,fg,bold:true});
        const balance=this.cell(monthly,c);this.edit(monthly,c,`=(${balance.f||balance.v||0})+${ref(r,c)}`);
        if(!this.cell(general,c).f)this.edit(general,c,`=${ref(monthly,c)}${m?'+SUM('+ref(general,c-3)+')':''}`);
      }}
      labels.forEach((name,i)=>{this.edit(r+i+1,3,name,undefined,{bg,fg});for(let m=0;m<12;m++)this.edit(r+i+1,5+3*m,0);});
      if(labels.length===1&&!labels[0])this.sheet.panelEmptyRows=[...new Set([...(this.sheet.panelEmptyRows||[]),r+1])];
      this.sheet.dimension='A1:AM'+(r+labels.length);return r;
    }
    parseNotes(text) {
      return text.split(/\r?\n/).filter(x=>x.trim()).map(line=>{
        const m=/^\s*((?:[+-]?\d+(?:[.,]\d+)?)|(?:=.+?))\s+-\s+(\d{1,2})\/(\d{1,2})\s+-\s+(.+?)(?:\s+-\s+(\d+)\/(\d+))?(?:\s+-\s+(.*?)\s+-\s+(.*?)\s+-\s+(.*))?\s*$/.exec(line);
        return m?{...(m[1].startsWith('=')?{formula:m[1].slice(1)}:{amount:money(m[1])}),day:+m[2],month:+m[3],description:m[4],installment:+m[5]||1,total:+m[6]||1,bank:m[7]||'',type:m[8]||'',id:m[9]||''}:null;
      });
    }
    notePreview(text,s=this.sheet) {
      const currency=new Intl.NumberFormat('pt-BR',{style:'currency',currency:'BRL'});
      return String(text||'').split(/\r?\n/).filter(line=>line.trim()).map(line=>{
        const item=this.parseNotes(line)[0];if(!item)return line;
        let value;try{value=item.formula?this.formula(item.formula,s):item.amount/100;}catch(_){value=NaN;}
        const amount=typeof value==='number'&&Number.isFinite(value)?currency.format(value):'Valor indisponível';
        return amount+' — '+item.description+(item.total>1?' · '+item.installment+'/'+item.total:'');
      }).join('\n');
    }
    noteLine(t) {return `${t.formula?'='+t.formula:(t.amount/100).toFixed(2)} - ${String(t.day).padStart(2,'0')}/${String(t.month).padStart(2,'0')} - ${t.description} - ${String(t.installment).padStart(2,'0')}/${String(t.total).padStart(2,'0')}${t.bank||t.id?' - '+(t.bank||'')+' - '+(t.type||'')+' - '+(t.id||''):''}`;}
    rewriteNoteFormulas(note,rewrite) {
      return note?.split(/(\r?\n)/).map((line,i)=>{
        if(i%2||!line.trimStart().startsWith('='))return line;
        const item=this.parseNotes(line)[0];
        if(!item?.formula)return line;
        const formula=rewrite(item.formula);
        return formula===item.formula?line:this.noteLine({...item,formula});
      }).join('');
    }
    noteItemsFormula(items) {
      items=items.filter(Boolean);if(!items.some(t=>t.formula))return null;
      if(items.length===1)return items[0].formula;
      return 'ROUND('+items.map(t=>t.formula?'('+t.formula+')':(t.amount/100).toFixed(2)).join('+')+',2)';
    }
    applyAnnotatedValue(row,column,note,override) {
      if(!this.cellEditable(row,column))throw Error('Esta célula pertence à outra área ou ao subtotal do card.');
      const items=this.parseNotes(note||'').filter(Boolean),formula=this.noteItemsFormula(items);
      if(items.some(t=>!t.formula&&!Number.isSafeInteger(t.amount)))throw Error('Valor fora do limite permitido.');
      if(!formula&&!Number.isSafeInteger(items.reduce((n,t)=>n+t.amount,0)))throw Error('Soma fora do limite permitido.');
      let value=override!==undefined&&String(override).trim()!==''?String(override).trim():formula?'='+formula:items.length?items.reduce((n,t)=>n+t.amount,0)/100:'';
      if(typeof value==='string'&&value&&!value.startsWith('=')){try{value=money(value)/100;}catch(error){if(!this.cellArea(row,column)||items.length)throw error;}}
      const key=ref(row,column),previous=this.sheet.cells[key];
      try{this.edit(row,column,value,note);const evaluated=this.value(row,column);if(evaluated!==''&&(typeof evaluated!=='number'||!Number.isFinite(evaluated))&&!(this.cellArea(row,column)&&!this.cell(row,column).f&&typeof evaluated==='string'))throw Error('A fórmula do valor deve retornar um número válido.');}
      catch(error){if(previous)this.sheet.cells[key]=previous;else delete this.sheet.cells[key];this.reset();throw error;}
      return this.value(row,column);
    }
    recalcNotes(row,column,project=false) {
      const cell=this.cell(row,column),items=this.parseNotes(cell.note||'');
      if(items.some(t=>!t))throw Error('Há linhas de anotação fora do padrão valor - dia/mês - descrição - parcela/total. Corrija-as antes de recalcular.');
      this.applyAnnotatedValue(row,column,cell.note||'');
      if(project&&column>=5&&column<=39&&this.projectsFrom(row,column))for(const t of items){if(t.installment<t.total){const amount=t.formula?Math.round(this.formula(t.formula)*100):t.amount;this.insert(row,{...t,formula:undefined,amount,installment:t.installment+1},column+3,true);}}
    }
    insert(row,t,column=5+3*(t.month-1)+(this.cellArea(row,5)==='actual'?1:0),project=true) {
      if(!this.cellEditable(row,column))throw Error('Selecione uma linha da área correspondente ao lançamento.');
      if(!Number.isInteger(t.amount)||!t.description.trim()||t.month<1||t.month>12||t.day<1||t.day>31||t.installment<1||t.installment>t.total||t.total>600)throw Error('Confira valor, data e parcelas (máximo 600).');
      const target=new Date(Number(this.sheet.name.match(/\d{4}/)?.[0]||2027),t.month-1,t.day);if(target.getMonth()!==t.month-1)throw Error('Data inválida.');
      if(column>39) {const year=Number(this.sheet.name.match(/\d{4}/)?.[0]||new Date().getFullYear())+1;const future={...t,month:1,year,reason:'Parcela no próximo ano: selecione a aba de destino.'};if(!this.data.pending.some(x=>x.year===year&&x.id===future.id&&x.description===future.description&&x.installment===future.installment&&x.amount===future.amount&&x.day===future.day&&x.bank===future.bank))this.data.pending.push(future);return;}
      const old=this.cell(row,column),line=this.noteLine(t),lines=(old.note||'').split(/\r?\n/).filter(Boolean);
      if(!lines.some(x=>normalized(x)===normalized(line))){lines.push(line);lines.sort((a,b)=>{const x=this.parseNotes(a)[0],y=this.parseNotes(b)[0];return x&&y?(x.month*31+x.day)-(y.month*31+y.day):0;});this.edit(row,column,undefined,lines.join('\n'));this.recalcNotes(row,column);}
      if(project&&this.projectsFrom(row,column)&&t.installment<t.total)this.insert(row,{...t,installment:t.installment+1},column+3,true);
    }
    importBatch(transactions,keys,format='CSV') {
      if(!Array.isArray(transactions)||!Array.isArray(keys)||transactions.length!==keys.length)throw Error('Lote de extrato inválido.');
      let added=0,duplicates=0;
      for(let index=0;index<transactions.length;index++){
        const t=transactions[index],key=String(keys[index]??'');if(!key||this.data.seen.includes(key)){duplicates++;continue;}
        this.data.seen.push(key);
        const rule=format==='OFX'?this.data.rules.find(r=>(!r.sheet||r.sheet===this.sheet.name)&&this.matches(normalized(t.description),normalized(r.pattern))):null;
        const year=Number(this.sheet.name.match(/\d{4}/)?.[0]),wrongYear=t.year&&year&&t.year!==year;
        if(rule&&!wrongYear)this.insert(rule.row,t);
        else this.data.pending.push({...t,...(wrongYear?{reason:`Ano do lançamento ${t.year}; selecione a aba correspondente.`}:{})});
        added++;
      }
      return {added,duplicates};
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
    static emptySheet(name) {
      const cells={};
      months.forEach((month,index)=>{
        const column=5+3*index;
        cells[ref(2,column)]={v:month,s:0};
        cells[ref(3,column)]={v:'Previsto',s:0};
        cells[ref(3,column+1)]={v:'Realizado',s:0};
      });
      return {name,cells,rows:{},cols:{},dimension:'A1:AM8',freezeRows:3,freezeCols:4,merges:[],cf:[],collapsed:[]};
    }
    availableSheetName(name) {
      const trimmed=name.trim();
      if(!trimmed||this.data.sheets.some(s=>s.name.toLowerCase()===trimmed.toLowerCase()))
        throw Error('Informe um nome de aba diferente dos nomes existentes.');
      return trimmed;
    }
    reorderSheet(source,target,position='before') {
      const sheets=this.data.sheets;
      if(!sheets.includes(source)||!sheets.includes(target)||!['before','after'].includes(position))throw Error('Escolha uma aba de destino válida.');
      if(source===target)return false;
      const active=this.sheet,from=sheets.indexOf(source);
      let to=sheets.indexOf(target)+(position==='after'?1:0);
      if(from<to)to--;
      if(from===to)return false;
      sheets.splice(from,1);
      sheets.splice(to,0,source);
      this.data.active=sheets.indexOf(active);
      return true;
    }
    addSheet(name) {
      const sheet=Book.emptySheet(this.availableSheetName(name));
      this.data.sheets.push(sheet);this.data.active=this.data.sheets.length-1;this.linkYearBalances();
    }
    cloneSheet(name,clear=false,source=this.sheet) {
      if(!this.data.sheets.includes(source))throw Error('A aba de origem não está mais disponível.');
      const sheet=clone(source);sheet.name=this.availableSheetName(name);
      const rewrite=formula=>this.rewriteCellReferences(formula,source.name,sheet.name,reference=>
        reference.qualified&&reference.sheet.toLowerCase()===source.name.toLowerCase()?{...reference,sheet:sheet.name}:null);
      for(const cell of Object.values(sheet.cells)){
        if(cell.f)cell.f=rewrite(cell.f);
        if(cell.emptyRowFormula?.formula)cell.emptyRowFormula.formula=rewrite(cell.emptyRowFormula.formula);
        if(clear){
          if(typeof cell.v==='number'&&!cell.f)cell.v=0;
          delete cell.note;
        }else if(cell.note)cell.note=this.rewriteNoteFormulas(cell.note,rewrite);
      }
      for(const rule of sheet.cf||[])if(rule.formula)rule.formula=rule.formula.map(rewrite);
      const ids=new Map();for(const cell of Object.values(sheet.cells))this.renewCardAreaId(cell,ids);
      for(const row of Object.values(sheet.rows||{}))if(row.cardAreas)for(const[old,id]of ids)if(row.cardAreas[old]){row.cardAreas[id]=row.cardAreas[old];delete row.cardAreas[old];}
      delete sheet.pendingCardConversion;
      this.data.sheets.push(sheet);this.data.active=this.data.sheets.length-1;this.linkYearBalances();
    }
    deleteSheet(sheet) {
      const sheets=this.data.sheets,index=sheets.indexOf(sheet),visible=s=>!s.hidden&&s.name!=='BDados';
      if(index<0||!visible(sheet))throw Error('A aba não está mais disponível.');
      const remaining=sheets.filter(entry=>entry!==sheet);
      if(!remaining.some(visible))throw Error('Mantenha pelo menos uma aba na pasta.');
      const updates=[];
      const {general:closingRow=4}=this.balanceRows(sheet);
      for(const other of remaining){
        const {general=4,monthly=5}=this.balanceRows(other);
        const dependency=formula=>{
          if(typeof formula!=='string'||!formula.includes('!'))return;
          this.rewriteCellReferences(formula,other.name,other.name,reference=>{
            if(reference.qualified&&reference.sheet.toLowerCase()===sheet.name.toLowerCase())
              throw Error('A aba '+other.name+' tem fórmulas ou anotações que usam '+sheet.name+'. Ajuste essas referências antes de apagar.');
            return null;
          });
        };
        for(const [address,cell] of Object.entries(other.cells)){
          const automatic=other.openingBalanceSource===sheet.name&&(address===ref(general,5)||address===ref(general,6));
          const column=automatic?coord(address)[1]:0;
          if(automatic&&cell.f===ref(monthly,column)+"+'"+sheet.name+"'!"+ref(closingRow,column+33)){
            const closing=Number(this.value(closingRow,column+33,sheet)||0);
            if(!Number.isFinite(closing))throw Error('O saldo de dezembro precisa estar válido antes de apagar a aba.');
            updates.push([cell,ref(monthly,column)+'+('+closing+')']);
          }else dependency(cell.f);
          dependency(cell.emptyRowFormula?.formula);
          if(cell.note?.includes('!'))for(const item of this.parseNotes(cell.note))dependency(item?.formula);
        }
        for(const rule of other.cf||[])for(const formula of rule.formula||[])dependency(formula);
      }
      for(const [cell,formula] of updates)cell.f=formula;
      for(const other of remaining)if(other.openingBalanceSource===sheet.name)delete other.openingBalanceSource;
      const active=this.sheet===sheet?(sheets.slice(index+1).find(visible)||remaining.findLast(visible)):this.sheet;
      this.data.sheets=remaining;
      this.data.active=remaining.indexOf(active);
      this.data.rules=this.data.rules.filter(rule=>rule.sheet!==sheet.name);
      this.reset();
    }
  }
  return {Book,coord,ref,col,range,money};
})();
if(typeof module!=='undefined')module.exports=Contas;
