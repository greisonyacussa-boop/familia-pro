-- Família Pro — rodar no Supabase (conta gleisonqueirozvlogs@gmail.com) > SQL Editor > Run
-- Reexecutável: pode rodar de novo para aplicar as novidades (status do item,
-- quem marcou e mensagens/alertas da família) sem apagar dados.
create extension if not exists pgcrypto;
create table if not exists public.families(id uuid primary key default gen_random_uuid(),name text not null,invite_code text unique not null default upper(substr(md5(random()::text),1,6)),owner_id uuid not null references auth.users(id),trial_ends_at timestamptz not null default now()+interval '15 days',plan text not null default 'trial',created_at timestamptz default now());
create table if not exists public.family_members(family_id uuid references public.families(id) on delete cascade,user_id uuid references auth.users(id) on delete cascade,role text default 'member',primary key(family_id,user_id));
create table if not exists public.events(id uuid primary key default gen_random_uuid(),family_id uuid references public.families(id) on delete cascade,title text not null,starts_at timestamptz not null,notes text,created_by uuid references auth.users(id),created_at timestamptz default now());
-- Responsável pela missão do evento (vazio = quem criou)
alter table public.events add column if not exists responsible_id uuid references auth.users(id) on delete set null;
create index if not exists events_responsible_idx on public.events(family_id, responsible_id);
grant select, insert, update, delete on public.events to authenticated;
notify pgrst, 'reload schema';
create table if not exists public.shopping_items(id uuid primary key default gen_random_uuid(),family_id uuid references public.families(id) on delete cascade,name text not null,qty text,price numeric,done boolean default false,created_by uuid references auth.users(id),created_at timestamptz default now());

-- Nome de exibição de cada membro (para mostrar "quem marcou")
alter table public.family_members add column if not exists display_name text;

-- Status do item: falta / comprado / nao_achei + quem marcou e quando
alter table public.shopping_items add column if not exists status text not null default 'falta';
alter table public.shopping_items add column if not exists marked_by uuid references auth.users(id);
alter table public.shopping_items add column if not exists marked_by_name text;
alter table public.shopping_items add column if not exists marked_at timestamptz;
alter table public.shopping_items drop constraint if exists shopping_items_status_check;
alter table public.shopping_items add constraint shopping_items_status_check check (status in ('falta','comprado','nao_achei'));
-- Itens antigos já marcados como feitos viram "comprado"
update public.shopping_items set status='comprado' where done is true and status='falta';

-- Mantém done em sincronia com status e carimba quem/quando marcou
create or replace function public.shopping_item_mark() returns trigger language plpgsql as $$
begin
  new.done := (new.status = 'comprado');
  if tg_op = 'INSERT' then
    if new.status <> 'falta' then
      new.marked_by := coalesce(new.marked_by, auth.uid());
      new.marked_at := coalesce(new.marked_at, now());
    end if;
  elsif new.status is distinct from old.status then
    new.marked_by := coalesce(new.marked_by, auth.uid());
    new.marked_at := now();
    if new.status = 'falta' then
      new.marked_by_name := coalesce(new.marked_by_name, old.marked_by_name);
    end if;
  end if;
  return new;
end $$;
drop trigger if exists shopping_item_mark_trg on public.shopping_items;
create trigger shopping_item_mark_trg before insert or update on public.shopping_items
  for each row execute function public.shopping_item_mark();

-- Mensagens e alertas da família (tempo real). Ex.: "Não achei o leite",
-- "Acabou o arroz aqui", aviso livre para quem está no mercado.
create table if not exists public.family_messages(
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families(id) on delete cascade,
  item_id uuid references public.shopping_items(id) on delete set null,
  user_id uuid references auth.users(id),
  author_name text,
  kind text not null default 'mensagem' check (kind in ('mensagem','alerta','nao_achei','comprado')),
  body text not null check (char_length(body) between 1 and 500),
  created_at timestamptz default now()
);
create index if not exists family_messages_family_created_idx
  on public.family_messages(family_id, created_at desc);

alter table public.families enable row level security;
alter table public.family_members enable row level security;
alter table public.events enable row level security;
alter table public.shopping_items enable row level security;
alter table public.family_messages enable row level security;
create or replace function public.is_member(fid uuid) returns boolean language sql security definer stable as $$select exists(select 1 from public.family_members where family_id=fid and user_id=auth.uid())$$;
drop policy if exists f_all on public.families; create policy f_all on public.families for all using(public.is_member(id) or owner_id=auth.uid()) with check(owner_id=auth.uid() or public.is_member(id));
drop policy if exists m_all on public.family_members; create policy m_all on public.family_members for all using(user_id=auth.uid() or public.is_member(family_id)) with check(user_id=auth.uid());
drop policy if exists e_all on public.events; create policy e_all on public.events for all using(public.is_member(family_id)) with check(public.is_member(family_id));
drop policy if exists s_all on public.shopping_items; create policy s_all on public.shopping_items for all using(public.is_member(family_id)) with check(public.is_member(family_id));
drop policy if exists msg_all on public.family_messages; create policy msg_all on public.family_messages for all using(public.is_member(family_id)) with check(public.is_member(family_id) and user_id=auth.uid());

