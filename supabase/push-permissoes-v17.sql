-- Restricted server-only access for Web Push membership and message lookup.
grant select (family_id,user_id) on public.family_members to service_role;
grant select (id,family_id,user_id,kind,author_name,body) on public.family_messages to service_role;
grant update (push_sent_at) on public.family_messages to service_role;
notify pgrst, 'reload schema';
