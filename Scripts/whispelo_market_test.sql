begin;
select whisp.authorize('00000000-0000-4000-8000-000000000001',repeat('a',64));
select whisp.adjust_pells('00000000-0000-4000-8000-000000000001',250,'test','00000000-0000-4000-8000-000000000002');
select whisp.adjust_pells('00000000-0000-4000-8000-000000000001',250,'test','00000000-0000-4000-8000-000000000002');
select set_config('whisp.test',whisp.profile('00000000-0000-4000-8000-000000000001'),true);
set local role service_role;
do $$
declare k text:=current_setting('whisp.test'); f text:=repeat('a',64); r jsonb; j text;
begin
 assert public.whisp_market(k,'bad','sync',null,null)->>'error'='pair';
 assert public.whisp_market(k,f,'buy','orbit',null)->>'error'='funds';
 assert public.whisp_market(k,f,'equip','echo',null)->>'error'='missing';
 assert public.whisp_market(k,f,'buy','echo',null)->>'balance'='150';
 assert public.whisp_market(k,f,'buy','echo',null)->>'balance'='150';
 assert public.whisp_market(k,f,'equip','echo',null)->>'equipped'='echo';
 assert public.whisp_market(k,f,'claim',null,null)->'badges' ? 'new-year-2027';
 r:=public.whisp_market(k,f,'sync',null,null);
 j:=jsonb_build_object('tx','test','token',r->>'storeToken','credit',100,'refund',false)::text;
 assert public.whisp_market(k,f,'apple',j,null)->>'balance'='250';
 assert public.whisp_market(k,f,'apple',j,null)->>'balance'='250';
 assert public.whisp_market(k,f,'apple',replace(j,'false','true'),null)->>'balance'='150';
 assert public.whisp_market(k,f,'apple',j,null)->>'balance'='150';
 assert public.whisp_market(k,f,'profile',null,'other')->>'balance' is null;
end $$;
reset role;
select whisp.set_badge('00000000-0000-4000-8000-000000000001','echo',false);
select whisp.set_badge('00000000-0000-4000-8000-000000000001','new-year-2027',false);
do $$
declare k text:=current_setting('whisp.test'); f text:=repeat('a',64);
begin
 assert public.whisp_market(k,f,'sync',null,null)->>'equipped' is null;
 assert public.whisp_market(k,f,'claim',null,null)->>'error'='revoked';
 assert not has_function_privilege('anon','public.whisp_market(text,text,text,text,text)','execute');
 assert not has_schema_privilege('authenticated','whisp','usage');
end $$;
rollback;