-- Tempo real (idempotente: não falha se a tabela já estiver na publicação)
do $$ begin
  alter publication supabase_realtime add table public.shopping_items;
exception when duplicate_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.events;
exception when duplicate_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.family_messages;
exception when duplicate_object then null; end $$;

-- Entrar por código
create or replace function public.join_family(code text) returns uuid language plpgsql security definer as $$declare fid uuid; begin select id into fid from public.families where invite_code=upper(code); if fid is null then raise exception 'Código inválido'; end if; insert into public.family_members(family_id,user_id) values(fid,auth.uid()) on conflict do nothing; return fid; end $$;
grant execute on function public.join_family(text) to authenticated;
-- Família Pro — melhoria 28/12: Documentos, Localização, Gastos, Tarefas, Refeições
-- Rodar no Supabase do Família Pro > SQL Editor > Run. Reexecutável, não apaga dados.
alter table public.families add column if not exists monthly_budget numeric default 0;
alter table public.shopping_items add column if not exists category text default 'Outros';

create table if not exists public.family_documents(
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families(id) on delete cascade,
  folder text not null default 'Família',
  title text not null,
  url text not null,
  notes text,
  created_by uuid references auth.users(id),
  created_at timestamptz default now()
);
create table if not exists public.family_locations(
  family_id uuid not null references public.families(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  display_name text,
  label text,
  lat double precision not null,
  lng double precision not null,
  sharing boolean not null default true,
  updated_at timestamptz default now(),
  primary key(family_id,user_id)
);
create table if not exists public.family_expenses(
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families(id) on delete cascade,
  kind text not null default 'despesa' check (kind in ('despesa','receita')),
  title text not null,
  category text default 'Outros',
  amount numeric not null check (amount > 0),
  occurred_on date not null default current_date,
  author_name text,
  created_by uuid references auth.users(id),
  created_at timestamptz default now()
);
create table if not exists public.family_tasks(
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families(id) on delete cascade,
  title text not null,
  category text default 'Casa',
  assignee_name text,
  due_date date,
  done boolean not null default false,
  created_by uuid references auth.users(id),
  created_at timestamptz default now()
);
create table if not exists public.family_meals(
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families(id) on delete cascade,
  meal_date date not null,
  slot text not null default 'Jantar',
  title text not null,
  ingredients text,
  created_by uuid references auth.users(id),
  created_at timestamptz default now()
);

alter table public.family_documents enable row level security;
alter table public.family_locations enable row level security;
alter table public.family_expenses enable row level security;
alter table public.family_tasks enable row level security;
alter table public.family_meals enable row level security;

drop policy if exists doc_all on public.family_documents;
create policy doc_all on public.family_documents for all
  using(public.is_member(family_id)) with check(public.is_member(family_id));
drop policy if exists loc_all on public.family_locations;
create policy loc_all on public.family_locations for all
  using(public.is_member(family_id)) with check(public.is_member(family_id) and user_id=auth.uid());
drop policy if exists exp_all on public.family_expenses;
create policy exp_all on public.family_expenses for all
  using(public.is_member(family_id)) with check(public.is_member(family_id));
drop policy if exists task_all on public.family_tasks;
create policy task_all on public.family_tasks for all
  using(public.is_member(family_id)) with check(public.is_member(family_id));
drop policy if exists meal_all on public.family_meals;
create policy meal_all on public.family_meals for all
  using(public.is_member(family_id)) with check(public.is_member(family_id));

do $$ begin alter publication supabase_realtime add table public.family_documents; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.family_locations; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.family_expenses; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.family_tasks; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.family_meals; exception when duplicate_object then null; end $$;

-- Família Pro — pacote venda 28/12: trial travado, plano só via webhook (service_role),
-- RLS de membros, 1 trial por conta, idempotência Cakto.
-- Rodar no Supabase do Família Pro > SQL Editor > Run. Reexecutável, não apaga dados.
-- IMPORTANTE: rodar DEPOIS de schema.sql + melhoria-28dez.sql.

-- 1) Colunas de plano
alter table public.families add column if not exists plan_status text not null default 'trial';
alter table public.families add column if not exists plan_ends_at timestamptz;
alter table public.families add column if not exists owner_email text;
alter table public.families add column if not exists cakto_customer_email text;
alter table public.families add column if not exists cakto_subscription_id text;
alter table public.families add column if not exists updated_at timestamptz default now();
alter table public.families drop constraint if exists families_plan_status_check;
alter table public.families add constraint families_plan_status_check
  check (plan_status in ('trial','active','past_due','canceled','expired','owner'));
