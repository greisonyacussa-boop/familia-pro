-- Família Pro — push com app fechado (Web Push/VAPID), 28/12.
-- Rodar no Supabase do Família Pro > SQL Editor > Run. Reexecutável, não apaga dados.
-- Depois: deploy da Edge Function send-push + secrets VAPID (ver README).

create table if not exists public.push_subscriptions(
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  endpoint text not null unique,
  p256dh text not null,
  auth text not null,
  user_agent text,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);
create index if not exists push_subscriptions_user_idx
  on public.push_subscriptions(user_id);

alter table public.push_subscriptions enable row level security;
drop policy if exists push_select on public.push_subscriptions;
drop policy if exists push_insert on public.push_subscriptions;
drop policy if exists push_update on public.push_subscriptions;
drop policy if exists push_delete on public.push_subscriptions;
-- Cada um só enxerga/mexe nas inscrições do próprio aparelho.
-- A Edge Function send-push lê as dos outros membros via service_role.
create policy push_select on public.push_subscriptions for select
  using (user_id = auth.uid());
create policy push_insert on public.push_subscriptions for insert
  with check (user_id = auth.uid());
create policy push_update on public.push_subscriptions for update
  using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy push_delete on public.push_subscriptions for delete
  using (user_id = auth.uid());

grant select, insert, update, delete on public.push_subscriptions to authenticated;
revoke all on public.push_subscriptions from anon;

-- Marca de idempotência: cada mensagem dispara push uma vez só.
alter table public.family_messages add column if not exists push_sent_at timestamptz;
