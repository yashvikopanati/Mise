// Stands in for the claude.ai runtime: same calls, but everything is kept on this iPhone.
(()=>{
const post=(op,a={})=>webkit.messageHandlers.mise.postMessage({op,...a});
const store={},subs=new Set(),copy=x=>JSON.parse(JSON.stringify(x));
const ready=post('load').then(s=>{for(const[p,d]of JSON.parse(s))store[p]=d});
const snap=(path,d)=>({id:path.split('/').pop(),exists:!!d,data:()=>d&&copy(d),metadata:{fromCache:false,hasPendingWrites:false}});
const merge=(a,b)=>{for(const k in b)b[k]&&typeof b[k]==='object'&&!Array.isArray(b[k])&&a[k]&&typeof a[k]==='object'?merge(a[k],b[k]):a[k]=b[k];return a};
const fire=path=>{for(const s of[...subs])if(s.hits(path))s.go()};
const sub=(hits,go)=>{const s={hits,go};subs.add(s);ready.then(()=>subs.has(s)&&go(),e=>console.error(e));return()=>subs.delete(s)};
const write=async(path,d)=>{await ready;const v=copy(d);await post('put',{path,json:JSON.stringify(v)});store[path]=v;fire(path)};
const doc=path=>({id:path.split('/').pop(),
  set:d=>write(path,d),
  async update(d){await ready;if(!store[path])throw{code:'not_found'};return write(path,merge(copy(store[path]),copy(d)))},
  async get(){await ready;return snap(path,store[path])},
  async delete(){await ready;await post('delete',{path});delete store[path];fire(path)},
  onSnapshot:f=>sub(p=>p===path,()=>f(snap(path,store[path])))});
const col=(c,ok=()=>true)=>{const inside=p=>p.startsWith(c+'/')&&!p.slice(c.length+1).includes('/');return{
  doc:id=>doc(c+'/'+(id||Date.now().toString(36)+Math.random().toString(36).slice(2,12))),
  where:(k,op,v)=>col(c,d=>ok(d)&&(op==='>='?d[k]>=v:op==='=='?d[k]===v:true)),
  onSnapshot:f=>sub(inside,()=>f({docs:Object.keys(store).filter(p=>inside(p)&&ok(store[p])).map(p=>snap(p,store[p])),metadata:{fromCache:false}}))}};
const b64=b=>new Promise((r,x)=>{const f=new FileReader();f.onload=()=>r(f.result.slice(f.result.indexOf(',')+1));f.onerror=()=>x(f.error);f.readAsDataURL(b)});
const caps={db:{doc,collection:c=>col(c)},user:{id:async()=>'me'},assets:{upload:async b=>({id:await post('upload',{data:await b64(b)})}),delete:id=>post('removeBlob',{id})}};

// ---------- Claude ----------
const calls={};window.__ai=(id,kind,v)=>calls[id]?.(kind,v);
const wait=(ms,sig)=>new Promise((r,x)=>{const t=setTimeout(()=>{sig?.removeEventListener('abort',no);r()},ms),no=()=>{clearTimeout(t);x({code:'cancelled'})};sig?.addEventListener('abort',no,{once:true})});
const retry=(code,after)=>({code,retry:true,after:parseFloat(after)||0});
const httpErr=v=>{let e={};try{e=JSON.parse(v.body).error||{}}catch{}
  console.error('Claude',v.status,e.type,e.message);const m=String(e.message||'');
  if(v.status===401||v.status===403)return{code:'session_expired'};
  if(v.status===402||/credit balance|usage limits|spend limit/i.test(m)||e.details?.error_code==='enforced_spend_limit_reached')return{code:'sampling_disabled'};
  if(v.status===413||v.status===400&&/image/i.test(m))return{code:'image_rejected'};
  if(v.again==='false')return{code:v.status===429?'rate_limited':'upstream_error'};
  if(v.status===429)return retry('rate_limited',v.after);
  if(v.status>=500||v.status===408||v.status===409||v.again==='true')return retry('upstream_error',v.after);
  return{code:'upstream_error'}};
// one request; resolves to the finished message
const once=(body,sig,onText)=>new Promise((r,x)=>{
  const id=Math.random().toString(36).slice(2),blocks=[];let stop=null,ended=false,text='';
  const no=()=>{post('stop',{id});end(x,{code:'cancelled'})},end=(f,v)=>{if(!calls[id])return;delete calls[id];sig?.removeEventListener('abort',no);f(v)};
  if(sig?.aborted)return x({code:'cancelled'});sig?.addEventListener('abort',no,{once:true});
  const on=e=>{const b=blocks[e.index],d=e.delta;
    if(e.type==='content_block_start')blocks[e.index]={...e.content_block};
    else if(e.type==='content_block_delta'&&b){
      if(d.type==='text_delta'){b.text=(b.text||'')+d.text;text+=d.text;onText?.({text})}
      else if(d.type==='input_json_delta')b._j=(b._j||'')+d.partial_json;
      else if(d.type==='thinking_delta')b.thinking=(b.thinking||'')+d.thinking;
      else if(d.type==='signature_delta')b.signature=d.signature;
      else if(d.type==='citations_delta')(b.citations??=[]).push(d.citation)}
    else if(e.type==='content_block_stop'&&b&&'_j'in b){try{b.input=JSON.parse(b._j||'{}')}catch{}delete b._j}
    else if(e.type==='message_delta')stop=e.delta.stop_reason||stop;
    else if(e.type==='message_stop')ended=true;
    else if(e.type==='error')end(x,retry(e.error?.type==='rate_limit_error'?'rate_limited':'upstream_error'))};
  calls[id]=(kind,v)=>{
    if(kind==='data')for(const l of v){let e;try{e=JSON.parse(l)}catch{continue}on(e)}
    else if(kind==='http')end(x,httpErr(v));
    else if(kind==='cancelled')end(x,{code:'cancelled'});
    else if(kind==='offline')end(x,retry('upstream_error'));
    else if(kind==='end')ended?end(r,{content:blocks.filter(Boolean),stop}):end(x,retry('upstream_error'))};
  post('ask',{id,body:JSON.stringify(body)}).catch(()=>end(x,{code:'upstream_error'}))});
const send=async(body,sig,onText)=>{for(let n=0;;n++)try{return await once(body,sig,onText)}catch(e){if(!e.retry||n>=3)throw{code:e.code};await wait(Math.min(60,e.after||2**(n+1)+Math.random())*1000,sig)}};
async function run(prompt,o={}){
  const content=[];for(const b of o.images||[])content.push({type:'image',source:{type:'base64',media_type:b.type||'image/jpeg',data:await b64(b)}});
  content.push({type:'text',text:prompt});
  const messages=[{role:'user',content}],body={model:'claude-opus-5-6',max_tokens:32000,stream:true,fallbacks:'default',output_config:{effort:'medium'},messages};
  if(o.webSearch)body.tools=[{type:'web_search_20250305',name:'web_search',max_uses:5}];
  let m;for(let n=0;;n++){m=await send(body,o.signal,o.onText);if(m.stop!=='pause_turn'||n>=4)break;messages.push({role:'assistant',content:m.content})}
  if(m.stop==='refusal')throw{code:'refused'};
  const at=m.content.findLastIndex(b=>/_tool_result$/.test(b.type)),text=m.content.slice(at+1).filter(b=>b.type==='text').map(b=>b.text).join('').trim();
  if(!text)throw{code:'empty_completion'};
  return{text,cut:m.stop==='max_tokens'}}
const parse=t=>{for(const x of[t,t.replace(/^[\s\S]*?```(?:json)?\s*|\s*```[\s\S]*$/g,'')])try{return JSON.parse(x)}catch{}
  const a=t.search(/[\[{]/),b=Math.max(t.lastIndexOf('}'),t.lastIndexOf(']'));if(a>=0&&b>a)try{return JSON.parse(t.slice(a,b+1))}catch{}throw{code:'invalid_json'}};
const sample=async(p,o)=>({text:(await run(p,o)).text});
sample.limits=async()=>({images:{maxCount:10},webSearch:true});
sample.json=async(p,o)=>{for(let n=0;;n++){const m=await run(p,o);try{if(m.cut)throw{code:'invalid_json'};return parse(m.text)}catch(e){if(n)throw e}}};
const linked=post('ai').then(on=>{document.documentElement.classList.toggle('ai',on);return on},()=>false);
// the sound of a video as a small 16 kHz WAV, for the iPhone's own speech recognition
async function sound(file){
  if(file.size>4e8)return null;
  const a=await new OfflineAudioContext(1,1,16000).decodeAudioData(await file.arrayBuffer()),n=Math.min(a.length,16000*1200),d=new DataView(new ArrayBuffer(44+n*2)),ch=[...Array(a.numberOfChannels).keys()].map(i=>a.getChannelData(i));
  const w=(o,t)=>[...t].forEach((c,i)=>d.setUint8(o+i,c.charCodeAt(0)));
  w(0,'RIFF');d.setUint32(4,36+n*2,true);w(8,'WAVEfmt ');d.setUint32(16,16,true);d.setUint16(20,1,true);d.setUint16(22,1,true);d.setUint32(24,16000,true);d.setUint32(28,32000,true);d.setUint16(32,2,true);d.setUint16(34,16,true);w(36,'data');d.setUint32(40,n*2,true);
  let top=0;for(let i=0;i<n;i++){let v=0;for(const c of ch)v+=c[i];v/=ch.length;top=Math.max(top,Math.abs(v));d.setInt16(44+i*2,Math.max(-1,Math.min(1,v))*32767,true)}
  return top>.005?new Blob([d.buffer]):null}
window.claude={use:async n=>n==='sample'?await linked?sample:null:caps[n]||null};
const N=v=>{v=parseFloat(v);return isFinite(v)?v:null};
window.native={
  connect:async()=>{if(await post('connect'))location.reload()},
  disconnect:async()=>{await post('disconnect');location.reload()},
  awake:on=>{post('awake',{on}).catch(()=>{})},
  // [[seconds, words], ...]; an empty list just means the pictures have to be enough
  listen:async f=>{try{const w=await sound(f);return w?JSON.parse(await post('listen',{data:await b64(w)})):[]}catch(e){console.error('No sound',e);return[]}},
  // reads a recipe page the person pasted a link to: {title, about, data, text, photo}
  async page(url){const p=JSON.parse(await post('page',{url}));let photo=null;if(p.photo){const b=atob(p.photo),u=new Uint8Array(b.length);for(let i=0;i<b.length;i++)u[i]=b.charCodeAt(i);photo=new Blob([u])}return{title:p.title||'',about:p.about||'',data:p.data||'',text:p.text||'',photo}},
  // 'ok', or 'denied' when notifications are off for Mise
  notify:list=>post('notify',{list}),
  settings:()=>{post('settings').catch(()=>{})},
  scan:async()=>{const s=await post('scan');return s?JSON.parse(s):null},
  readBarcode:async f=>{const s=await post('readBarcode',{data:await b64(f)});return s?JSON.parse(s):null},
  async product(code){
    const s=await post('product',{code});if(!s)return null;const p=JSON.parse(s).product;if(!p)return null;
    const n=p.nutriments||{},ml=/ml|cl|fl/i.test(p.serving_size||p.quantity||'')&&!/\d\s*g\b/i.test(p.serving_size||'');
    let size=N(p.serving_quantity),serving=p.serving_size;if(!(size>0)){size=100;serving=(ml?'100 ml':'100 g')+' here, because the real serving size is not listed'}
    const at=k=>{const h=N(n[k+'_100g']),s=N(n[k+'_serving']);return h!=null?h*size/100:size!==100||p.serving_quantity?s:null};
    let kcal=at('energy-kcal');if(kcal==null){const kj=at('energy');if(kj!=null)kcal=kj/4.184}
    if(kcal==null)return null;
    const pack=N(p.product_quantity),r=v=>v==null?0:+v.toFixed(1);
    return{found:true,name:p.product_name||'Product',brand:(p.brands||'').split(',')[0].trim(),serving:serving||size+(ml?' ml':' g'),servingSize:size,base:ml?'ml':'g',servingsPerPack:pack>size?+(pack/size).toFixed(2):null,kcal:Math.round(kcal),protein:r(at('proteins')),carbs:r(at('carbohydrates')),fat:r(at('fat')),fiber:at('fiber')==null?null:r(at('fiber')),portions:[],sources:['https://world.openfoodfacts.org/product/'+code]}}};
})();