update public.families f set owner_email = lower(u.email)
  from auth.users u where u.id = f.owner_id and (f.owner_email is null or f.owner_email = '');
update public.families set plan_status = case when plan = 'owner' then 'owner' else 'trial' end
  where plan_status is null or plan_status = 'trial';

-- 2) 1 trial por conta (famílias já existentes contam como trial usado)
create table if not exists public.user_trials(
  user_id uuid primary key references auth.users(id) on delete cascade,
  family_id uuid references public.families(id) on delete set null,
  created_at timestamptz default now()
);
insert into public.user_trials(user_id, family_id)
  select owner_id, id from public.families on conflict (user_id) do nothing;
alter table public.user_trials enable row level security;
drop policy if exists trials_self on public.user_trials;
create policy trials_self on public.user_trials for select using (user_id = auth.uid());
revoke insert, update, delete on public.user_trials from authenticated, anon;

-- 3) Eventos Cakto (idempotência + log; só service_role acessa)
create table if not exists public.cakto_events(
  id uuid primary key default gen_random_uuid(),
  event_id text unique not null,
  event_type text,
  customer_email text,
  family_id uuid references public.families(id) on delete set null,
  status text not null default 'received',
  payload jsonb,
  created_at timestamptz default now(),
  processed_at timestamptz
);
alter table public.cakto_events enable row level security;
revoke all on public.cakto_events from authenticated, anon;

-- 4) Compras pendentes (pagou antes de criar família/conta: libera ao criar)
create table if not exists public.pending_purchases(
  customer_email text primary key,
  plan_status text not null default 'active',
  plan_ends_at timestamptz,
  cakto_subscription_id text,
  updated_at timestamptz default now()
);
alter table public.pending_purchases enable row level security;
revoke all on public.pending_purchases from authenticated, anon;

-- 5) Família ativa? (trial vigente, assinatura vigente ou owner)
create or replace function public.is_active_family(fid uuid) returns boolean
language sql security definer stable as $$
  select exists(select 1 from public.families f where f.id = fid and (
    f.plan = 'owner' or f.plan_status = 'owner'
    or (f.plan_status = 'trial' and f.trial_ends_at > now())
    or (f.plan_status = 'active' and (f.plan_ends_at is null or f.plan_ends_at > now()))
  ))
$$;
create or replace function public.is_family_owner(fid uuid) returns boolean
language sql security definer stable as $$
  select exists(select 1 from public.families where id = fid and owner_id = auth.uid())
$$;

-- 6) Proteção de colunas: cliente NUNCA muda plano/trial/dono; membro comum
--    também não muda nome/orçamento/código (só o dono). Webhook usa service_role.
create or replace function public.protect_family() returns trigger
language plpgsql security definer as $$
begin
  if current_user in ('service_role','postgres','supabase_admin') then
    new.updated_at := now(); return new;
  end if;
  if new.plan is distinct from old.plan
     or new.plan_status is distinct from old.plan_status
     or new.trial_ends_at is distinct from old.trial_ends_at
     or new.plan_ends_at is distinct from old.plan_ends_at
     or new.owner_id is distinct from old.owner_id
     or new.owner_email is distinct from old.owner_email
     or new.cakto_customer_email is distinct from old.cakto_customer_email
     or new.cakto_subscription_id is distinct from old.cakto_subscription_id then
    raise exception 'Plano só é alterado pela confirmação de pagamento.';
  end if;
  if auth.uid() is distinct from old.owner_id
     and (new.name is distinct from old.name
       or new.monthly_budget is distinct from old.monthly_budget
       or new.invite_code is distinct from old.invite_code) then
    raise exception 'Só o dono da família altera nome, orçamento e código convite.';
  end if;
  new.updated_at := now();
  return new;
end $$;
drop trigger if exists protect_family_trg on public.families;
create trigger protect_family_trg before update on public.families
  for each row execute function public.protect_family();

-- Membro só muda o próprio display_name pelo cliente
create or replace function public.protect_member() returns trigger
language plpgsql security definer as $$
begin
  if current_user in ('service_role','postgres','supabase_admin') then return new; end if;
  if new.role is distinct from old.role
     or new.family_id is distinct from old.family_id
     or new.user_id is distinct from old.user_id then
    raise exception 'Cargo e família só mudam pelo dono/sistema.';
  end if;
  return new;
end $$;
drop trigger if exists protect_member_trg on public.family_members;
create trigger protect_member_trg before update on public.family_members
  for each row execute function public.protect_member();

