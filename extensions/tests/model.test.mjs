import {test} from 'node:test';
import assert from 'node:assert/strict';
import {emptyLibrary,addBucket,addLink,duplicate,paths,validateBackup,merge,deleteBucket,exportBackup,webURL} from '../src/model.mjs';
const fields={url:'https://example.com/article?utm_source=test',title:'Kept',note:'A note',tags:'read'};
test('save, duplicates, meaningful queries and explicit keep-both',()=>{
 let data=addBucket(emptyLibrary(),'Reading');data=addLink(data,{...fields,bucketID:data.buckets[0].id});
 assert.equal(data.links.length,1);assert(duplicate(data,'https://example.com/article#hello'));
 assert.throws(()=>addLink(data,fields),/already saved/);assert.equal(addLink(data,fields,true).links.length,2);
 assert(!duplicate(data,'https://example.com/article?page=2'));assert.throws(()=>webURL('javascript:alert(1)'));
});
test('nested bucket paths, delete preserves links and promotes children',()=>{
 let data=addBucket(emptyLibrary(),'Parent');const parent=data.buckets[0].id;data=addBucket(data,'Child',parent);const child=data.buckets[1].id;
 data=addLink(data,{...fields,bucketID:parent});assert.equal(paths(data)[1].path,'Parent / Child');data=deleteBucket(data,parent);assert.equal(data.buckets[0].parentID,null);assert.equal(data.buckets[0].id,child);assert.equal(data.links[0].bucketID,null);
});
test('backup round trip, UUID case normalization, Swift dates and merges preserve edits',()=>{
 let data=addLink(addBucket(emptyLibrary(),'One'),fields);const imported=validateBackup(JSON.parse(exportBackup(data)));assert.deepEqual(imported,data);assert(Math.abs((data.links[0].createdAt+978307200)*1000-Date.now())<1000);
 const upper=structuredClone(data);upper.buckets[0].id=upper.buckets[0].id.toUpperCase();assert.equal(validateBackup(upper).buckets[0].id,data.buckets[0].id);
 const edited=structuredClone(data);edited.links[0].title='Edited';assert.equal(merge(edited,imported).links[0].title,'Edited');assert.equal(merge(edited,imported).links.length,1);
});
test('reject corrupt and circular imports before changing storage',()=>{
 let data=addBucket(emptyLibrary(),'One');data=addBucket(data,'Two',data.buckets[0].id);data.buckets[0].parentID=data.buckets[1].id;assert.throws(()=>validateBackup(data),/circular/);
 assert.throws(()=>validateBackup({version:99,library:emptyLibrary()}));assert.throws(()=>validateBackup({buckets:[],links:[{...fields,id:'bad'}]}));
 data=addLink(emptyLibrary(),fields);data.links[0].bucketID=crypto.randomUUID();assert.throws(()=>validateBackup(data),/invalid link/);
});
