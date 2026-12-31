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
