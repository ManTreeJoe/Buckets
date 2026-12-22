export const emptyLibrary = () => ({buckets: [], links: []});
export function webURL(value) {
  let url; try { url = new URL(value); } catch { throw Error('Enter a complete web address, starting with https://.'); }
  if (!['https:', 'http:'].includes(url.protocol)) throw Error('Only http and https links can be saved.');
  return url.href;
}
export function canonicalURL(value) {
  const url = new URL(webURL(value)); url.hash = '';
  for (const key of [...url.searchParams.keys()]) if (/^utm_/i.test(key) || /^(fbclid|gclid)$/i.test(key)) url.searchParams.delete(key);
  url.searchParams.sort(); return url.href;
}
export const duplicate = (library, url) => library.links.find(link => canonicalURL(link.url) === canonicalURL(url));
export function paths(library) {
  const result = [];
  function visit(parent, prefix) { for (const bucket of library.buckets.filter(b => (b.parentID ?? null) === parent)) { const path = [...prefix, bucket.name]; result.push({...bucket, path: path.join(' / ')}); visit(bucket.id, path); } }
  visit(null, []); return result;
}
export function validateBackup(input) {
  if (input.version !== undefined && input.version !== 1) throw Error('This backup version is not supported.');
  const data = input.version === 1 ? input.library : input;
  if (!data || !Array.isArray(data.buckets) || !Array.isArray(data.links)) throw Error('Choose a Buckets JSON backup.');
  const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
  const buckets = new Map(), ids = new Set();
  for (const b of data.buckets) {
    if (!b || !uuid.test(b.id) || buckets.has(b.id.toLowerCase()) || typeof b.name !== 'string' || !b.name.trim() || typeof b.symbol !== 'string' || !Number.isInteger(b.color)) throw Error('The backup contains an invalid bucket.');
    buckets.set(b.id.toLowerCase(), b);
  }
  for (const b of data.buckets) {
    const seen = new Set([b.id.toLowerCase()]); let parent = b.parentID;
    while (parent != null) { const key = String(parent).toLowerCase(); if (!buckets.has(key) || seen.has(key)) throw Error('The backup has missing or circular bucket folders.'); seen.add(key); parent = buckets.get(key).parentID; }
  }
  for (const l of data.links) {
    if (!l || !uuid.test(l.id) || ids.has(l.id.toLowerCase()) || typeof l.title !== 'string' || typeof l.url !== 'string' || typeof l.note !== 'string' || typeof l.tags !== 'string' || typeof l.favorite !== 'boolean' || !Number.isFinite(l.createdAt) || (l.bucketID != null && !buckets.has(String(l.bucketID).toLowerCase()))) throw Error('The backup contains an invalid link.');
    webURL(l.url); ids.add(l.id.toLowerCase());
  }
  // UUID strings are case-insensitive in Swift. Normalize references for JS, too.
  return {buckets: data.buckets.map(b => ({...b, id:b.id.toLowerCase(), parentID:b.parentID?.toLowerCase() ?? null})), links:data.links.map(l => ({...l, id:l.id.toLowerCase(), bucketID:l.bucketID?.toLowerCase() ?? null}))};
}
export function merge(current, incoming) {
  const bucketIDs = new Set(current.buckets.map(b => b.id)); const linkIDs = new Set(current.links.map(l => l.id));
  // Existing edits win, matching the app's import behavior. Validate the combined hierarchy.
  return validateBackup({buckets:[...current.buckets, ...incoming.buckets.filter(b => !bucketIDs.has(b.id))], links:[...current.links, ...incoming.links.filter(l => !linkIDs.has(l.id))]});
}
export function addLink(library, fields, keepBoth = false) {
  const url = webURL(fields.url);
  if (fields.bucketID && !library.buckets.some(b => b.id === fields.bucketID)) throw Error('Choose an existing bucket.');
  if (!keepBoth && duplicate(library, url)) throw Error('This link is already saved. Choose Keep another copy to save it again.');
  return {...library, links:[{id:crypto.randomUUID(), title:fields.title.trim() || new URL(url).hostname, url, note:fields.note.trim(), tags:fields.tags.trim(), bucketID:fields.bucketID || null, favorite:false, createdAt:Date.now()/1000 - 978307200}, ...library.links]};
}
export function addBucket(library, name, parentID = null, color = 0) {
  if (!name.trim()) throw Error('Give the bucket a name.');
  if (parentID && !library.buckets.some(b => b.id === parentID)) throw Error('Choose an existing parent bucket.');
  return {...library, buckets:[...library.buckets, {id:crypto.randomUUID(), name:name.trim().slice(0,80), symbol:'bucket', color, parentID, style:'Plain', archived:false}]};
}
export function deleteBucket(library, id) {
  const bucket = library.buckets.find(b => b.id === id); if (!bucket) return library;
  return {buckets:library.buckets.filter(b => b.id !== id).map(b => b.parentID === id ? {...b,parentID:bucket.parentID ?? null} : b), links:library.links.map(l => l.bucketID === id ? {...l,bucketID:null} : l)};
}
export function exportBackup(library) { return JSON.stringify({version:1, library}, null, 2); }

