'use strict';
const $ = id => document.getElementById(id);
const token=location.hash.slice(1)||sessionStorage.getItem('session');
history.replaceState(null,'','/');
if(token)sessionStorage.setItem('session',token);
let data, timer, last='', stopping=false, es=localStorage.getItem('lang')!=='en';
const chosen=new Set(), t=(a,b)=>es?a:b;
const notify=msg=>{clearTimeout(timer);$('toast').textContent=msg;$('toast').hidden=false;timer=setTimeout(()=>$('toast').hidden=true,6000)};
function el(tag,txt,cls=''){const x=document.createElement(tag);x.textContent=txt;x.className=cls;return x}
function button(text,fn,cls=''){const b=el('button',text,cls);b.type='button';b.onclick=fn;return b}
async function api(op,details={}){
 const r=await fetch('/api',{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body:JSON.stringify({op,...details})});
 if(!r.ok)throw Error();return r.json()
}
async function act(op,args,done){
 try{const result=await api(op,args);if(done)done(result);await refresh()}
 catch{notify(op==='probe'?t('Revisa la dirección, la red local y el firewall.','Check address, network and firewall.'):t('No se pudo completar. Comprueba conexión, permisos, espacio y transferencias activas.','Could not complete. Check connection, permissions, disk space and active transfers.'))}
}
function labels(){
 document.documentElement.lang=es?'es':'en';
 const copy={devices:['Mis dispositivos','My devices'],local:['Red local · Mac','Local network · Mac'],quit:['Salir','Quit'],title:['Mi historial','My history'],discover:['Buscar en esta red','Discover on this network'],guide:['Actívalo en ambos dispositivos. Selecciona el otro en cada pantalla y compara los códigos.','Enable on both devices. Select the other on each screen and compare the codes.'],help:['Si no aparece, introduce su dirección local arriba. Evita la wifi de invitados y permite el puerto TCP 46281 en tu red privada.','If missing, enter its local address above. Avoid guest Wi-Fi and allow TCP port 46281 on your private network.'],clear:['Vaciar historial local','Clear local history'],public:['Historial común','Shared history'],modified:['Incluir fecha de modificación','Include modification date'],select:['+ Adjuntar','+ Attach'],to:['Para','To'],lang:['EN','ES']};
 for(const [id,pair] of Object.entries(copy))$(id).textContent=t(...pair);
 $('search').placeholder=t('Buscar nota o archivo','Search notes or files');$('text').placeholder=t('Escribe una nota','Write a note');
 scope()
}
function scope(){
 $('privacy').textContent=$('shared').checked?t('Todos los equipos vinculados, incluso los futuros, verán texto y nombres. Solo los destinos podrán descargar.','All linked devices, including future devices, see text and names. Only recipients can download.'):t('Solo los destinos verán la entrada. Los archivos pueden incluir ubicación y otros metadatos.','Only recipients see this entry. Files may include location and other metadata.')
}
function link(p){
 if(p.id && confirm(p.name+'\n\n'+p.code+'\n\n'+t('Comprueba todos los grupos en ambos equipos. La vinculación permite acceder al historial común, también al anterior. ¿Coinciden?','Compare all groups on both devices. Linking grants access to shared history, including past entries. Do the codes match?')))act('trust',{id:p.id,code:p.code})
}
function targets(){
 $('targets').replaceChildren();
 for(const p of data.peers){
 const on=chosen.has(p.id);
 $('targets').append(button((on?'✓ ':'')+p.name,()=>{on?chosen.delete(p.id):chosen.add(p.id);targets()},on?'chosen':''))
 }
 $('submit').disabled=!data.busy && !chosen.size;
 $('submit').textContent=data.busy?t('Cancelar','Cancel'):t('Enviar','Send');
 $('select').disabled=data.busy;
}
function messages(force=false){
 const q=$('search').value.trim().toLowerCase();
 const items=data.messages.filter(m=>[m.name,m.body,...m.labels,...m.files.map(f=>f.name)].join(' ').toLowerCase().includes(q)).sort((a,b)=>a.time-b.time);
 const key=JSON.stringify([es,q,items,data.receipts,data.status,data.active,data.bytes,data.sending]);
 if(!force&&last===key)return;
 last=key;
 const box=$('history'),bottom=box.scrollHeight-box.scrollTop-box.clientHeight<55;
 box.replaceChildren();
 if(!items.length){
 const empty=el('div','','empty');
 empty.append(el('b',q?t('Sin resultados','No matches'):t('Tu chat de archivos','Your file chat')),el('p',q?'':data.peers.length?t('Elige uno o varios destinos y adjunta tus archivos.','Select one or more devices and attach files.'):t('Conecta el Mac y el teléfono a la misma wifi y activa la búsqueda en los dos.','Connect Mac and phone to the same Wi-Fi and enable discovery on both.')));
 box.append(empty)
 }
 for(const m of items){
 const id=m.from+':'+m.id,mine=m.from===data.self,card=el('article','',mine?'mine':''),status=data.status[id],size=m.files.reduce((sum,f)=>sum+f.size,0);
 const control=(op,txt,style)=>card.append(button(txt,()=>act(op,{id}),style));
 card.append(el('b',(mine?t('Yo','Me'):m.name)+t('  ·  Para ','  ·  To ')+m.labels.join(', ')));
 if(m.body)card.append(el('div',m.body));
 for(const f of m.files)card.append(el('div',f.name+'   ·   '+(f.size<1024?f.size+' B':f.size<1048576?Math.ceil(f.size/1024)+' KB':(f.size/1048576).toFixed(1)+' MB')));
 if(m.files.length){
 if(mine){
 m.to.forEach((target,i)=>{
 const ref=m.id+':'+target,s=data.receipts[ref],sent=data.sending[ref];
 card.append(el('small',m.labels[i]+' · '+(s==='done'?t('Recibido','Received'):s==='declined'?t('Rechazado','Declined'):status==='withdrawn'?t('Retirado','Withdrawn'):sent!=null?Math.round(100*sent)+'%':t('Pendiente','Pending'))))
 });
 if(status!=='withdrawn'&&m.to.some(p=>!data.receipts[m.id+':'+p]))control('withdraw',t('Retirar archivos','Withdraw files'))
 }else if(!m.to.includes(data.self))card.append(el('small',t('Solo historial','History only')));
 else if(data.active.includes(id))control('pause',t('Pausar','Pause')+' '+Math.floor(100*(data.bytes[id]||0)/Math.max(size,1))+'%');
 else if(status!=='done'){
 if(status==='failed'||status==='disk')card.append(el('small',t('Revisa la conexión con el origen y el espacio libre.','Check connectivity and free space.')));
 if(status==='declined')card.append(el('small',t('Rechazado','Declined')));
 control('accept',status&&status!=='declined'?t('Reintentar','Retry'):t('Aceptar en Trama','Accept in Trama'),'primary');
 if(status!=='declined')control('decline',t('Rechazar','Decline'))
 }
 if(mine||status==='done')control('export',t('Guardar en…','Save to…'))
 }
 card.append(el('small',new Date(m.time).toLocaleString(es?'es':'en',{dateStyle:'short',timeStyle:'short'})+' · '+(m.shared?t('Historial común','Shared history'):t('Solo destinos','Recipients only'))));
 box.append(card)
 }
 if(bottom||force)box.scrollTop=box.scrollHeight
}
let rendered='';
function render(){
 const snapshot=JSON.stringify([es,data.name,data.addresses,data.visible,data.peers,data.nearby,data.selected,data.busy]);
 if(snapshot!==rendered){
 rendered=snapshot;
 $('name').textContent=data.name+'  ✎';$('ips').textContent=data.addresses.join(' · ');$('visible').checked=data.visible;
 $('peers').replaceChildren();$('nearby').replaceChildren();$('files').replaceChildren();
 for(const id of chosen)if(!data.peers.some(p=>p.id===id))chosen.delete(id);
 for(const p of data.peers){
 const row=el('div','','peer'),desc=el('div',p.name);desc.append(el('br',''),el('small',p.online?t('● En línea','● Online'):t('○ Sin conexión o sin confirmar','○ Offline or unconfirmed')));
 row.append(desc,button(t('Desvincular','Unlink'),()=>{if(confirm(t('Se cortará el acceso futuro. Las copias existentes permanecen.','Blocks future access. Existing copies remain.')))act('unlink',{id:p.id})}));$('peers').append(row)
 }
 for(const p of data.nearby)$('nearby').append(button(p.name+' · '+p.host,()=>link(p)));
 for(const [id,name] of Object.entries(data.selected))$('files').append(button(name+' ×',()=>act('remove',{id})));
 targets()
 }
 messages()
}
async function refresh(){
 if(stopping)return;
 try{const state=await api('state');if(!data){es=state.es;$('shared').checked=state.shared;$('dates').checked=state.dates;labels()}data=state;render()}catch{notify(t('No hay conexión con Trama. Abre la aplicación del Mac.','Connection lost. Open Trama on your Mac.'))}
}
$('lang').onclick=()=>{es=!es;act('settings',{es});labels();render()};
$('visible').onchange=()=>act('visible',{on:$('visible').checked});
$('name').onclick=()=>{const name=prompt(t('Nombre del Mac','Mac name'),data.name);if(name)act('rename',{name})};
$('probe').onsubmit=e=>{e.preventDefault();act('probe',{ip:$('ip').value},link)};
$('select').onclick=()=>act('select');
$('search').oninput=()=>messages(true);
$('send').onsubmit=e=>{
 e.preventDefault();
 if(data.busy){act('cancel');return}
 if(!chosen.size||(!$('text').value.trim()&&!Object.keys(data.selected).length)){notify(t('Elige un destino y añade una nota o archivo.','Choose a recipient and add a note or file.'));return}
 const text=$('text').value;
 act('send',{to:[...chosen],text,shared:$('shared').checked,dates:$('dates').checked},()=>{if($('text').value===text)$('text').value='';$('search').value='';$('history').scrollTop=$('history').scrollHeight})
};
for(const id of ['dates','shared']){
 $(id).checked=localStorage.getItem(id)==='true';
 $(id).onchange=()=>{act('settings',{[id]:$(id).checked});scope()}
}
$('clear').onclick=()=>{if(confirm(t('¿Borrar todas las notas y copias internas de este Mac, incluso los envíos pendientes?','Delete all internal notes and files on this Mac, including pending sends?')))act('clear')};
$('quit').onclick=()=>act('quit',{},()=>{stopping=true;sessionStorage.removeItem('session');document.body.replaceChildren(el('p',t('Trama se ha cerrado. Puedes cerrar esta pestaña.','Trama has stopped. You can close this tab.')))});
labels();refresh();setInterval(refresh,1500);
