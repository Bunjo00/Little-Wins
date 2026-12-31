-- Paste all of this into Supabase > SQL Editor and press Run.
-- Safe to run again: it never deletes anything or changes your codes.

create table if not exists public.cal_config (
  id int primary key default 1 check (id = 1),
  giver_key text not null default replace(gen_random_uuid()::text, '-', ''),
  her_key   text not null default replace(gen_random_uuid()::text, '-', ''),
  settings jsonb not null default '{}'
);
create table if not exists public.cal_days (
  day date primary key,
  status text not null check (status in ('won', 'hard'))
);
create table if not exists public.cal_notes (
  slot text primary key check (slot ~ '^(\d{4}-\d{2}-\d{2}h?|m\d{1,4}|moment|slip)$'),
  body text not null default '',
  media jsonb not null default '[]'
);
alter table public.cal_notes drop constraint if exists cal_notes_slot_check;
alter table public.cal_notes add constraint cal_notes_slot_check check (slot ~ '^(\d{4}-\d{2}-\d{2}h?|m\d{1,4}|moment|slip)$');
insert into public.cal_config (id) values (1) on conflict do nothing;

-- Nobody can touch the tables directly; everything goes through the functions below.
alter table public.cal_config enable row level security;
alter table public.cal_days   enable row level security;
alter table public.cal_notes  enable row level security;
revoke all on public.cal_config, public.cal_days, public.cal_notes from anon, authenticated;

create or replace function public.cal_role(k text) returns text
language plpgsql stable security definer set search_path = '' as $$
declare r text;
begin
  select case when k = giver_key then 'giver' when k = her_key then 'her' end
    into r from public.cal_config where id = 1;
  if r is null then raise exception 'BAD_CODE'; end if;
  return r;
end $$;

