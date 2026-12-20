create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null
);

create table if not exists public.dm_threads (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('dm', 'group-dm')),
  direct_key text unique,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  check ((kind = 'dm') = (direct_key is not null))
);

create table if not exists public.dm_participants (
  thread_id uuid not null references public.dm_threads(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  last_read_at timestamptz,
  primary key (thread_id, user_id)
);
create index if not exists dm_participants_user_idx on public.dm_participants(user_id);

create table if not exists public.dm_messages (
  id uuid primary key default gen_random_uuid(),
  thread_id uuid not null references public.dm_threads(id) on delete cascade,
  sender_id uuid not null references auth.users(id),
  message text not null check (length(trim(message)) > 0),
  created_at timestamptz not null default now()
);
alter table public.dm_messages add column if not exists edited_at timestamptz;
alter table public.dm_messages add column if not exists text text;
update public.dm_messages set text = message where text is null;
create index if not exists dm_messages_thread_time_idx on public.dm_messages(thread_id, created_at);

create table if not exists public.push_subscriptions (
  endpoint text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  subscription jsonb not null
);

create or replace function public.create_schoolbag_profile()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, full_name)
  values (new.id, coalesce(nullif(trim(new.raw_user_meta_data->>'full_name'), ''), 'Parent'))
  on conflict (id) do nothing;
  return new;
end;
$$;
revoke all on function public.create_schoolbag_profile() from public, anon, authenticated;
drop trigger if exists schoolbag_create_profile on auth.users;
create trigger schoolbag_create_profile after insert on auth.users
for each row execute function public.create_schoolbag_profile();
insert into public.profiles (id, full_name)
select id, coalesce(nullif(trim(raw_user_meta_data->>'full_name'), ''), 'Parent') from auth.users
on conflict (id) do nothing;

create or replace function public.is_dm_participant(target_thread uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.dm_participants where thread_id = target_thread and user_id = auth.uid());
$$;
revoke all on function public.is_dm_participant(uuid) from public, anon;
grant execute on function public.is_dm_participant(uuid) to authenticated;

create or replace function public.start_dm_thread(recipient_ids uuid[])
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  caller uuid := auth.uid();
  recipients uuid[];
  thread_id uuid;
  pair_key text;
begin
  if caller is null then raise exception 'Sign in required'; end if;
  select array_agg(distinct recipient order by recipient) into recipients
  from unnest(recipient_ids) as recipient where recipient is not null and recipient <> caller;
  if coalesce(cardinality(recipients), 0) = 0 then raise exception 'Select at least one recipient'; end if;
  if (select count(*) from public.profiles where id = any(recipients)) <> cardinality(recipients) then
    raise exception 'Recipient not found';
  end if;
  if cardinality(recipients) = 1 then
    pair_key := least(caller::text, recipients[1]::text) || ':' || greatest(caller::text, recipients[1]::text);
    insert into public.dm_threads (kind, direct_key, created_by) values ('dm', pair_key, caller)
    on conflict (direct_key) do update set direct_key = excluded.direct_key returning id into thread_id;
  else
    insert into public.dm_threads (kind, created_by) values ('group-dm', caller) returning id into thread_id;
  end if;
  insert into public.dm_participants (thread_id, user_id)
  select thread_id, member from unnest(array_append(recipients, caller)) as member
  on conflict do nothing;
  return thread_id;
end;
$$;
revoke all on function public.start_dm_thread(uuid[]) from public, anon;
grant execute on function public.start_dm_thread(uuid[]) to authenticated;

alter table public.profiles enable row level security;
alter table public.dm_threads enable row level security;
alter table public.dm_participants enable row level security;
alter table public.dm_messages enable row level security;
alter table public.push_subscriptions enable row level security;

drop policy if exists schoolbag_profiles_read on public.profiles;
create policy schoolbag_profiles_read on public.profiles for select to authenticated using (true);
drop policy if exists schoolbag_threads_read on public.dm_threads;
create policy schoolbag_threads_read on public.dm_threads for select to authenticated using (public.is_dm_participant(id));
drop policy if exists schoolbag_participants_read on public.dm_participants;
create policy schoolbag_participants_read on public.dm_participants for select to authenticated using (public.is_dm_participant(thread_id));
drop policy if exists schoolbag_participants_update on public.dm_participants;
create policy schoolbag_participants_update on public.dm_participants for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists schoolbag_messages_read on public.dm_messages;
create policy schoolbag_messages_read on public.dm_messages for select to authenticated using (public.is_dm_participant(thread_id));
drop policy if exists schoolbag_messages_insert on public.dm_messages;
create policy schoolbag_messages_insert on public.dm_messages for insert to authenticated with check (sender_id = auth.uid() and public.is_dm_participant(thread_id));
drop policy if exists schoolbag_messages_update on public.dm_messages;
create policy schoolbag_messages_update on public.dm_messages for update to authenticated using (sender_id = auth.uid() and public.is_dm_participant(thread_id)) with check (sender_id = auth.uid() and public.is_dm_participant(thread_id));
drop policy if exists schoolbag_messages_delete on public.dm_messages;
create policy schoolbag_messages_delete on public.dm_messages for delete to authenticated using (sender_id = auth.uid() and public.is_dm_participant(thread_id));
drop policy if exists schoolbag_push_own on public.push_subscriptions;
create policy schoolbag_push_own on public.push_subscriptions for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

revoke all on public.profiles, public.dm_threads, public.dm_participants, public.dm_messages, public.push_subscriptions from anon, authenticated;
grant select on public.profiles, public.dm_threads, public.dm_participants, public.dm_messages to authenticated;
grant update (last_read_at) on public.dm_participants to authenticated;
grant insert (thread_id, sender_id, message, text) on public.dm_messages to authenticated;
grant update (message, text, edited_at), delete on public.dm_messages to authenticated;
grant select, insert, update, delete on public.push_subscriptions to authenticated;

do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'dm_messages') then
    alter publication supabase_realtime add table public.dm_messages;
  end if;
end;
$$;