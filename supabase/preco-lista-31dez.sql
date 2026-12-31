-- Família Pro — preço estimado por item da lista (31/12/2026)
-- Rodar no Supabase do Família Pro > SQL Editor > Run.
-- Reexecutável, não apaga dados. A coluna price já existia no schema
-- original; este arquivo garante coluna, regra e permissão.
alter table public.shopping_items add column if not exists price numeric;
alter table public.shopping_items drop constraint if exists shopping_items_price_check;
alter table public.shopping_items add constraint shopping_items_price_check check (price is null or price >= 0);
grant select, insert, update, delete on public.shopping_items to authenticated;
notify pgrst, 'reload schema';