export function editBucket(library,id,fields) {
  const current=library.buckets.find(b=>b.id===id);
  if(!current)throw Error('This bucket no longer exists.');
  if(!fields.name.trim())throw Error('Give the bucket a name.');
  const next={...library,buckets:library.buckets.map(b=>b.id===id?{...b,...fields,name:fields.name.trim().slice(0,80)}:b)};
  return validateBackup(next);
}
export function trashBucket(library,id) {
  const bucket=library.buckets.find(b=>b.id===id);
  if(!bucket)throw Error('This bucket no longer exists.');
  return {library:deleteBucket(library,id),entry:{id:crypto.randomUUID(),name:bucket.name,deletedAt:Date.now(),buckets:[bucket],links:[],memberships:library.links.filter(l=>l.bucketID===id).map(l=>({id:l.id,bucketID:id})),children:library.buckets.filter(b=>b.parentID===id).map(b=>({id:b.id,parentID:id,promotedTo:bucket.parentID??null}))}};
}
export function trashLink(library,id) {
  const link=library.links.find(l=>l.id===id);if(!link)throw Error('This link no longer exists.');
  return {library:{...library,links:library.links.filter(l=>l.id!==id)},entry:{id:crypto.randomUUID(),name:link.title,deletedAt:Date.now(),buckets:[],links:[link],memberships:[],children:[]}};
}
export function restoreTrash(library,entry) {
  let result=structuredClone(library);
  for(const b of entry.buckets)if(!result.buckets.some(x=>x.id===b.id))result.buckets.push({...b,parentID:result.buckets.some(x=>x.id===b.parentID)?b.parentID:null});
  for(const l of entry.links)if(!result.links.some(x=>x.id===l.id))result.links.unshift({...l,bucketID:result.buckets.some(b=>b.id===l.bucketID)?l.bucketID:null});
  for(const membership of entry.memberships){const link=result.links.find(l=>l.id===membership.id);if(link&&!link.bucketID&&result.buckets.some(b=>b.id===membership.bucketID))link.bucketID=membership.bucketID;}
  for(const child of entry.children){const bucket=result.buckets.find(b=>b.id===child.id);if(bucket&&(bucket.parentID??null)===child.promotedTo&&result.buckets.some(b=>b.id===child.parentID))bucket.parentID=child.parentID;}
  return validateBackup(result);
}

export const bucketColors=[{"name": "Green", "hex": "#388c57"}, {"name": "Olive", "hex": "#bfc9b0"}, {"name": "Steel", "hex": "#abbec7"}, {"name": "Yellow", "hex": "#e6ba4a"}, {"name": "Blue", "hex": "#4f7aba"}, {"name": "Teal", "hex": "#389692"}, {"name": "Purple", "hex": "#8f70b0"}, {"name": "Coral", "hex": "#c96e5c"}, {"name": "Pink", "hex": "#c285a3"}, {"name": "Brown", "hex": "#8f6e4f"}, {"name": "Charcoal", "hex": "#616b61"}, {"name": "Red", "hex": "#bf3b3b"}, {"name": "Orange", "hex": "#e67a33"}, {"name": "Cream", "hex": "#e8e0b8"}, {"name": "Mint", "hex": "#8cc9a8"}, {"name": "Lilac", "hex": "#baa6d6"}, {"name": "Navy", "hex": "#3b4f78"}, {"name": "Rose", "hex": "#d66b85"}, {"name": "Lime", "hex": "#a6c447"}];
export function bucketArtwork(bucket){const hex=/^[0-9a-f]{6}$/i.test(bucket.customColorHex??'')?`#${bucket.customColorHex}`:(bucketColors[bucket.color]?.hex??bucketColors[0].hex);return 'data:image/svg+xml,'+encodeURIComponent("<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 16 20\" shape-rendering=\"crispEdges\"><polygon points=\"3,6 3,3 4,3 4,2 5,2 5,1 11,1 11,2 12,2 12,3 13,3 13,6 11,6 11,3 10,3 10,2 6,2 6,3 5,3 5,6\" fill=\"#7b857d\"/><polygon points=\"1,6 15,6 15,9 14,9 14,14 13,14 13,17 12,17 12,18 10,18 10,19 6,19 6,18 4,18 4,17 3,17 3,14 2,14 2,9 1,9\" fill=\"#1a1f1a\" stroke=\"#7b857d\" stroke-width=\".1\"/><polygon points=\"3,7 13,7 13,11 12,11 12,16 11,16 11,17 5,17 5,16 4,16 4,11 3,11\" fill=\"#388c57\"/><path d=\"M12 7h1v4h-1z\" fill=\"#000\" opacity=\".18\"/><path d=\"M4 7.5h1v3H4z\" fill=\"#fff\" opacity=\".3\"/></svg>".replace('#388c57',hex));}
