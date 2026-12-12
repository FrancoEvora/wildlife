'use strict';
const $ = id => document.getElementById(id);
const total = 12;
const storeKey = 'sonda.measurements.v1';
const metricsFormat = new Intl.NumberFormat('pt-BR',{maximumFractionDigits:1});
const fmt = value => value == null ? '—' : metricsFormat.format(value);
const average = a => a.length ? a.reduce((x,y)=>x+y,0) / a.length : null;
function median(a) {
  if (!a.length) return null;
  const v = a.slice().sort((x,y)=>x-y), k = Math.floor(v.length/2);
  return v.length%2 ? v[k] : (v[k-1]+v[k])/2;
}
function metrics(points) {
  const replies=points.filter(Number.isFinite), deltas=[];
  for(let i=1;i<points.length;i++) if(Number.isFinite(points[i]) && Number.isFinite(points[i-1])) deltas.push(Math.abs(points[i]-points[i-1]));
  return {rtt:median(replies),jitter:average(deltas),loss:points.length?100*(points.length-replies.length)/points.length:null,ok:replies.length};
}
function csvRows(text,separator) {
  const rows=[], row=[];
  let field='', quoted=false;
  const endField=()=>{row.push(field.trim());field='';};
  const endLine=()=>{endField();if(row.some(Boolean))rows.push(row.slice());row.length=0;};
  for(let i=0;i<text.length;i++) {
    const c=text[i];
    if(quoted && c==='"' && text[i+1]==='"'){field+='"';i++;continue;}
    if(c==='"' && (quoted || !field.trim())){quoted=!quoted;continue;}
    if(!quoted && c===separator){endField();continue;}
    if(!quoted && (c==='\n' || c==='\r')){if(c==='\r' && text[i+1]==='\n')i++;endLine();continue;}
    field+=c;
  }
  if(quoted)throw Error('Uma das linhas contém aspas sem fechamento.');
  endLine();return rows;
}
function parseScan(text) {
  if(text.length>4*1024*1024)throw Error('Use uma varredura de até 4 MB.');
  text=text.replace(/^\uFEFF/,'').trim();
  if(!text)throw Error('Cole os dados copiados do AirPort.');
  const first=text.split(/[\r\n]/,1)[0];
  const sep=first.includes(';') && !first.includes(',')?';':first.includes('\t') && !first.includes(',')?'\t':',';
  const rows=csvRows(text,sep), groups=new Map();
  let idx={ssid:0,bssid:1,rssi:2,channel:3}, skipped=0;
  for(const row of rows) {
    const keys=row.map(s=>s.toLowerCase().replace(/[^a-z]/g,''));
    if(keys.includes('rssi') && keys.includes('ssid')){
      idx={ssid:keys.indexOf('ssid'),bssid:keys.findIndex(k=>['bss','bssid'].includes(k)),rssi:keys.indexOf('rssi'),channel:keys.findIndex(k=>['channel','canal'].includes(k))};continue;
    }
    const bssid=(row[idx.bssid]||'').replaceAll('-',':').toUpperCase();
    const val=(row[idx.rssi]||'').replace(/\s*dBm$/i,'').replace('−','-').trim();
    const channel=(row[idx.channel]||'').trim();
    if(!/^(?:[0-9A-F]{2}:){5}[0-9A-F]{2}$/.test(bssid) || !/^-\d{1,3}$/.test(val) || +val < -127 || +val > -1 || !/^\d{1,3}$/.test(channel) || +channel<1 || +channel>233){skipped++;continue;}
    let g=groups.get(bssid);
    if(!g){g={bssid,ssid:row[idx.ssid]||'Rede oculta',values:[],channels:new Set()};groups.set(bssid,g);}
    g.values.push(+val);g.channels.add(+channel);
  }
  if(!groups.size)throw Error('Nenhuma leitura válida. Confira se o CSV contém SSID, BSSID, RSSI e canal.');
  const aps=[...groups.values()].map(g=>({ssid:g.ssid,bssid:g.bssid,dbm:median(g.values),channels:[...g.channels].sort((a,b)=>a-b),count:g.values.length,min:g.values.reduce((a,b)=>Math.min(a,b),0),max:g.values.reduce((a,b)=>Math.max(a,b),-128)})).sort((a,b)=>b.dbm-a.dbm || a.bssid.localeCompare(b.bssid));
  return {aps,skipped};
}
let last={wifi:-1,status:'idle',router:'',points:[],seq:0}, scan=null, savedPing=null, savedRadio=new Set(), pendingDelete=null;
function emptyRadar(){return {slots:[null,null,null,null],id:''};}
let radar=emptyRadar();
let entries=[], storageError=false;
const nativeStore=Boolean(window.webkit?.messageHandlers?.meter);
let historyReady=!nativeStore;
function acceptHistory(raw) {
  if(raw?.version===2){
    if(Array.isArray(raw.radar?.slots) && raw.radar.slots.length===4)radar=raw.radar;
    raw=raw.entries;
  }
  if(!Array.isArray(raw))throw Error('Formato de histórico inválido');
  entries=raw.filter(e=>e && typeof e.name==='string' && ((e.type==='ping' && Array.isArray(e.points)) || (e.type==='rf' && Array.isArray(e.channels))));
}
window.sondaHistory=encoded=>{
  try{
    const bytes=Uint8Array.from(atob(encoded),c=>c.charCodeAt(0));
    acceptHistory(JSON.parse(new TextDecoder().decode(bytes)));historyReady=true;restoreRadar();
    if(!$('panel-historico').hidden)renderHistory();
  }catch{storageError=true;toast('Não foi possível abrir o histórico.');}
};
if(!nativeStore)try{acceptHistory(JSON.parse(localStorage.getItem(storeKey)||'[]'));}catch{storageError=true;}
function persist(next, radarState=radar){
  if(storageError || !historyReady){toast('Histórico indisponível. Abra o aplicativo novamente.');return false;}
  try{
    const serialized=JSON.stringify({version:2,entries:next,radar:radarState});
    if(nativeStore)bridge('save|'+serialized);else localStorage.setItem(storeKey,serialized);
    entries=next;return true;
  }catch{toast('Não foi possível salvar no iPhone.');return false;}
}
function bridge(action){const b=window.webkit?.messageHandlers?.meter;if(b)b.postMessage(action);}
function tab(name){
  document.querySelectorAll('[data-tab]').forEach(b=>{if(b.dataset.tab===name)b.setAttribute('aria-current','page');else b.removeAttribute('aria-current');});
  for(const n of ['medir','sinal','radar','historico'])$('panel-'+n).hidden=n!==name;
  if(name==='historico')renderHistory();
  if(name==='radar'){confirmClear=false;drawRadar();}
  window.scrollTo(0,0);
}
let toastTimer;
function toast(message){clearTimeout(toastTimer);$('toast').textContent=message;toastTimer=setTimeout(()=>$('toast').textContent='',3200);}
function plot(points){
  const chart=$('chart'), ns='http://www.w3.org/2000/svg', svg=document.createElementNS(ns,'svg');
  svg.setAttribute('viewBox','0 0 300 64');svg.setAttribute('preserveAspectRatio','none');svg.setAttribute('aria-hidden','true');
  const ceil=Math.max(10,...points.filter(Number.isFinite));
  const y=v=>57-(v/ceil)*50, x=i=>5+i*290/(total-1);
  const shape=(tag,attrs)=>{const e=document.createElementNS(ns,tag);for(const [k,v] of Object.entries(attrs))e.setAttribute(k,v);svg.append(e);};
  points.forEach((v,i)=>{
    if(v==null){shape('path',{d:'M'+(x(i)-2)+' 57l4 4m0 -4l-4 4',stroke:'#ffbf77','stroke-width':2});return;}
    if(i && points[i-1]!=null)shape('line',{x1:x(i-1),y1:y(points[i-1]),x2:x(i),y2:y(v),stroke:'#b7ef74','stroke-width':2});
    shape('circle',{cx:x(i),cy:y(v),r:2.5,fill:'#d4fd98'});
  });
  chart.replaceChildren(svg);chart.setAttribute('aria-label',points.length?'Tempos de resposta em milissegundos: '+points.map(v=>v==null?'sem resposta':fmt(v)).join(', '):'Aguardando amostras');
  $('scale').textContent=points.some(Number.isFinite)?'ESCALA 0–'+fmt(ceil)+' ms':'12 ENVIOS';
}
const messages={changed:'A rota Wi-Fi mudou durante o teste. Faça uma nova medição.',permission:'Permita Rede Local para o Sonda nos Ajustes do iPhone e repita o teste.',route:'O roteador não está acessível. Confira a permissão de Rede Local e tente novamente.',gateway:'O iPhone não informou um roteador nesta rede Wi-Fi.',wifi:'Conecte o iPhone ao Wi-Fi para medir.',paused:'Teste interrompido enquanto o aplicativo estava em segundo plano.'};
window.sondaUpdate = s=>{
  const previous=last;last=s;
  const m=metrics(s.points), running=s.status==='running', done=s.status==='done', available=s.wifi===1 && Boolean(s.router);
  $('wifi').className='badge'+(s.wifi===1?' on':'');$('wifi').lastChild.textContent=s.wifi===1?'Wi-Fi conectado':s.wifi===0?'Sem Wi-Fi':'Verificando';
  $('latency').textContent=fmt(m.rtt);$('jitter').textContent=m.jitter==null?'—':fmt(m.jitter)+' ms';$('loss').textContent=m.loss==null?'—':fmt(m.loss)+'%';
  $('progress').textContent=s.points.length+' / '+total;
  $('verdict').textContent=running?'Medindo…':done?(m.ok===0?'Sem resposta do roteador':m.ok<total?'Houve envios sem resposta':'Todos os envios respondidos'):s.status==='error'?'Medição interrompida':'Aguardando medição';
  $('measure').textContent=running?'Interromper':done?'Medir novamente':'Iniciar medição';
  $('measure').disabled=!running && !available;
  $('connection').textContent=(s.status==='error' && messages[s.error]) || (done && !m.ok ? 'O roteador pode ignorar ping. Confira a permissão de Rede Local e repita perto do equipamento.' : available ? 'Roteador '+s.router+' · 12 envios pela rede local.' : s.wifi===1 ? messages.gateway : s.wifi===0 ? messages.wifi : 'Procurando a rota Wi-Fi…');
  $('savePingBox').hidden=!done || savedPing===s.seq;
  if(previous.seq!==s.seq || previous.points.length!==s.points.length || s.status==='idle')plot(s.points);
};
function importText(value){
  try{
    const next=parseScan(value);scan=next.aps;savedRadio=new Set();$('ap').replaceChildren();
    scan.forEach((g,i)=>{const opt=document.createElement('option');opt.value=i;opt.textContent=g.ssid+' · '+g.bssid;$('ap').append(opt);});
    $('scan').hidden=false;$('pasteGroup').hidden=true;$('pasteToggle').setAttribute('aria-expanded','false');$('csvText').value='';
    $('importMsg').textContent=scan.length+' ponto(s) de acesso · '+scan.reduce((s,g)=>s+g.count,0)+' leitura(s)'+(next.skipped?' · '+next.skipped+' linha(s) ignorada(s).':'.');
    showRadio();
  }catch(e){scan=null;$('scan').hidden=true;$('importMsg').textContent=e.message;}
}
function showRadio(){
  const g=scan?.[+$('ap').value];if(!g)return;
  $('dbm').textContent=fmt(g.dbm);$('chan').textContent=(g.channels.length===1?'CANAL ':'CANAIS ')+g.channels.join(' / ');
  $('quality').textContent=g.dbm>=-55?'Sinal forte':g.dbm>=-67?'Sinal bom':g.dbm>=-75?'Sinal moderado':'Sinal fraco';
  $('powerbar').style.width=Math.max(0,Math.min(100,(g.dbm+100)*100/70))+'%';
  $('scanRange').textContent=g.count+' leitura(s) · de '+fmt(g.min)+' a '+fmt(g.max)+' dBm · '+g.bssid;
  $('saveRf').disabled=savedRadio.has(g.bssid);$('saveRf').textContent=savedRadio.has(g.bssid)?'Salvo':'Salvar';
}
function save(type){
  const input=$(type==='ping'?'pingName':'rfName'),name=input.value.trim();
  if(!name){input.focus();toast('Informe o nome do ambiente.');return;}
  const record={name,type,id:Date.now().toString(36)+Math.random().toString(36).slice(2,8),date:new Date().toISOString()};
  if(type==='ping'){
    if(last.status!=='done' || savedPing===last.seq)return;
    Object.assign(record,{router:last.router,points:last.points.slice()});
  } else {
    const g=scan?.[+$('ap').value];if(!g || savedRadio.has(g.bssid))return;
    Object.assign(record,g);
  }
  if(!persist([record,...entries]))return;
  if(type==='ping'){savedPing=last.seq;$('savePingBox').hidden=true;}else{savedRadio.add(record.bssid);showRadio();}
  toast('Medição salva em '+name+'.');
}
function el(tag,cl,text){const node=document.createElement(tag);if(cl)node.className=cl;if(text!=null)node.textContent=text;return node;}
function renderHistory(){
  const root=$('records');root.replaceChildren();$('empty').hidden=entries.length>0;
  for(const e of entries){
    const card=el('article','card record'), top=el('div','recordTop');
    top.append(el('small','',e.type==='rf'?'Potência do sinal':'Resposta do roteador'));
    const remove=el('button','',pendingDelete===e.id?'Confirmar exclusão':'Excluir');remove.setAttribute('aria-label',remove.textContent+' · '+e.name);
    remove.onclick=()=>{if(pendingDelete===e.id){if(persist(entries.filter(r=>r.id!==e.id)))toast('Medição excluída.');pendingDelete=null;}else pendingDelete=e.id;renderHistory();};top.append(remove);
    const title=el('h2','',e.name);card.append(top,title);
    if(e.type==='rf'){card.append(el('strong','',fmt(e.dbm)+' dBm'),el('p','',e.ssid+' · canal '+e.channels.join(' / ')),el('div','recordFoot',e.bssid+' · '+e.count+' leitura(s)'));}
    else{const m=metrics(e.points);card.append(el('strong','',m.rtt==null?'Sem resposta':fmt(m.rtt)+' ms'),el('p','',fmt(m.loss)+'% sem resposta · variação '+(m.jitter==null?'indisponível':fmt(m.jitter)+' ms')),el('div','recordFoot','Roteador '+e.router));}
    card.append(el('div','recordFoot',new Date(e.date).toLocaleString('pt-BR',{dateStyle:'short',timeStyle:'short'})));root.append(card);
  }
}
document.querySelectorAll('[data-tab]').forEach(b=>b.onclick=()=>{pendingDelete=null;tab(b.dataset.tab);});
$('measure').onclick=()=>bridge(last.status==='running'?'stop':'start');
$('savePing').onclick=()=>save('ping');$('saveRf').onclick=()=>save('rf');$('ap').onchange=showRadio;
$('pick').onclick=()=>$('file').click();
$('file').onchange=async e=>{const f=e.target.files[0];if(!f)return;try{if(f.size>4*1024*1024)throw Error('Use um arquivo de até 4 MB.');importText(await f.text());}catch(err){scan=null;$('scan').hidden=true;$('importMsg').textContent=err.message;}e.target.value='';};
$('pasteToggle').onclick=()=>{const open=$('pasteGroup').hidden;$('pasteGroup').hidden=!open;$('pasteToggle').setAttribute('aria-expanded',String(open));if(open)$('csvText').focus();};
$('parse').onclick=()=>importText($('csvText').value);
document.addEventListener('visibilitychange',()=>{if(!document.hidden)bridge('state');});
const sides=['Frente','Direita','Atrás','Esquerda'];
const bearings=['À frente','À frente e à direita','À direita','Atrás e à direita','Atrás','Atrás e à esquerda','À esquerda','À frente e à esquerda'];
let position=0,confirmClear=false;
function estimate(samples){
  const [front,right,back,left]=samples;
  const dx=right.dbm-left.dbm,dy=front.dbm-back.dbm;
  const spread=Math.max(...samples.map(g=>g.max-g.min));
  const threshold=Math.max(5,spread);
  if(Math.max(Math.abs(dx),Math.abs(dy))<threshold)return null;
  const degrees=(Math.atan2(dx,dy)*180/Math.PI+360)%360;
  return {degrees,label:bearings[Math.round(degrees/45)%8]};
}
function choosePosition(index){
  position=index;
  $('rEditor').hidden=true;
  $('rText').value='';
  $('rFeedback').textContent='';
  confirmClear=false;
  drawRadar();
}
function drawRadar(){
  const filled=radar.slots.filter(Boolean);
  const byId=new Map();
  for(const slot of filled){
    for(const g of slot.aps){
      const ap=byId.get(g.bssid)||{...g,seen:0};
      ap.seen++;
      byId.set(g.bssid,ap);
    }
  }
  const options=[...byId.values()].sort((a,b)=>b.seen-a.seen||b.dbm-a.dbm);
  const selected=byId.get(radar.id)||options[0];
  $('targetBox').hidden=!selected;
  $('target').replaceChildren();
  for(const g of options){
    const opt=el('option','',g.ssid+' · '+g.bssid.slice(-5)+' · '+g.seen+'/4');
    opt.value=g.bssid;
    opt.selected=g===selected;
    $('target').append(opt);
  }
  $('targetId').textContent=selected?'BSSID '+selected.bssid:'';
  $('rCount').textContent=filled.length+' / 4';
  const samples=radar.slots.map(slot=>slot?.aps.find(g=>g.bssid===selected?.bssid));
  $('directions').replaceChildren();
  sides.forEach((side,i)=>{
    const button=el('button','',side);
    const value=samples[i];
    button.append(el('strong','',value?fmt(value.dbm)+' dBm':radar.slots[i]?'Ausente':'+'));
    button.setAttribute('aria-pressed',String(position===i));
    button.onclick=()=>choosePosition(i);
    $('directions').append(button);
  });
  const missing=sides.filter((_,i)=>!samples[i]);
  const direction=missing.length?null:estimate(samples);
  $('arrow').setAttribute('visibility',direction?'visible':'hidden');
  if(direction){
    $('arrow').setAttribute('transform','rotate('+direction.degrees+' 150 150)');
    $('rResult').textContent=direction.label;
    $('rDetail').textContent='Direção aproximada a partir do centro. A seta aponta para onde o sinal aumenta. Paredes e reflexos podem desviar a indicação.';
  }else if(missing.length){
    $('rResult').textContent=filled.length===4?'Ponto de acesso ausente':'Complete os quatro pontos';
    $('rDetail').textContent=filled.length?'Falta uma leitura deste BSSID em '+missing.join(', ')+'.':'Comece pela frente ou toque em outra posição. O centro do radar é o ponto de partida.';
  }else{
    $('rResult').textContent='Direção inconclusiva';
    $('rDetail').textContent='O contraste entre lados opostos é pequeno diante da variação do sinal. Repita as quatro buscas um pouco mais longe do centro.';
  }
  $('captureTitle').textContent=(radar.slots[position]?'Refazer · ':'Medir · ')+sides[position];
  $('rClear').hidden=!filled.length;
  $('rClear').textContent=confirmClear?'Confirmar remoção dos pontos':'Reiniciar radar';
}
function fingerprint(text){
  let hash=2166136261;
  for(const c of text.trim().replace(/\r/g,''))hash=Math.imul(hash^c.charCodeAt(0),16777619);
  return hash>>>0;
}
function saveRadar(next){
  if(!persist(entries,next))return false;
  radar=next;
  return true;
}
function registerScan(text,index){
  try{
    const {aps,skipped}=parseScan(text);
    const key=fingerprint(text);
    if(radar.slots.some((slot,i)=>i!==index && slot?.key===key))throw Error('Essa varredura já foi usada em outro ponto. Faça uma nova busca aqui.');
    const slots=radar.slots.slice();
    slots[index]={key,aps};
    if(!saveRadar({slots,id:radar.id}))return;
    const next=slots.findIndex(s=>!s);
    choosePosition(next<0?index:next);
    $('rFeedback').textContent=sides[index]+' registrada.'+(skipped?' Linhas ignoradas: '+skipped+'.':'');
  }catch(e){$('rFeedback').textContent=e.message;}
}
$('target').onchange=()=>{
  saveRadar({...radar,id:$('target').value});
  drawRadar();
};
$('rOpen').onclick=()=>$('rFile').click();
$('rFile').onchange=async e=>{
  const file=e.target.files[0];
  if(!file)return;
  const index=position,previous=radar;
  try{
    if(file.size>4194304)throw Error('Use um arquivo de até 4 MB.');
    const text=await file.text();
    if(previous===radar && position===index)registerScan(text,index);
  }catch(e){$('rFeedback').textContent=e.message;}
  finally{e.target.value='';}
};
$('rPaste').onclick=()=>{
  $('rEditor').hidden=!$('rEditor').hidden;
  if(!$('rEditor').hidden)$('rText').focus();
};
$('rCommit').onclick=()=>registerScan($('rText').value,position);
$('rClear').onclick=()=>{
  if(!confirmClear){confirmClear=true;drawRadar();return;}
  if(saveRadar(emptyRadar()))choosePosition(0);
};
function restoreRadar(){
  const first=radar.slots.findIndex(slot=>!slot);
  choosePosition(first<0?0:first);
}
restoreRadar();

plot([]);bridge('history');bridge('state');