-- 7) RLS famílias/membros
drop policy if exists f_all on public.families;
drop policy if exists f_select on public.families;
drop policy if exists f_insert on public.families;
drop policy if exists f_update on public.families;
drop policy if exists f_delete on public.families;
create policy f_select on public.families for select
  using (public.is_member(id) or owner_id = auth.uid());
-- Insert direto bloqueado: criar família é pela RPC create_family (1 trial/conta).
create policy f_insert on public.families for insert with check (false);
create policy f_update on public.families for update
  using (public.is_member(id) or owner_id = auth.uid())
  with check (public.is_member(id) or owner_id = auth.uid());
create policy f_delete on public.families for delete using (owner_id = auth.uid());

drop policy if exists m_all on public.family_members;
drop policy if exists m_select on public.family_members;
drop policy if exists m_insert on public.family_members;
drop policy if exists m_update on public.family_members;
drop policy if exists m_delete on public.family_members;
create policy m_select on public.family_members for select
  using (user_id = auth.uid() or public.is_member(family_id));
-- Entrar é pela RPC join_family; criar é pela RPC create_family.
create policy m_insert on public.family_members for insert with check (false);
create policy m_update on public.family_members for update
  using (user_id = auth.uid()) with check (user_id = auth.uid());
-- Dono remove membro; membro sai sozinho (dono não sai sem excluir a família).
create policy m_delete on public.family_members for delete
  using (
    (public.is_family_owner(family_id) and user_id <> auth.uid())
    or (user_id = auth.uid() and not public.is_family_owner(family_id))
  );

-- 8) Dados da família: leitura de membro sempre; escrita só com trial/assinatura ativa.
--    (Trial vencido = somente leitura + tela Assinar; dados não somem.)
do $$
declare t text;
begin
  foreach t in array array['events','shopping_items','family_documents','family_expenses','family_tasks','family_meals'] loop
    execute format('drop policy if exists e_all on public.%I', t);
    execute format('drop policy if exists s_all on public.%I', t);
    execute format('drop policy if exists doc_all on public.%I', t);
    execute format('drop policy if exists exp_all on public.%I', t);
    execute format('drop policy if exists task_all on public.%I', t);
    execute format('drop policy if exists meal_all on public.%I', t);
    execute format('drop policy if exists data_select on public.%I', t);
    execute format('drop policy if exists data_insert on public.%I', t);
    execute format('drop policy if exists data_update on public.%I', t);
    execute format('drop policy if exists data_delete on public.%I', t);
    execute format('create policy data_select on public.%I for select using (public.is_member(family_id))', t);
    execute format('create policy data_insert on public.%I for insert with check (public.is_member(family_id) and public.is_active_family(family_id))', t);
    execute format('create policy data_update on public.%I for update using (public.is_member(family_id) and public.is_active_family(family_id)) with check (public.is_member(family_id) and public.is_active_family(family_id))', t);
    execute format('create policy data_delete on public.%I for delete using (public.is_member(family_id) and public.is_active_family(family_id))', t);
  end loop;
end $$;

-- Mensagens: idem + autor é quem envia
drop policy if exists msg_all on public.family_messages;
drop policy if exists msg_select on public.family_messages;
drop policy if exists msg_insert on public.family_messages;
drop policy if exists msg_update on public.family_messages;
drop policy if exists msg_delete on public.family_messages;
create policy msg_select on public.family_messages for select using (public.is_member(family_id));
create policy msg_insert on public.family_messages for insert
  with check (public.is_member(family_id) and public.is_active_family(family_id) and user_id = auth.uid());
create policy msg_update on public.family_messages for update
  using (user_id = auth.uid() and public.is_active_family(family_id))
  with check (user_id = auth.uid());
create policy msg_delete on public.family_messages for delete
  using (user_id = auth.uid() and public.is_active_family(family_id));

-- Localização: idem; parar de compartilhar é sempre permitido
drop policy if exists loc_all on public.family_locations;
drop policy if exists loc_select on public.family_locations;
drop policy if exists loc_insert on public.family_locations;
drop policy if exists loc_update on public.family_locations;
drop policy if exists loc_delete on public.family_locations;
create policy loc_select on public.family_locations for select using (public.is_member(family_id));
create policy loc_insert on public.family_locations for insert
  with check (public.is_member(family_id) and public.is_active_family(family_id) and user_id = auth.uid());
create policy loc_update on public.family_locations for update
  using (user_id = auth.uid())
  with check (user_id = auth.uid() and (sharing = false or public.is_active_family(family_id)));
create policy loc_delete on public.family_locations for delete using (user_id = auth.uid());

do $$ begin alter publication supabase_realtime add table public.families; exception when duplicate_object then null; end $$;

-- 9) RPCs
-- Criar família: 1 trial por conta; se já pagou (pending), nasce ativa.
create or replace function public.create_family(fam_name text, display_name text default null)
returns public.families language plpgsql security definer as $$
declare
  fam public.families; pend public.pending_purchases; meu_email text;
