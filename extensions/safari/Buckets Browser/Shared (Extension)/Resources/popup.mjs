import {addBucket,addLink,bucketColors,duplicate,paths,webURL} from './model.mjs';
import {api,load,update,message,option,theme} from './store.mjs';
const $=id=>document.getElementById(id); let busy=false;
$('color').replaceChildren(...bucketColors.map((color,index)=>option(String(index),color.name)));
$('library').onclick=()=>api.tabs.create({url:api.runtime.getURL('library.html')});
$('new-bucket').onclick=async()=>{try{const data=await load();$('parent').replaceChildren(option('','All buckets'),...paths(data).map(b=>option(b.id,b.path)));$('parent').value=$('bucket').value;$('bucket-dialog').showModal();$('bucket-name').focus();}catch(e){message(e.message,true)}};
$('cancel').onclick=()=>$('bucket-dialog').close();
$('bucket-form').onsubmit=async event=>{event.preventDefault();try{const result=await update(data=>addBucket(data,$('bucket-name').value,$('parent').value||null,Number($('color').value)));await refresh();$('bucket').value=result.after.buckets.at(-1).id;$('bucket-dialog').close();$('bucket-name').value='';}catch(e){message(e.message,true);$('bucket-dialog').close();}};
async function refresh() { const data=await load(), selected=$('bucket').value; $('bucket').replaceChildren(option('','The Spill'), ...paths(data).filter(b=>!b.archived).map(b=>option(b.id,b.path))); $('bucket').value=selected; if(!$('bucket').value)$('bucket').value=''; const match=(()=>{try{return duplicate(data,$('url').value)}catch{return null}})(); $('duplicate-row').hidden=!match; if(match)message(`Already saved: ${match.title}`); else message(''); }
$('url').addEventListener('input',()=>refresh().catch(e=>message(e.message,true)));
$('save-form').onsubmit=async event=>{event.preventDefault(); if(busy)return; busy=true; $('save').disabled=true; try { await update(data=>addLink(data,{url:$('url').value,title:$('title').value,note:$('note').value,tags:'',bucketID:$('bucket').value},$('keep-both').checked)); $('keep-both').checked=false; await refresh(); message('Saved in this browser.'); } catch(e){message(e.message,true)} finally{busy=false;$('save').disabled=false} };
try {await theme(); const [tab]=await api.tabs.query({active:true,currentWindow:true}); if(tab?.url){try{$('url').value=webURL(tab.url);$('title').value=tab.title??''}catch{message('This browser page cannot be saved. Paste a web link instead.')}} await refresh();}catch(e){message(`Could not open your library: ${e.message}`,true)}
api.storage.onChanged.addListener((changes,area)=>{if(area==='local'&&changes.library)refresh().catch(e=>message(e.message,true));});
