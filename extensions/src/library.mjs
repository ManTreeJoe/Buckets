import {createBucketMotion,recursiveCount} from './motion.mjs';
import {paths,addBucket,editBucket,bucketColors,bucketArtwork,merge,validateBackup,exportBackup,trashBucket,trashLink} from './model.mjs';
import {api,load,update,trash,restore,message,option,theme} from './store.mjs';
const $=id=>document.getElementById(id);
let data,editingID=null,pendingDelete=null,undo=null,undoAfter=null;
const bucketMotion=createBucketMotion($('buckets'));
function el(tag,text,className){const node=document.createElement(tag);if(text!=null)node.textContent=text;if(className)node.className=className;return node;}
function action(label,handler,className){const button=el('button',label,className);button.type='button';button.onclick=handler;return button;}
async function mutate(change){try{const result=await update(change);undo=result.entry?null:result.before;undoAfter=JSON.stringify(result.after);await render();return true;}catch(error){message(error.message,true);return false;}}
function showBucketDialog(bucket=null){
  editingID=bucket?.id??null;const selected=$('filter').value;
  $('bucket-dialog-title').textContent=bucket?'Edit bucket':'New bucket';
  $('bucket-name').value=bucket?.name??'';$('color').replaceChildren(...bucketColors.map((color,index)=>option(String(index),color.name)));if(bucket?.customColorHex){$('color').append(option('custom',`Custom #${bucket.customColorHex}`));$('color').value='custom';}else $('color').value=String(bucket?.color??0);
  const excluded=new Set(bucket?[bucket.id]:[]);let size=-1;
  while(size!==excluded.size){size=excluded.size;data.buckets.filter(b=>excluded.has(b.parentID)).forEach(b=>excluded.add(b.id));}
  $('parent').replaceChildren(option('','All buckets'),...paths(data).filter(b=>!excluded.has(b.id)).map(b=>option(b.id,b.path)));
  $('parent').value=bucket?(bucket.parentID??''):(selected==='*'?'':selected);
  $('bucket-submit').textContent=bucket?'Save bucket':'Create bucket';$('bucket-delete').hidden=!bucket;
  $('bucket-dialog').showModal();$('bucket-name').focus();
}
function askDelete(kind,item){
  pendingDelete={kind,id:item.id};
  $('delete-title').textContent=`Delete ${kind==='bucket'?'bucket':'link'}?`;
  $('delete-copy').textContent=kind==='bucket'?`“${item.name}” will go to Trash. Its links move to The Spill, and nested buckets move up one level. Nothing inside is deleted.`:`“${item.title}” will go to Trash. You can restore it later.`;
  $('delete-dialog').showModal();
}
$('add-bucket').onclick=()=>showBucketDialog();$('cancel').onclick=()=>$('bucket-dialog').close();
$('bucket-delete').onclick=()=>{const bucket=data.buckets.find(b=>b.id===editingID);$('bucket-dialog').close();if(bucket)askDelete('bucket',bucket);};
$('cancel-delete').onclick=()=>$('delete-dialog').close();
$('confirm-delete').onclick=async()=>{if(!pendingDelete)return;const {kind,id}=pendingDelete;$('confirm-delete').disabled=true;try{
  if(await mutate(current=>kind==='bucket'?trashBucket(current,id):trashLink(current,id))){$('delete-dialog').close();pendingDelete=null;message(`${kind==='bucket'?'Bucket':'Link'} moved to Trash. You can restore it below.`);}
}finally{$('confirm-delete').disabled=false;}};
$('bucket-form').onsubmit=async event=>{event.preventDefault();const fields={name:$('bucket-name').value,parentID:$('parent').value||null,color:$('color').value==='custom'?(data.buckets.find(b=>b.id===editingID)?.color??0):Number($('color').value),customColorHex:$('color').value==='custom'?data.buckets.find(b=>b.id===editingID)?.customColorHex:null};
 if(await mutate(current=>editingID?editBucket(current,editingID,fields):addBucket(current,fields.name,fields.parentID,fields.color))){$('bucket-dialog').close();message(editingID?'Bucket updated.':'Bucket created.');}
};
$('search').oninput=()=>render().catch(error=>message(error.message,true));$('filter').onchange=()=>render().catch(error=>message(error.message,true));
$('theme').onchange=async()=>{try{await api.storage.local.set({appearance:$('theme').value});await theme();}catch(error){message(error.message,true);}};
async function render(){
 data=await load();const all=paths(data),selected=$('filter').value,q=$('search').value.trim().toLowerCase();
 $('filter').replaceChildren(option('*','All links'),option('','The Spill'),...all.map(b=>option(b.id,b.path)));$('filter').value=[...$('filter').options].some(o=>o.value===selected)?selected:'*';
 const chosen=$('filter').value,descendants=new Set(chosen&&chosen!=='*'?[chosen]:[]);let size=-1;
 while(size!==descendants.size){size=descendants.size;data.buckets.filter(b=>descendants.has(b.parentID)).forEach(b=>descendants.add(b.id));}
 $('count').textContent=`${data.buckets.length} ${data.buckets.length===1?'bucket':'buckets'} / ${data.links.length} ${data.links.length===1?'link':'links'}`;
 $('buckets').replaceChildren();const movingBuckets=[];
 for(const bucket of all.filter(b=>!q||b.path.toLowerCase().includes(q))){
  const wrap=el('div',null,'bucket-wrap'),button=el('button',null,'bucket-tile'),img=el('img');
  button.setAttribute('aria-pressed',String(chosen===bucket.id));img.src=bucketArtwork(bucket);img.alt='';
  const count=recursiveCount(data,bucket.id);button.append(img,el('span',bucket.name),el('small',`${count} ${count===1?'link':'links'}`));
  button.onclick=()=>{$('filter').value=bucket.id;render().catch(error=>message(error.message,true));};
  const options=action('•••',()=>showBucketDialog(bucket),'bucket-options');options.setAttribute('aria-label',`Edit or delete ${bucket.name}`);
  wrap.append(button,options);$('buckets').append(wrap);movingBuckets.push({id:bucket.id,count,img,button});
 }
 bucketMotion.bind(movingBuckets);
 $('selected-bucket').replaceChildren();
 if(chosen&&chosen!=='*'){
  const bucket=data.buckets.find(b=>b.id===chosen);if(bucket){$('selected-bucket').append(el('h2',all.find(b=>b.id===chosen).path),action('Edit bucket',()=>showBucketDialog(bucket)),action('Delete bucket',()=>askDelete('bucket',bucket),'danger'));}
 }
 $('links').replaceChildren();const visible=data.links.filter(link=>(chosen==='*'||(chosen===''?!link.bucketID:descendants.has(link.bucketID)))&&(!q||[link.title,link.url,link.note,link.tags,all.find(b=>b.id===link.bucketID)?.path??''].join(' ').toLowerCase().includes(q)));
 if(!visible.length)$('links').append(el('p',q?'No matching links.':chosen==='*'?'Save a page using the Buckets toolbar button.':'No links in this bucket yet.','empty'));
 for(const link of visible){
  const card=el('article',null,'link-card'),anchor=el('a',link.title);anchor.href=link.url;anchor.target='_blank';anchor.rel='noopener noreferrer';card.append(el('small',new URL(link.url).hostname),el('br'),anchor);if(link.note)card.append(el('p',link.note));
  const actions=el('div',null,'actions');actions.append(el('span',all.find(b=>b.id===link.bucketID)?.path??'The Spill'),action(link.favorite?'★ Favorite':'☆ Favorite',()=>mutate(current=>({...current,links:current.links.map(l=>l.id===link.id?{...l,favorite:!l.favorite}:l)}))),action('Delete',()=>askDelete('link',link)));
  card.append(actions);$('links').append(card);
 }
 if(undo)$('links').append(action('Undo last change',async()=>{try{await update(current=>{if(JSON.stringify(current)!==undoAfter)throw Error('The library changed. Restore deleted items from Trash instead.');return undo;});undo=null;await render();message('Change undone.');}catch(error){message(error.message,true);}}));
 const entries=await trash();$('trash-count').textContent=String(entries.length);$('trash-items').replaceChildren();
 for(const entry of entries){const row=el('div',null,'trash-row');row.append(el('span',entry.name),action('Restore',async()=>{try{await restore(entry.id);undo=null;await render();message('Restored from Trash.');}catch(error){message(error.message,true);}}));$('trash-items').append(row);}
 if(!entries.length)$('trash-items').append(el('p','Nothing in Trash.','muted'));
}
$('export').onclick=async()=>{try{const bytes=exportBackup(await load());if(new Blob([bytes]).size>50_000_000)throw Error('This library exceeds the 50 MB backup limit.');const url=URL.createObjectURL(new Blob([bytes],{type:'application/json'})),anchor=el('a');anchor.href=url;anchor.download='Buckets-backup.json';document.body.append(anchor);anchor.click();anchor.remove();setTimeout(()=>URL.revokeObjectURL(url),60000);message('Backup export started.');}catch(error){message(error.message,true);}};
$('import').onchange=async event=>{const file=event.target.files[0];try{if(!file)return;if(file.size>50_000_000)throw Error('Choose a backup smaller than 50 MB.');const incoming=validateBackup(JSON.parse(await file.text()));if(!confirm(`Import ${incoming.buckets.length} buckets and ${incoming.links.length} links? Existing edits will be kept.`))return;if(await mutate(current=>merge(current,incoming)))message('Backup imported.');}catch(error){message(`Import failed: ${error.message}`,true);}finally{event.target.value='';}};
try{$('theme').value=await theme();await render();if(location.hash==='#new-bucket')showBucketDialog();}catch(error){message(`Could not open your library: ${error.message}`,true);}
api.storage.onChanged.addListener((changes,area)=>{if(area==='local'&&(changes.library||changes.trash))render().catch(error=>message(error.message,true));});