begin
  if auth.uid() is null then raise exception 'Entre na conta primeiro.'; end if;
  select lower(email) into meu_email from auth.users where id = auth.uid();
  select * into pend from public.pending_purchases where customer_email = meu_email;
  if pend.customer_email is null
     and exists(select 1 from public.user_trials where user_id = auth.uid()) then
    raise exception 'Você já usou o teste grátis. Assine para criar uma nova família ou entre com um código convite.';
  end if;
  insert into public.families(name, owner_id, owner_email, plan, plan_status, plan_ends_at, cakto_customer_email, cakto_subscription_id)
  values (
    coalesce(nullif(trim(fam_name),''), 'Minha família'), auth.uid(), meu_email,
    case when pend.customer_email is not null then 'pro' else 'trial' end,
    case when pend.customer_email is not null then pend.plan_status else 'trial' end,
    pend.plan_ends_at, pend.customer_email, pend.cakto_subscription_id
  ) returning * into fam;
  insert into public.family_members(family_id, user_id, role, display_name)
  values (fam.id, auth.uid(), 'owner', display_name);
  insert into public.user_trials(user_id, family_id) values (auth.uid(), fam.id)
    on conflict (user_id) do nothing;
  if pend.customer_email is not null then
    delete from public.pending_purchases where customer_email = meu_email;
  end if;
  return fam;
end $$;
grant execute on function public.create_family(text, text) to authenticated;

-- Entrar por código: limite de 12 membros; código normalizado
create or replace function public.join_family(code text) returns uuid
language plpgsql security definer as $$
declare fid uuid; total int;
begin
  if auth.uid() is null then raise exception 'Entre na conta primeiro.'; end if;
  select id into fid from public.families
    where invite_code = upper(trim(code));
  if fid is null then raise exception 'Código inválido'; end if;
  if exists(select 1 from public.family_members where family_id = fid and user_id = auth.uid()) then
    return fid;
  end if;
  select count(*) into total from public.family_members where family_id = fid;
  if total >= 12 then raise exception 'Família cheia (limite de 12 membros).'; end if;
  insert into public.family_members(family_id, user_id) values (fid, auth.uid())
    on conflict do nothing;
  return fid;
end $$;
grant execute on function public.join_family(text) to authenticated;

-- Trocar código convite (só dono)
create or replace function public.regenerate_invite(fid uuid) returns text
language plpgsql security definer as $$
declare novo text;
begin
  if not public.is_family_owner(fid) then raise exception 'Só o dono troca o código convite.'; end if;
  loop
    novo := upper(substr(md5(random()::text || clock_timestamp()::text), 1, 8));
    exit when not exists(select 1 from public.families where invite_code = novo);
  end loop;
  -- trigger protect_family permite: quem chama é o dono e plano não muda
  update public.families set invite_code = novo where id = fid;
  return novo;
end $$;
grant execute on function public.regenerate_invite(uuid) to authenticated;

-- Grants (RLS continua valendo)
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage, select on all sequences in schema public to authenticated;
revoke all on public.cakto_events from authenticated, anon;
revoke all on public.pending_purchases from authenticated, anon;
revoke insert, update, delete on public.user_trials from authenticated, anon;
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

-- Família Pro — compartilhar lista de compras por pessoa (31/12/2026)
-- Rodar no Supabase do Família Pro > SQL Editor > Run.
-- Reexecutável, não apaga dados. Itens antigos (shared_with null)
-- continuam visíveis para toda a família, como hoje.
-- shared_with null = toda a família; array de user_id = só quem criou
-- + as pessoas da lista veem e podem marcar comprado/não achei.

alter table public.shopping_items
  add column if not exists shared_with uuid[];

alter table public.shopping_items
  drop constraint if exists shopping_items_shared_with_check;
alter table public.shopping_items
  add constraint shopping_items_shared_with_check
  check (shared_with is null or cardinality(shared_with) > 0);

create index if not exists shopping_items_shared_with_idx
  on public.shopping_items using gin (shared_with);

-- Só quem criou muda com quem o item é compartilhado (e família/criador).
create or replace function public.protect_shopping_share() returns trigger
language plpgsql security definer as $$
begin
  if current_user in ('service_role','postgres','supabase_admin') then
    return new;
  end if;
  if auth.uid() is distinct from old.created_by
     and (new.shared_with is distinct from old.shared_with
       or new.created_by is distinct from old.created_by
       or new.family_id is distinct from old.family_id) then
    raise exception 'Só quem criou o item muda com quem ele é compartilhado.';
  end if;
  return new;
end $$;
drop trigger if exists protect_shopping_share_trg on public.shopping_items;
create trigger protect_shopping_share_trg
  before update on public.shopping_items
  for each row execute function public.protect_shopping_share();

