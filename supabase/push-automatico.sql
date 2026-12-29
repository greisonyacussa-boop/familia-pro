-- Família Pro: notificações push automáticas. Executar no projeto zcrzliodqslloqfvfitw
-- após publicar send-push v17. Não envia alertas antigos e não altera famílias/listas.
begin;
create extension if not exists pg_net with schema extensions;
-- The internal request contains only short-lived message-bound tokens, not service secrets.
-- Keep the managed net schema outside the Data API; its owner may retain PUBLIC grants.
revoke all on schema net from public, anon, authenticated;
revoke all on all tables in schema net from public, anon, authenticated;
create extension if not exists pg_cron;
create table if not exists public.push_subscriptions(
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete cascade,
 endpoint text not null unique, p256dh text not null, auth text not null,
 user_agent text, created_at timestamptz default now(), updated_at timestamptz default now()
);
alter table public.push_subscriptions add column if not exists enabled_at timestamptz;
alter table public.push_subscriptions add column if not exists preview boolean not null default false;
alter table public.push_subscriptions add column if not exists vapid_fingerprint text;
alter table public.push_subscriptions add column if not exists last_test_at timestamptz;
create index if not exists push_subscriptions_user_idx on public.push_subscriptions(user_id);
alter table public.push_subscriptions enable row level security;
-- v17 registra pelo servidor autenticado, não por upsert direto do navegador.
revoke all on public.push_subscriptions from public, anon, authenticated;
grant select, insert, update, delete on public.push_subscriptions to service_role;
alter table public.family_messages add column if not exists push_sent_at timestamptz;
-- A instalação original não aceitava o status "falta" como tipo de alerta.
alter table public.family_messages drop constraint if exists family_messages_kind_check;
alter table public.family_messages add constraint family_messages_kind_check
 check (kind in ('mensagem','alerta','nao_achei','comprado','falta')) not valid;
alter table public.family_messages validate constraint family_messages_kind_check;
create table if not exists public.family_push_outbox(
 message_id uuid primary key references public.family_messages(id) on delete cascade,
 token uuid not null default gen_random_uuid(),
 created_at timestamptz not null default now(),
 next_attempt_at timestamptz not null default now(),
 attempts integer not null default 0,
 lease_until timestamptz,
 done_at timestamptz,
 sent integer not null default 0,
 last_result text
);
alter table public.family_push_outbox enable row level security;
revoke all on public.family_push_outbox from public, anon, authenticated;
grant select, insert, update, delete on public.family_push_outbox to service_role;
create index if not exists family_push_due_idx on public.family_push_outbox(next_attempt_at) where done_at is null;
create schema if not exists family_push_private;
revoke all on schema family_push_private from public, anon, authenticated;
-- The per-message random token is not returned to any client; no general service secret in SQL.
create or replace function family_push_private.dispatch(mid uuid, tok uuid)
returns void language plpgsql security definer set search_path=pg_catalog as $$
begin
 perform net.http_post(
   url := 'https://zcrzliodqslloqfvfitw.supabase.co/functions/v1/send-push',
   headers := '{"Content-Type":"application/json"}'::jsonb,
   body := jsonb_build_object('action','dispatch','message_id',mid,'token',tok),
   timeout_milliseconds := 50000
 );
exception when others then
 -- Persisted queue remains for a later retry; never block a family message on networking.
 return;
end $$;
revoke all on function family_push_private.dispatch(uuid,uuid) from public, anon, authenticated;
create or replace function family_push_private.enqueue()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
declare t uuid;
begin
 if new.user_id is null then return new; end if;
 insert into public.family_push_outbox(message_id,next_attempt_at)
 values(new.id,now()+interval '1 minute') on conflict(message_id) do nothing returning token into t;
 if t is not null then perform family_push_private.dispatch(new.id,t); end if;
 return new;
end $$;
revoke all on function family_push_private.enqueue() from public, anon, authenticated;
-- Only future INSERTs are queued. No historic delivery.
create or replace trigger family_push_enqueue_v17 after insert on public.family_messages
 for each row execute function family_push_private.enqueue();
create or replace function family_push_private.retry_due()
returns void language plpgsql security definer set search_path=pg_catalog as $$
declare r record;
begin
 for r in
  select message_id,token from public.family_push_outbox
  where done_at is null and attempts<3 and created_at>now()-interval '30 minutes'
   and next_attempt_at<=now() and (lease_until is null or lease_until<=now())
  order by next_attempt_at limit 30 for update skip locked
 loop
  update public.family_push_outbox set next_attempt_at=now()+interval '1 minute' where message_id=r.message_id;
  perform family_push_private.dispatch(r.message_id,r.token);
 end loop;
 -- Keep recent delivery diagnostics, remove only old queue metadata (not family messages).
 delete from public.family_push_outbox where created_at<now()-interval '7 days';
end $$;
revoke all on function family_push_private.retry_due() from public, anon, authenticated;
-- Named cron.schedule updates the same job on re-run; no second cron for this feature.
select cron.schedule('familia-pro-push-v17','* * * * *','select family_push_private.retry_due()');
commit;
