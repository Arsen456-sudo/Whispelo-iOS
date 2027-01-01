create schema whisp;
revoke all on schema whisp from public, anon, authenticated;
grant usage on schema whisp to service_role;
create function whisp.profile(aci uuid) returns text language sql immutable strict set search_path='' as $$
 select encode(sha256(convert_to('whispelo:new-year-2027:'||aci::text,'UTF8')),'base64')
$$;
create table whisp.accounts(
 id text primary key check(length(id)=44),
 device text unique check(device ~ '^[0-9a-f]{64}$'),
 balance bigint not null default 0 check(balance>=0),
 store_token uuid unique not null default gen_random_uuid(), equipped text, revision bigint not null default 1
);
create table whisp.catalog(badge text primary key, price int not null check(price>0));
insert into whisp.catalog values
('echo',100),('jingle',100),('mint-gift',100),('ginger',100),('skate',100),('mittens',100),('candle',100),('lantern',100),
('pulse',250),('penguin',250),('cocoa',250),('snowman',250),('luna',250),('owl',250),('deer',250),
('orbit',500),('new-year-2027',500),('polar-night',500),('frost-fox',500),('crystal',500),('fir',500);
create table whisp.inventory(
 owner text references whisp.accounts, badge text references whisp.catalog,
 issued timestamptz default now(), primary key(owner,badge)
);
create index on whisp.inventory(badge);
create table whisp.events(
 request uuid primary key, owner text not null references whisp.accounts,
 delta bigint not null, reason text not null, created timestamptz default now()
);
create index on whisp.events(owner,created);
alter table whisp.accounts enable row level security;
alter table whisp.inventory enable row level security;
alter table whisp.catalog enable row level security;
alter table whisp.events enable row level security;

create function whisp.authorize(aci uuid,fingerprint text) returns void language sql set search_path='' as $$
 insert into whisp.accounts(id,device) values(whisp.profile(aci),lower(fingerprint))
 on conflict(id) do update set device=excluded.device
$$;

create function whisp.adjust_pells(aci uuid,amount bigint,note text,operation uuid) returns bigint language plpgsql set search_path='' as $$
declare k text:=whisp.profile(aci); total bigint;
begin
 insert into whisp.accounts(id) values(k) on conflict do nothing;
 insert into whisp.events values(operation,k,amount,note,now()) on conflict do nothing;
 if found then
  update whisp.accounts set balance=balance+amount, revision=revision+1 where id=k;
 elsif not exists(select from whisp.events where request=operation and owner=k and delta=amount and reason=note) then
  raise exception 'operation conflict';
 end if;
 select balance into total from whisp.accounts where id=k;
 return total;
end $$;

create function whisp.set_badge(aci uuid,item text,enabled boolean) returns void language plpgsql set search_path='' as $$
declare k text:=whisp.profile(aci);
begin
 insert into whisp.accounts(id) values(k) on conflict do nothing;
 update whisp.accounts set revision=revision+1, equipped=case when equipped=item and not enabled then null else equipped end where id=k;
 insert into whisp.inventory values(k,item,case when enabled then now() end)
 on conflict(owner,badge) do update set issued=excluded.issued;
 insert into whisp.events values(gen_random_uuid(),k,0,case when enabled then 'grant:' else 'revoke:' end||item,now());
end $$;

create table whisp.receipts(tx text primary key,owner text not null references whisp.accounts, credited int not null, refunded boolean not null);
create index on whisp.receipts(owner);
alter table whisp.receipts enable row level security;
grant select,insert,update on whisp.receipts to service_role;
create function public.whisp_market(actor text, fingerprint text, action text, item text, target text)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare a whisp.accounts; cost int; k text:=actor; owned boolean; receipt jsonb; refund boolean;
begin
 select * into a from whisp.accounts where id=actor and device=fingerprint for update;
 if not found then return '{"error":"pair"}'; end if;
 if action='profile' then
  k:=target;
 elsif action in ('buy','equip','claim') then
  if action='claim' then item:='new-year-2027'; end if;
  select price into cost from whisp.catalog where badge=item;
  if not found then return '{"error":"invalid"}'; end if;
  select issued is not null into owned from whisp.inventory where owner=k and badge=item;
  if action='equip' then
   if owned is not true then return '{"error":"missing"}'; end if;
   update whisp.accounts set equipped=item, revision=revision+1 where id=k;
  elsif owned is not true then
   if action='claim' then
    if owned is false then return '{"error":"revoked"}'; end if;
    cost:=0;
   end if;
   if a.balance<cost then return '{"error":"funds"}'; end if;
   update whisp.accounts set balance=balance-cost,revision=revision+1 where id=k;
   insert into whisp.inventory values(k,item,now()) on conflict(owner,badge) do update set issued=now();
   insert into whisp.events values(gen_random_uuid(),k,-cost,action||':'||item,now());
  end if;
 elsif action='apple' then
  receipt:=item::jsonb;
  if (receipt->>'token')::uuid is distinct from a.store_token then return '{"error":"invalid"}'; end if;
  cost:=(receipt->>'credit')::int;
  refund:=(receipt->>'refund')::boolean;
  insert into whisp.receipts values(receipt->>'tx',k,cost,refund) on conflict do nothing;
  if found then
   if refund then cost:=0; end if;
  elsif refund then
   update whisp.receipts set refunded=true where tx=receipt->>'tx' and owner=k and not refunded returning -credited into cost;
   cost:=coalesce(cost,0);
  else cost:=0;
  end if;
  if cost<>0 then
   update whisp.accounts set balance=greatest(0,balance+cost),revision=revision+1 where id=k;
   insert into whisp.events values(gen_random_uuid(),k,greatest(-a.balance,cost),'apple:'||(receipt->>'tx'),now());
  end if;
 elsif action='clear' then
  update whisp.accounts set equipped=null,revision=revision+1 where id=k;
 elsif action is distinct from 'sync' then return '{"error":"invalid"}';
 end if;
 select * into a from whisp.accounts where id=k;
 return jsonb_build_object('storeToken',case when k=actor then a.store_token end,'revision',coalesce(a.revision,0),'balance',case when k=actor then a.balance end,
 'equipped',a.equipped,'badges',coalesce((select jsonb_object_agg(badge,extract(epoch from issued))
 from whisp.inventory where owner=k and issued is not null),'{}'::jsonb));
end $$;
revoke all on function public.whisp_market(text,text,text,text,text) from public,anon,authenticated;
grant execute on function public.whisp_market(text,text,text,text,text) to service_role;
revoke all on all functions in schema whisp from public,anon,authenticated,service_role;
grant select,update on whisp.accounts to service_role;
grant select on whisp.catalog to service_role;
grant select,insert,update on whisp.inventory to service_role;
grant insert on whisp.events to service_role;
