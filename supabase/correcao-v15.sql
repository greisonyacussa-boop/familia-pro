-- Família Pro — correção v15 (28/12): push 500 household_id + Trocar código.
-- Rodar no Supabase do Família Pro > SQL Editor > Run. Reexecutável, não apaga dados.
-- 1) O servidor de push no ar consulta push_subscriptions.household_id,
--    coluna que não existia (HTTP 500 no teste). Criar household_id/family_id.
-- 2) A RPC regenerate_invite (botão Trocar código) não existia no banco
--    ("Could not find the function public.regenerate_invite(fid)").

create extension if not exists pgcrypto;

-- Tabela de inscrições (garantia, igual push-v7)
create table if not exists public.push_subscriptions(
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  endpoint text not null unique, p256dh text not null, auth text not null,
  user_agent text, created_at timestamptz default now(), updated_at timestamptz default now());

-- Colunas que o servidor espera (nullable: inscrição vale p/ todas as famílias do usuário)
alter table public.push_subscriptions
  add column if not exists household_id uuid references public.families(id) on delete set null;
alter table public.push_subscriptions
  add column if not exists family_id uuid references public.families(id) on delete set null;
create index if not exists push_subscriptions_household_idx
  on public.push_subscriptions(household_id);
create index if not exists push_subscriptions_family_idx
  on public.push_subscriptions(family_id);
create index if not exists push_subscriptions_user_idx
  on public.push_subscriptions(user_id);

-- Preenche household_id/family_id das inscrições existentes pela 1ª família do usuário
update public.push_subscriptions ps
set household_id = coalesce(ps.household_id, fm.family_id),
    family_id    = coalesce(ps.family_id, fm.family_id)
from (select distinct on (user_id) user_id, family_id
      from public.family_members order by user_id, family_id) fm
where fm.user_id = ps.user_id
  and (ps.household_id is null or ps.family_id is null);

alter table public.push_subscriptions enable row level security;
drop policy if exists push_select on public.push_subscriptions;
drop policy if exists push_insert on public.push_subscriptions;
drop policy if exists push_update on public.push_subscriptions;
drop policy if exists push_delete on public.push_subscriptions;
create policy push_select on public.push_subscriptions for select using (user_id = auth.uid());
create policy push_insert on public.push_subscriptions for insert with check (user_id = auth.uid());
create policy push_update on public.push_subscriptions for update using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy push_delete on public.push_subscriptions for delete using (user_id = auth.uid());
grant select, insert, update, delete on public.push_subscriptions to authenticated;
revoke all on public.push_subscriptions from anon;

-- Dono da família (dependência da RPC; garantia)
create or replace function public.is_family_owner(fid uuid) returns boolean
language sql security definer stable as $$
  select exists(select 1 from public.families where id = fid and owner_id = auth.uid())
$$;

-- Trocar código convite (só dono) — era a função que faltava
create or replace function public.regenerate_invite(fid uuid) returns text
language plpgsql security definer as $$
declare novo text;
begin
  if not public.is_family_owner(fid) then
    raise exception 'Só o dono troca o código convite.';
  end if;
  loop
    novo := upper(substr(md5(random()::text || clock_timestamp()::text), 1, 8));
    exit when not exists(select 1 from public.families where invite_code = novo);
  end loop;
  update public.families set invite_code = novo where id = fid;
  return novo;
end $$;
grant execute on function public.regenerate_invite(uuid) to authenticated;
revoke execute on function public.regenerate_invite(uuid) from anon;

-- Recarrega o cache de schema do PostgREST (some o erro "schema cache")
notify pgrst, 'reload schema';
