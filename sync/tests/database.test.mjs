import {test} from 'node:test';import assert from 'node:assert/strict';import {readFile} from 'node:fs/promises';import {PGlite} from '@electric-sql/pglite';
test('Supabase schema: own rows only, optimistic conflicts, retry safety and tombstones',async()=>{
 const db=new PGlite();try{
 await db.exec(`create role anon;create role authenticated;create schema auth;create table auth.users(id uuid primary key);create function auth.uid() returns uuid language sql as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;grant usage on schema auth, public to authenticated,anon;grant execute on function auth.uid() to authenticated;insert into auth.users values('11111111-1111-1111-1111-111111111111'),('22222222-2222-2222-2222-222222222222');`);
 await db.exec(await readFile(new URL('../schema.sql',import.meta.url),'utf8'));
 await db.exec(`set role authenticated;set request.jwt.claim.sub='11111111-1111-1111-1111-111111111111';`);
 const id='33333333-3333-3333-3333-333333333333',body={id,name:'Reading',symbol:'bucket',color:0};
 const write=async(base,deleted=false,restore=false,op=crypto.randomUUID())=>(await db.query('select public.buckets_sync_write($1,$2,$3,$4,$5,$6,$7,$8) as result',['bucket',id,body,0,deleted,base,op,restore])).rows[0].result;
 const op=crypto.randomUUID(),created=await write(0,false,false,op);assert(created.accepted);assert.equal(created.item.revision,1);
 const retry=await write(0,false,false,op);assert.equal(retry.item.revision,1);
 assert.equal((await write(0)).accepted,false);
 const deleted=await write(1,true);assert.equal(deleted.item.revision,2);
 assert.equal((await write(1)).accepted,false);assert.equal((await write(2)).accepted,false);
 const restored=await write(2,false,true);assert(restored.accepted);assert.equal(restored.item.revision,3);
 await db.exec(`set request.jwt.claim.sub='22222222-2222-2222-2222-222222222222';`);
 assert.equal((await db.query('select * from public.buckets_sync_read()')).rows.length,0);
 assert.equal((await db.query('select * from public.buckets_sync_items')).rows.length,0);
 await assert.rejects(()=>db.query('insert into public.buckets_sync_items(user_id,kind,entity_id,payload,position,operation_id) values($1,$2,$3,$4,$5,$6)',['11111111-1111-1111-1111-111111111111','bucket',crypto.randomUUID(),body,0,crypto.randomUUID()]));
 await db.exec('reset role;set role anon;');await assert.rejects(()=>db.query('select * from public.buckets_sync_read()'));
 }finally{await db.close();}
});
