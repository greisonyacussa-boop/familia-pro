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