-- RLS da lista: membro + visibilidade do item.
-- Escrita continua exigindo trial/assinatura ativa (somente leitura vencido).
drop policy if exists s_all on public.shopping_items;
drop policy if exists data_select on public.shopping_items;
drop policy if exists data_insert on public.shopping_items;
drop policy if exists data_update on public.shopping_items;
drop policy if exists data_delete on public.shopping_items;
drop policy if exists shop_select on public.shopping_items;
drop policy if exists shop_insert on public.shopping_items;
drop policy if exists shop_update on public.shopping_items;
drop policy if exists shop_delete on public.shopping_items;

create policy shop_select on public.shopping_items for select
  using (
    public.is_member(family_id)
    and (shared_with is null
      or created_by = auth.uid()
      or auth.uid() = any (shared_with))
  );
create policy shop_insert on public.shopping_items for insert
  with check (
    public.is_member(family_id)
    and public.is_active_family(family_id)
    and created_by = auth.uid()
    and (shared_with is null or auth.uid() = any (shared_with))
  );
create policy shop_update on public.shopping_items for update
  using (
    public.is_member(family_id)
    and public.is_active_family(family_id)
    and (shared_with is null
      or created_by = auth.uid()
      or auth.uid() = any (shared_with))
  )
  with check (
    public.is_member(family_id)
    and public.is_active_family(family_id)
    and (shared_with is null
      or created_by = auth.uid()
      or auth.uid() = any (shared_with))
  );
create policy shop_delete on public.shopping_items for delete
  using (
    public.is_member(family_id)
    and public.is_active_family(family_id)
    and (shared_with is null
      or created_by = auth.uid()
      or auth.uid() = any (shared_with))
  );

-- Mensagem ligada a item privado não vaza para quem não está no item.
-- Mensagem livre (sem item) continua para a família toda.
drop policy if exists msg_select on public.family_messages;
create policy msg_select on public.family_messages for select
  using (
    public.is_member(family_id)
    and (
      item_id is null
      or exists (
        select 1 from public.shopping_items si
        where si.id = item_id
          and (si.shared_with is null
            or si.created_by = auth.uid()
            or auth.uid() = any (si.shared_with))
      )
    )
  );
