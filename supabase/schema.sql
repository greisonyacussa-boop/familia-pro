-- Família Pro — rodar no Supabase (conta gleisonqueirozvlogs@gmail.com) > SQL Editor > Run
-- Reexecutável: pode rodar de novo para aplicar as novidades (status do item,
-- quem marcou e mensagens/alertas da família) sem apagar dados.
create extension if not exists pgcrypto;
create table if not exists public.families(id uuid primary key default gen_random_uuid(),name text not null,invite_code text unique not null default upper(substr(md5(random()::text),1,6)),owner_id uuid not null references auth.users(id),trial_ends_at timestamptz not null default now()+interval '15 days',plan text not null default 'trial',created_at timestamptz default now());
create table if not exists public.family_members(family_id uuid references public.families(id) on delete cascade,user_id uuid references auth.users(id) on delete cascade,role text default 'member',primary key(family_id,user_id));
create table if not exists public.events(id uuid primary key default gen_random_uuid(),family_id uuid references public.families(id) on delete cascade,title text not null,starts_at timestamptz not null,notes text,created_by uuid references auth.users(id),created_at timestamptz default now());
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
