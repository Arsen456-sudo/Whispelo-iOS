insert into whisp.catalog values ('sonata',100),('aurora',250),('eclipse',500);
alter table whisp.accounts add column is_owner boolean not null default false;
create unique index one_market_owner on whisp.accounts(is_owner) where is_owner;
update whisp.accounts set is_owner=true,revision=revision+1 where id='X1TmaYBG8xpjydbp7lslMin4wotvR1PpuxKEpfISttc=';
create table whisp.requests(
 profile_id text not null check(length(profile_id)=44),
 device text not null check(device ~ '^[0-9a-f]{64}$'), requested timestamptz not null default now(),
 primary key(profile_id,device)
);
alter table whisp.requests enable row level security;
grant insert, select on whisp.requests to service_role;
alter function public.whisp_market(text,text,text,text,text) set schema whisp;
create function public.whisp_market(actor text, fingerprint text, action text, item text, target text)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare result jsonb;
begin
 result:=whisp.whisp_market(actor,fingerprint,action,item,target);
 if result->>'error'='pair' and action='sync' and actor ~ '^[a-zA-Z0-9+/]{43}=$' then
  if not exists(select from whisp.accounts where id=actor and device is not null)
     and (select count(*) from whisp.requests where profile_id=actor)<5 then
   insert into whisp.requests(profile_id,device) values(actor,fingerprint) on conflict do nothing;
  end if;
 end if;
 if result ? 'error' or (action='profile' and target<>actor) then return result; end if;
 return result || jsonb_build_object('isOwner',exists(select from whisp.accounts where id=actor and device=fingerprint and is_owner));
end $$;
revoke all on function public.whisp_market(text,text,text,text,text) from public,anon,authenticated;
grant execute on function public.whisp_market(text,text,text,text,text) to service_role;

create function whisp.manage(aci uuid, new_balance bigint default null, give text[] default '{}', take text[] default '{}', approve_device text default null)
returns jsonb language plpgsql set search_path='' as $$
declare k text:=whisp.profile(aci); a whisp.accounts; b text;
begin
 if new_balance is not null or give<>'{}' or take<>'{}' or approve_device is not null then
  insert into whisp.accounts(id) values(k) on conflict do nothing;
 end if;
 select * into a from whisp.accounts where id=k for update;
 if approve_device is not null then
  if not exists(select from whisp.requests where profile_id=k and device=approve_device) then raise exception 'Unknown request'; end if;
  perform whisp.authorize(aci,approve_device);
  delete from whisp.requests where profile_id=k;
 end if;
 if new_balance is not null and new_balance<>a.balance then
  perform whisp.adjust_pells(aci,new_balance-a.balance,'Set balance',gen_random_uuid());
 end if;
 foreach b in array give loop perform whisp.set_badge(aci,b,true); end loop;
 foreach b in array take loop perform whisp.set_badge(aci,b,false); end loop;
 select * into a from whisp.accounts where id=k;
 return jsonb_build_object('id',aci,'owner',a.is_owner,'balance',a.balance,'active',a.equipped,'connected',a.device is not null,
 'badges',coalesce((select jsonb_agg(badge order by badge) from whisp.inventory where owner=k and issued is not null),'[]'::jsonb),
 'pending',coalesce((select jsonb_agg(jsonb_build_object('device',device,'time',requested)) from whisp.requests where profile_id=k),'[]'::jsonb));
end $$;
revoke all on function whisp.manage(uuid,bigint,text[],text[],text) from public,anon,authenticated,service_role;
