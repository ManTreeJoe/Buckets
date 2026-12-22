import {emptyJournal,trackChanges} from './sync-journal.mjs';
import {emptyLibrary,validateBackup,restoreTrash} from './model.mjs';
export const api=globalThis.browser??globalThis.chrome;
export async function load(){const {library}=await api.storage.local.get('library');return library?validateBackup(library):emptyLibrary();}
export async function trash(){return (await api.storage.local.get('trash')).trash??[];}
export async function update(change){
  return navigator.locks.request('buckets-library',async()=>{
    const before=await load(),result=change(before),next=result.library??result;
    const values={library:validateBackup(next)};
    if(result.entry)values.trash=[result.entry,...await trash()];
    const saved=(await api.storage.local.get('syncJournal')).syncJournal;
    values.syncJournal=trackChanges(saved??trackChanges(emptyJournal(),before),values.library);
    await api.storage.local.set(values);return{before,after:values.library,entry:result.entry};
  });
}
export async function restore(id){return navigator.locks.request('buckets-library',async()=>{
  const entries=await trash(),entry=entries.find(e=>e.id===id);if(!entry)throw Error('This item has already been restored.');
  const before=await load(),library=restoreTrash(before,entry),saved=(await api.storage.local.get('syncJournal')).syncJournal;
  await api.storage.local.set({library,trash:entries.filter(e=>e.id!==id),syncJournal:trackChanges(saved??trackChanges(emptyJournal(),before),library)});
});}
export function message(text,error=false){const node=document.querySelector('#status');node.textContent=text;node.classList.toggle('error',error);}
export function option(value,text){const node=document.createElement('option');node.value=value;node.textContent=text;return node;}
export async function theme(){const {appearance='system'}=await api.storage.local.get('appearance');document.documentElement.dataset.theme=appearance;return appearance;}
