-- Prepared locally only. Apply to a dedicated Buckets project after project selection.
create table public.buckets_sync_items (
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('bucket', 'link')),
  entity_id uuid not null,
  payload jsonb not null check (jsonb_typeof(payload) = 'object' and octet_length(payload::text) <= 65536),
  position bigint not null check (position >= 0),
  revision bigint not null default 1 check (revision > 0),
  deleted boolean not null default false,
  operation_id uuid not null,
  modified_at timestamptz not null default now(),
  primary key (user_id, kind, entity_id),
  check (payload->>'id' is not null and payload->>'id' = entity_id::text)
);
alter table public.buckets_sync_items enable row level security;
revoke all on public.buckets_sync_items from public, anon, authenticated;
grant select, insert, update on public.buckets_sync_items to authenticated;
create policy "Read own Buckets items" on public.buckets_sync_items for select to authenticated using ((select auth.uid()) = user_id);
create policy "Insert own Buckets items" on public.buckets_sync_items for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "Update own Buckets items" on public.buckets_sync_items for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

-- CAS protects edits made offline. Returning the winning row allows the client to
-- retain a conflicting local copy for recovery rather than silently overwriting it.
create function public.buckets_sync_write(p_kind text, p_id uuid, p_payload jsonb, p_position bigint, p_deleted boolean, p_base_revision bigint, p_operation_id uuid, p_restore boolean default false)
returns jsonb language plpgsql security invoker set search_path = '' as $$
declare row public.buckets_sync_items; owner uuid := auth.uid(); inserted integer;
begin
  if owner is null then raise exception 'Sign in to sync' using errcode = '42501'; end if;
  if p_operation_id is null or p_base_revision is null or p_base_revision < 0 or p_deleted is null or p_kind not in ('bucket','link') or p_id is null then raise exception 'Invalid sync operation'; end if;
  if p_payload->>'id' is distinct from p_id::text or jsonb_typeof(p_payload) is distinct from 'object' then raise exception 'Payload ID mismatch'; end if;
  if p_base_revision = 0 then
    insert into public.buckets_sync_items(user_id,kind,entity_id,payload,position,deleted,operation_id)
    values(owner,p_kind,p_id,p_payload,p_position,p_deleted,p_operation_id) on conflict do nothing;
    get diagnostics inserted = row_count;
  end if;
  select * into row from public.buckets_sync_items where user_id=owner and kind=p_kind and entity_id=p_id for update;
  if not found then raise exception 'Missing sync baseline'; end if;
  if row.operation_id = p_operation_id then return jsonb_build_object('accepted',true,'item',to_jsonb(row)); end if;
  if row.revision <> p_base_revision or (row.deleted and not p_deleted and not p_restore) then
    return jsonb_build_object('accepted',false,'item',to_jsonb(row));
  end if;
  update public.buckets_sync_items set payload=p_payload,position=p_position,deleted=p_deleted,revision=revision+1,operation_id=p_operation_id,modified_at=now()
  where user_id=owner and kind=p_kind and entity_id=p_id returning * into row;
  return jsonb_build_object('accepted',true,'item',to_jsonb(row));
end $$;
revoke all on function public.buckets_sync_write(text,uuid,jsonb,bigint,boolean,bigint,uuid,boolean) from public, anon;
grant execute on function public.buckets_sync_write(text,uuid,jsonb,bigint,boolean,bigint,uuid,boolean) to authenticated;

-- Read the complete set, including tombstones. No time-based cursor can skip an
-- earlier revision that was still uncommitted when a different transaction arrived.
create function public.buckets_sync_read(p_offset integer default 0, p_limit integer default 500)
returns setof public.buckets_sync_items language sql security invoker set search_path = '' as $$
  select * from public.buckets_sync_items where user_id=(select auth.uid())
  order by kind,entity_id limit greatest(1,least(p_limit,500)) offset greatest(0,p_offset);
$$;
revoke all on function public.buckets_sync_read(integer,integer) from public, anon;
grant execute on function public.buckets_sync_read(integer,integer) to authenticated;
