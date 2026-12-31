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
