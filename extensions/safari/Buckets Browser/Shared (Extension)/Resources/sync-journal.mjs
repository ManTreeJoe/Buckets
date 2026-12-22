// Offline change journal. No network calls occur until a project and account are connected.
export const emptyJournal=()=>({version:1,accountID:null,observed:{},pending:{},revisions:{},conflicts:[]});
export function documents(library){
 const result={};for(const kind of ['bucket','link'])library[kind==='bucket'?'buckets':'links'].forEach((item,position)=>{
  const payload=structuredClone(item);for(const key of ['previewTitle','previewDescription','previewImage','previewFetchedAt'])delete payload[key];
  for(const key of Object.keys(payload))if(payload[key]===null)delete payload[key];
  result[`${kind}/${item.id.toLowerCase()}`]={kind,id:item.id.toLowerCase(),payload,position};
 });return result;
}
export function canonical(value){if(Array.isArray(value))return JSON.stringify(value.map(v=>JSON.parse(canonical(v))));if(value&&typeof value==='object')return JSON.stringify(Object.fromEntries(Object.keys(value).sort().filter(k=>value[k]!==null&&value[k]!==undefined).map(k=>[k,JSON.parse(canonical(value[k]))])));return JSON.stringify(value);}
export function trackChanges(journal,library){
 const next=structuredClone(journal??emptyJournal()),current=documents(library);
 for(const key of new Set([...Object.keys(next.observed),...Object.keys(current)])){
  const before=next.observed[key],after=current[key];if(canonical(before??null)===canonical(after??null))continue;
  const previous=next.pending[key],document=after??before;
  next.pending[key]={...document,deleted:!after,operationID:crypto.randomUUID(),baseRevision:previous?.baseRevision??next.revisions[key]??0,restore:Boolean(after&&!before&&(next.revisions[key]??0)>0)};
 }
 next.observed=current;return next;
}
export function bindAccount(journal,userID){const next=structuredClone(journal);if(next.accountID&&next.accountID!==userID)throw Error('Sign out and explicitly choose which local library to use before switching sync accounts.');next.accountID=userID;return next;}
export function writeArguments(operation){return{p_kind:operation.kind,p_id:operation.id,p_payload:operation.payload,p_position:operation.position,p_deleted:operation.deleted,p_base_revision:operation.baseRevision,p_operation_id:operation.operationID,p_restore:operation.restore};}
export function acknowledge(journal,sent,response){
 const next=structuredClone(journal),row=response.item,key=`${row.kind}/${row.entity_id}`;
 next.revisions[key]=Math.max(next.revisions[key]??0,row.revision);
 const current=next.pending[key];
 if(current?.operationID===sent.operationID){delete next.pending[key];if(!response.accepted)next.conflicts.push({operation:sent,winner:row,recordedAt:Date.now()});}
 else if(current&&response.accepted)current.baseRevision=row.revision;
 // A response to an older in-flight operation must never clear a newer local edit.
 return next;
}
