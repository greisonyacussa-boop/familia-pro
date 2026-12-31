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