-- Família Pro — lista reutilizável (31/12/2026)
-- Rodar no Supabase do Família Pro > SQL Editor > Run.
-- Reexecutável, não apaga dados. Modelo é pessoal: só quem salvou vê,
-- usa e exclui (não vaza item privado para a família).
create table if not exists public.shopping_templates(
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references public.families(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 80),
  items jsonb not null default '[]'::jsonb check (jsonb_typeof(items) = 'array'),
  created_by uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
create index if not exists shopping_templates_owner_idx
  on public.shopping_templates(family_id, created_by, created_at desc);
alter table public.shopping_templates enable row level security;
drop policy if exists tpl_select on public.shopping_templates;
drop policy if exists tpl_insert on public.shopping_templates;
drop policy if exists tpl_update on public.shopping_templates;
drop policy if exists tpl_delete on public.shopping_templates;
create policy tpl_select on public.shopping_templates for select
  using (public.is_member(family_id) and created_by = auth.uid());
create policy tpl_insert on public.shopping_templates for insert
  with check (public.is_member(family_id) and public.is_active_family(family_id) and created_by = auth.uid());
create policy tpl_update on public.shopping_templates for update
  using (public.is_member(family_id) and public.is_active_family(family_id) and created_by = auth.uid())
  with check (public.is_member(family_id) and public.is_active_family(family_id) and created_by = auth.uid());
create policy tpl_delete on public.shopping_templates for delete
  using (public.is_member(family_id) and public.is_active_family(family_id) and created_by = auth.uid());

grant select, insert, update, delete on public.shopping_templates to authenticated;
notify pgrst, 'reload schema';
-- Família Pro — responsável pela missão + evento privado (31/12/2026)
-- Rodar no Supabase do Família Pro > SQL Editor > Run.
-- Reexecutável, não apaga dados. Evento antigo: responsável = quem
-- criou, visível para a família toda, como hoje.
alter table public.events
  add column if not exists responsible_id uuid references auth.users(id) on delete set null;
alter table public.events
  add column if not exists is_private boolean not null default false;

create index if not exists events_responsible_idx
  on public.events(family_id, responsible_id);

-- RLS real: evento privado só quem criou vê/mexe; escrita exige
-- trial/assinatura ativa (vencido = somente leitura).
alter table public.events enable row level security;
drop policy if exists e_all on public.events;
drop policy if exists data_select on public.events;
drop policy if exists data_insert on public.events;
drop policy if exists data_update on public.events;
drop policy if exists data_delete on public.events;
drop policy if exists ev_select on public.events;
drop policy if exists ev_insert on public.events;
drop policy if exists ev_update on public.events;
drop policy if exists ev_delete on public.events;
create policy ev_select on public.events for select
  using (public.is_member(family_id)
    and (coalesce(is_private,false) = false or created_by = auth.uid()));
create policy ev_insert on public.events for insert
  with check (public.is_member(family_id)
    and public.is_active_family(family_id)
    and created_by = auth.uid()
    and (coalesce(is_private,false) = false
      or responsible_id is null or responsible_id = auth.uid()));
create policy ev_update on public.events for update
  using (public.is_member(family_id)
    and public.is_active_family(family_id)
    and (coalesce(is_private,false) = false or created_by = auth.uid()))
  with check (public.is_member(family_id)
    and public.is_active_family(family_id)
    and (coalesce(is_private,false) = false or created_by = auth.uid()));
create policy ev_delete on public.events for delete
  using (public.is_member(family_id)
    and public.is_active_family(family_id)
    and (coalesce(is_private,false) = false or created_by = auth.uid()));

grant select, insert, update, delete on public.events to authenticated;
notify pgrst, 'reload schema';
-- Família Pro — preço estimado por item da lista (31/12/2026)
-- Rodar no Supabase do Família Pro > SQL Editor > Run.
-- Reexecutável, não apaga dados. A coluna price já existia no schema
-- original; este arquivo garante coluna, regra e permissão.
alter table public.shopping_items add column if not exists price numeric;
alter table public.shopping_items drop constraint if exists shopping_items_price_check;
alter table public.shopping_items add constraint shopping_items_price_check check (price is null or price >= 0);
grant select, insert, update, delete on public.shopping_items to authenticated;
notify pgrst, 'reload schema';
-- Família Pro — tarefas com responsável + privado (31/12/2026)
-- Rodar no Supabase do Família Pro > SQL Editor > Run.
-- Reexecutável, não apaga dados. Tarefa antiga: responsável = quem
-- criou, visível para a família toda, como hoje. due_date já existe.
alter table public.family_tasks
  add column if not exists responsible_id uuid references auth.users(id) on delete set null;
alter table public.family_tasks
  add column if not exists is_private boolean not null default false;

create index if not exists family_tasks_responsible_idx
  on public.family_tasks(family_id, responsible_id);

-- RLS real: tarefa privada só quem criou vê/mexe; escrita exige
-- trial/assinatura ativa (vencido = somente leitura).
alter table public.family_tasks enable row level security;
drop policy if exists task_all on public.family_tasks;
drop policy if exists data_select on public.family_tasks;
drop policy if exists data_insert on public.family_tasks;
drop policy if exists data_update on public.family_tasks;
drop policy if exists data_delete on public.family_tasks;
drop policy if exists tk_select on public.family_tasks;
drop policy if exists tk_insert on public.family_tasks;
drop policy if exists tk_update on public.family_tasks;
drop policy if exists tk_delete on public.family_tasks;
create policy tk_select on public.family_tasks for select
  using (public.is_member(family_id)
    and (coalesce(is_private,false) = false or created_by = auth.uid()));
create policy tk_insert on public.family_tasks for insert
  with check (public.is_member(family_id)
    and public.is_active_family(family_id)
    and created_by = auth.uid()
    and (coalesce(is_private,false) = false
      or responsible_id is null or responsible_id = auth.uid()));
create policy tk_update on public.family_tasks for update
  using (public.is_member(family_id)
    and public.is_active_family(family_id)
    and (coalesce(is_private,false) = false or created_by = auth.uid()))
  with check (public.is_member(family_id)
    and public.is_active_family(family_id)
    and (coalesce(is_private,false) = false or created_by = auth.uid()));
create policy tk_delete on public.family_tasks for delete
  using (public.is_member(family_id)
    and public.is_active_family(family_id)
    and (coalesce(is_private,false) = false or created_by = auth.uid()));

grant select, insert, update, delete on public.family_tasks to authenticated;
notify pgrst, 'reload schema';

-- Família Pro — tarefas recorrentes/lembretes (31/12/2026)
-- Rodar no Supabase do Família Pro > SQL Editor > Run.
-- Reexecutável, não apaga dados. Tarefa antiga vira 'none' (uma vez só).
-- recurrence: none | daily | weekdays | weekly | monthly
-- recurrence_days: dias da semana 0=dom .. 6=sáb (só em weekdays)
-- done_dates: dias em que a ocorrência foi marcada feita (série continua)

alter table public.family_tasks add column if not exists recurrence text not null default 'none';
alter table public.family_tasks add column if not exists recurrence_days int[];
alter table public.family_tasks add column if not exists done_dates date[] not null default '{}';
alter table public.family_tasks drop constraint if exists family_tasks_recurrence_check;
alter table public.family_tasks add constraint family_tasks_recurrence_check
  check (recurrence in ('none','daily','weekdays','weekly','monthly'));
alter table public.family_tasks drop constraint if exists family_tasks_recurrence_days_check;
alter table public.family_tasks add constraint family_tasks_recurrence_days_check
  check (recurrence_days is null or (cardinality(recurrence_days) between 1 and 7
    and recurrence_days <@ array[0,1,2,3,4,5,6]));

grant select, insert, update, delete on public.family_tasks to authenticated;
notify pgrst, 'reload schema';
-- Família Pro — upload direto de documentos (31/12/2026)
-- Rodar no Supabase do Família Pro > SQL Editor > Run.
-- Reexecutável, não apaga dados. Bucket privado: foto/PDF até 10 MB.
-- Privado (is_private ou pasta Privado) só quem enviou vê/abre/exclui.

alter table public.family_documents add column if not exists storage_path text;
alter table public.family_documents add column if not exists file_name text;
alter table public.family_documents add column if not exists mime_type text;
alter table public.family_documents add column if not exists file_size bigint;
alter table public.family_documents add column if not exists is_private boolean not null default false;
alter table public.family_documents alter column url drop not null;
alter table public.family_documents drop constraint if exists family_documents_file_size_check;
alter table public.family_documents add constraint family_documents_file_size_check
  check (file_size is null or (file_size > 0 and file_size <= 10485760));

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('familia-docs','familia-docs',false,10485760,array['image/*','application/pdf'])
on conflict (id) do update set public=false, file_size_limit=10485760,
  allowed_mime_types=array['image/*','application/pdf'];

-- RLS da tabela: membro + privacidade; escrita exige família ativa.
alter table public.family_documents enable row level security;
drop policy if exists doc_all on public.family_documents;
drop policy if exists data_select on public.family_documents;
drop policy if exists data_insert on public.family_documents;
drop policy if exists data_update on public.family_documents;
drop policy if exists data_delete on public.family_documents;
drop policy if exists doc_select on public.family_documents;
drop policy if exists doc_insert on public.family_documents;
drop policy if exists doc_update on public.family_documents;
drop policy if exists doc_delete on public.family_documents;
create policy doc_select on public.family_documents for select
  using (public.is_member(family_id)
    and (not (coalesce(is_private,false) or folder='Privado') or created_by=auth.uid()));
create policy doc_insert on public.family_documents for insert
  with check (public.is_member(family_id) and public.is_active_family(family_id)
    and created_by=auth.uid());
create policy doc_update on public.family_documents for update
  using (public.is_member(family_id) and public.is_active_family(family_id)
    and (not (coalesce(is_private,false) or folder='Privado') or created_by=auth.uid()))
  with check (public.is_member(family_id) and public.is_active_family(family_id));
create policy doc_delete on public.family_documents for delete
  using (public.is_member(family_id) and public.is_active_family(family_id)
    and (not (coalesce(is_private,false) or folder='Privado') or created_by=auth.uid()));

-- Storage: caminho familia_id/dono_id/arquivo. Só o dono envia na sua pasta.
-- Leitura/exclusão: dono sempre; outro membro só se o documento não for privado.
drop policy if exists familia_docs_insert on storage.objects;
drop policy if exists familia_docs_select on storage.objects;
drop policy if exists familia_docs_update on storage.objects;
drop policy if exists familia_docs_delete on storage.objects;
create policy familia_docs_insert on storage.objects for insert to authenticated
  with check (bucket_id='familia-docs'
    and (storage.foldername(name))[2] = auth.uid()::text
    and public.is_member(((storage.foldername(name))[1])::uuid)
    and public.is_active_family(((storage.foldername(name))[1])::uuid));
create policy familia_docs_select on storage.objects for select to authenticated
  using (bucket_id='familia-docs' and (
    (storage.foldername(name))[2] = auth.uid()::text
    or exists (select 1 from public.family_documents d
      where d.storage_path = name
        and public.is_member(d.family_id)
        and not (coalesce(d.is_private,false) or d.folder='Privado'))));
create policy familia_docs_update on storage.objects for update to authenticated
  using (bucket_id='familia-docs' and (storage.foldername(name))[2] = auth.uid()::text)
  with check (bucket_id='familia-docs' and (storage.foldername(name))[2] = auth.uid()::text);
create policy familia_docs_delete on storage.objects for delete to authenticated
  using (bucket_id='familia-docs' and (
    (storage.foldername(name))[2] = auth.uid()::text
    or exists (select 1 from public.family_documents d
      where d.storage_path = name
        and public.is_member(d.family_id)
        and not (coalesce(d.is_private,false) or d.folder='Privado'))));

grant select, insert, update, delete on public.family_documents to authenticated;
notify pgrst, 'reload schema';
