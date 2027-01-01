-- Preserve the original 18 winter campaign awards. Never overwrite a revocation.
insert into whisp.accounts(id) values('X1TmaYBG8xpjydbp7lslMin4wotvR1PpuxKEpfISttc=') on conflict do nothing;
insert into whisp.inventory(owner,badge,issued)
select 'X1TmaYBG8xpjydbp7lslMin4wotvR1PpuxKEpfISttc=',badge,to_timestamp(1798760850)
from whisp.catalog where badge not in ('echo','pulse','orbit')
on conflict do nothing;