create or replace function public.cal_open(k text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare r text := public.cal_role(k);
begin
  return jsonb_build_object(
    'role', r,
    'settings', (select settings from public.cal_config where id = 1),
    'herKey', case when r = 'giver' then (select her_key from public.cal_config where id = 1) end,
    'days', (select coalesce(jsonb_object_agg(day::text, status), '{}') from public.cal_days),
    'slots', (select coalesce(jsonb_agg(slot), '[]') from public.cal_notes));
end $$;

-- Each day can hold two notes: '2027-01-05' opens if it was crossed off, '2027-01-05h' if it was hard.
-- 'm7' is a letter that opens at 7 days in total.
-- Neither is lost: the one that didn't fit opens with the next day of its kind.
create or replace function public.cal_note(k text, p_slot text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare r text := public.cal_role(k);
begin
  if r = 'her' and p_slot not in ('moment', 'slip')
     and not exists (select 1 from public.cal_days
       where day::text || case status when 'hard' then 'h' else '' end = p_slot)
     and not exists (select 1 from public.cal_days d join public.cal_days w on w.day > d.day
       where (d.day::text = p_slot and d.status = 'hard' and w.status = 'won')
          or (d.day::text || 'h' = p_slot and d.status = 'won' and w.status = 'hard'))
     and not (p_slot ~ '^m\d{1,4}$'
       and (select count(*) from public.cal_days where status = 'won') >= substr(p_slot, 2)::int) then
    raise exception 'STILL_SEALED';
  end if;
  return (select jsonb_build_object('body', body, 'media', media)
          from public.cal_notes where slot = p_slot);
end $$;

create or replace function public.cal_save_note(k text, p_slot text, p_body text, p_media jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if public.cal_role(k) <> 'giver' then raise exception 'NOT_ALLOWED'; end if;
  if coalesce(p_body, '') = '' and jsonb_array_length(coalesce(p_media, '[]')) = 0 then
    delete from public.cal_notes where slot = p_slot;
  else
    insert into public.cal_notes (slot, body, media)
    values (p_slot, coalesce(p_body, ''), coalesce(p_media, '[]'))
    on conflict (slot) do update set body = excluded.body, media = excluded.media;
  end if;
end $$;

create or replace function public.cal_mark(k text, p_day date, p_status text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if public.cal_role(k) <> 'her' then raise exception 'NOT_ALLOWED'; end if;
  if p_day > (now() at time zone 'Pacific/Kiritimati')::date then raise exception 'FUTURE_DAY'; end if;
  if p_status is null then
    delete from public.cal_days where day = p_day;
  else
    insert into public.cal_days (day, status) values (p_day, p_status)
    on conflict (day) do update set status = excluded.status;
  end if;
end $$;

create or replace function public.cal_save_settings(k text, p_settings jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if public.cal_role(k) <> 'giver' then raise exception 'NOT_ALLOWED'; end if;
  update public.cal_config set settings = p_settings where id = 1;
end $$;

revoke execute on function public.cal_role(text) from public, anon, authenticated;
grant execute on function public.cal_open(text), public.cal_note(text, text),
  public.cal_save_note(text, text, text, jsonb), public.cal_mark(text, date, text),
  public.cal_save_settings(text, jsonb) to anon;

-- Journal: entries arrive already locked with a password only the writer knows.
alter table public.cal_config add column if not exists journal_lock jsonb;
create table if not exists public.cal_journal (
  day date primary key,
  sealed text not null check (length(sealed) < 400000),
  shared jsonb,
  rev int not null default 1
);
alter table public.cal_journal enable row level security;
revoke all on public.cal_journal from anon, authenticated;

create or replace function public.cal_journal_open(k text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if public.cal_role(k) = 'giver' then
    return jsonb_build_object('shared', (select coalesce(jsonb_object_agg(day::text, shared), '{}')
      from public.cal_journal where shared is not null));
  end if;
  return jsonb_build_object(
    'lock', (select journal_lock from public.cal_config where id = 1),
    'entries', (select coalesce(jsonb_object_agg(day::text,
        jsonb_build_object('sealed', sealed, 'shared', shared is not null, 'rev', rev)), '{}')
      from public.cal_journal));
end $$;

create or replace function public.cal_journal_lock(k text, p_lock jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if public.cal_role(k) <> 'her' then raise exception 'NOT_ALLOWED'; end if;
  update public.cal_config set journal_lock = p_lock where id = 1 and journal_lock is null;
  if not found then raise exception 'ALREADY_LOCKED'; end if;
end $$;

create or replace function public.cal_journal_save(k text, p_day date, p_sealed text, p_shared jsonb, p_rev int) returns int
language plpgsql security definer set search_path = '' as $$
declare cur int;
begin
  if public.cal_role(k) <> 'her' then raise exception 'NOT_ALLOWED'; end if;
  if p_day > (now() at time zone 'Pacific/Kiritimati')::date then raise exception 'FUTURE_DAY'; end if;
  perform 1 from public.cal_config where id = 1 and journal_lock is not null for update;
  if not found then raise exception 'NO_LOCK'; end if;
  select rev into cur from public.cal_journal where day = p_day;
  if coalesce(cur, 0) <> p_rev then raise exception 'STALE'; end if;
  if p_sealed is null then
    delete from public.cal_journal where day = p_day;
    return 0;
  end if;
  insert into public.cal_journal (day, sealed, shared) values (p_day, p_sealed, nullif(p_shared, 'null'::jsonb))
  on conflict (day) do update set sealed = excluded.sealed, shared = excluded.shared, rev = public.cal_journal.rev + 1
  returning rev into cur;
  return cur;
end $$;

create or replace function public.cal_journal_reset(k text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if public.cal_role(k) <> 'her' then raise exception 'NOT_ALLOWED'; end if;
  delete from public.cal_journal where day is not null;
  update public.cal_config set journal_lock = null where id = 1;
end $$;

grant execute on function public.cal_journal_open(text), public.cal_journal_lock(text, jsonb),
  public.cal_journal_save(text, date, text, jsonb, int), public.cal_journal_reset(text) to anon;

-- Your two private codes. Keep "your_code" to yourself.
select giver_key as your_code, her_key as her_code from public.cal_config where id = 1;
