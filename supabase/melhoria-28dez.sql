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
