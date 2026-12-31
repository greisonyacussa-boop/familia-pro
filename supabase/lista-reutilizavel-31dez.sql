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
