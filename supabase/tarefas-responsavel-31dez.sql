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
