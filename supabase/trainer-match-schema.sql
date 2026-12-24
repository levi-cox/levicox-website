-- ============================================================================
-- Levi Cox Fitness — Trainer Match
-- Private backend for connecting clients with personal trainers.
--
-- Run this once in Supabase: Dashboard → SQL Editor → New query → paste → Run.
-- Safe to re-run: it drops and recreates functions/policies, and only creates
-- tables that don't exist yet.
--
-- Privacy model (double opt-in):
--   1. Client submits intake        → only Levi (admin) can see it.
--   2. Levi sends an intro          → trainer sees an ANONYMOUS summary
--                                      (goals, area, availability, injured body
--                                      areas, budget) — no name or contact.
--   3. Trainer accepts              → client sees the trainer's profile.
--   4. Client confirms              → both see each other's contact details,
--                                      and the trainer can see the client's
--                                      health details (only if the client
--                                      consented to share them).
-- Status columns (trainer approval, match stage) can only be changed through
-- the functions at the bottom, never by direct table writes.
-- ============================================================================

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table if not exists public.profiles (
  id                uuid primary key references auth.users(id) on delete cascade,
  role              text not null default 'client' check (role in ('client','trainer','admin')),
  full_name         text,
  email             text,
  phone             text,
  preferred_contact text check (preferred_contact in ('email','phone','text','whatsapp','instagram')),
  instagram         text,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);

create table if not exists public.trainers (
  id                  uuid primary key references public.profiles(id) on delete cascade,
  status              text not null default 'pending' check (status in ('pending','approved','paused','rejected')),
  market              text not null default 'miami',
  display_name        text,                       -- e.g. "Jordan M." — shown to clients before contact exchange
  headline            text,
  bio                 text,
  photo_url           text,
  gender              text,
  languages           text[] not null default '{English}',
  years_experience    text,
  certifications      text[] not null default '{}',
  cert_details        text,
  cert_verified       boolean not null default false,   -- admin only
  has_insurance       boolean,
  cpr_certified       boolean,
  website             text,
  specialties         text[] not null default '{}',     -- same values as clients.goals
  populations         text[] not null default '{}',     -- same values as clients.populations
  injury_experience   text[] not null default '{}',     -- same values as clients.injury_areas
  coaching_styles     text[] not null default '{}',
  formats             text[] not null default '{}',     -- gym | home | outdoor | virtual
  gyms                text,
  service_areas       text[] not null default '{}',     -- neighborhoods
  travels             boolean not null default false,
  availability        text[] not null default '{}',     -- tokens like 'mon_morning'
  accepting_clients   boolean not null default true,
  max_new_clients     int,
  rate_min            int,
  rate_max            int,
  offers_packages     boolean,
  offers_free_consult boolean,
  consent_terms       boolean not null default false,
  consent_at          timestamptz,
  admin_note          text,                             -- admin only
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now()
);

create table if not exists public.clients (
  id                    uuid primary key references public.profiles(id) on delete cascade,
  status                text not null default 'new' check (status in ('new','matching','matched','paused','closed')),
  market                text not null default 'miami',
  age_range             text,
  gender                text,
  primary_goal          text,
  goals                 text[] not null default '{}',
  goal_detail           text,
  experience_level      text,
  current_activity      text,
  populations           text[] not null default '{}',
  formats               text[] not null default '{}',
  neighborhood          text,
  gym_name              text,
  sessions_per_week     text,
  session_length        text,
  start_timeline        text,
  availability          text[] not null default '{}',
  budget_max            int,
  trainer_gender_pref   text default 'any',
  coaching_styles       text[] not null default '{}',
  language_pref         text default 'English',
  injury_areas          text[] not null default '{}',   -- body areas only; details live in client_health
  heard_from            text,
  consent_terms         boolean not null default false,
  consent_share_health  boolean not null default false,
  consent_at            timestamptz,
  admin_note            text,                           -- admin only
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now()
);

-- Sensitive health data, kept in its own table with the strictest access rule.
create table if not exists public.client_health (
  client_id          uuid primary key references public.clients(id) on delete cascade,
  injuries           jsonb not null default '[]',   -- [{area, detail, status, cleared}]
  parq               jsonb not null default '{}',   -- PAR-Q+ yes/no answers
  conditions         text,
  pregnancy_status   text,
  emergency_name     text,
  emergency_phone    text,
  notes_for_trainer  text,
  updated_at         timestamptz not null default now()
);

create table if not exists public.matches (
  id                    uuid primary key default gen_random_uuid(),
  client_id             uuid not null references public.clients(id) on delete cascade,
  trainer_id            uuid not null references public.trainers(id) on delete cascade,
  score                 int,
  breakdown             jsonb,
  status                text not null default 'suggested' check (status in (
                          'suggested',         -- auto-scored, visible to admin only
                          'offered',           -- admin sent intro to trainer
                          'trainer_accepted',  -- trainer said yes; client can now see trainer
                          'trainer_declined',
                          'client_confirmed',  -- connected: contact details exchanged
                          'client_declined',
                          'ended',
                          'withdrawn')),
  admin_note            text,
  trainer_note          text,                -- trainer's message to the client when accepting
  decline_reason        text,
  offered_at            timestamptz,
  trainer_responded_at  timestamptz,
  client_responded_at   timestamptz,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),
  unique (client_id, trainer_id)
);

create index if not exists matches_client_idx  on public.matches (client_id);
create index if not exists matches_trainer_idx on public.matches (trainer_id);
create index if not exists matches_status_idx  on public.matches (status);
create index if not exists trainers_status_idx on public.trainers (status, market);
create index if not exists clients_status_idx  on public.clients (status, market);

-- ---------------------------------------------------------------------------
-- updated_at + new-user triggers
-- ---------------------------------------------------------------------------

create or replace function public.touch_updated_at() returns trigger
language plpgsql as $$ begin new.updated_at := now(); return new; end $$;

do $$ declare t text; begin
  foreach t in array array['profiles','trainers','clients','client_health','matches'] loop
    execute format('drop trigger if exists touch_%1$s on public.%1$s', t);
    execute format('create trigger touch_%1$s before update on public.%1$s for each row execute function public.touch_updated_at()', t);
  end loop;
end $$;

-- Every new auth user gets a profile. Role comes from sign-up metadata, but can
-- only ever be 'client' or 'trainer' — admin is granted by hand (see README).
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare r text := coalesce(new.raw_user_meta_data->>'role', 'client');
begin
  if r not in ('client','trainer') then r := 'client'; end if;
  insert into public.profiles (id, email, role) values (new.id, new.email, r)
  on conflict (id) do nothing;
  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------------
-- Helpers used by policies
-- ---------------------------------------------------------------------------

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and role = 'admin')
$$;

create or replace function public.my_role() returns text
language sql stable security definer set search_path = public as $$
  select role from profiles where id = auth.uid()
$$;

-- Does the current user share a match with this person at one of these stages?
create or replace function public.has_match_with(other uuid, stages text[]) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from matches m
    where m.status = any(stages)
      and ((m.client_id = auth.uid() and m.trainer_id = other)
        or (m.trainer_id = auth.uid() and m.client_id = other))
  )
$$;

-- ---------------------------------------------------------------------------
-- Privileges: lock tables down, then grant only the columns users may write.
-- ---------------------------------------------------------------------------

revoke all on public.profiles, public.trainers, public.clients, public.client_health, public.matches from anon, authenticated;

grant select on public.profiles, public.trainers, public.clients, public.client_health, public.matches to authenticated;

grant update (full_name, phone, preferred_contact, instagram) on public.profiles to authenticated;

grant insert (id, market, display_name, headline, bio, photo_url, gender, languages, years_experience,
  certifications, cert_details, has_insurance, cpr_certified, website, specialties, populations,
  injury_experience, coaching_styles, formats, gyms, service_areas, travels, availability,
  accepting_clients, max_new_clients, rate_min, rate_max, offers_packages, offers_free_consult,
  consent_terms, consent_at) on public.trainers to authenticated;
grant update (display_name, headline, bio, photo_url, gender, languages, years_experience,
  certifications, cert_details, has_insurance, cpr_certified, website, specialties, populations,
  injury_experience, coaching_styles, formats, gyms, service_areas, travels, availability,
  accepting_clients, max_new_clients, rate_min, rate_max, offers_packages, offers_free_consult,
  consent_terms, consent_at) on public.trainers to authenticated;

grant insert (id, market, age_range, gender, primary_goal, goals, goal_detail, experience_level,
  current_activity, populations, formats, neighborhood, gym_name, sessions_per_week, session_length,
  start_timeline, availability, budget_max, trainer_gender_pref, coaching_styles, language_pref,
  injury_areas, heard_from, consent_terms, consent_share_health, consent_at) on public.clients to authenticated;
grant update (age_range, gender, primary_goal, goals, goal_detail, experience_level,
  current_activity, populations, formats, neighborhood, gym_name, sessions_per_week, session_length,
  start_timeline, availability, budget_max, trainer_gender_pref, coaching_styles, language_pref,
  injury_areas, heard_from, consent_terms, consent_share_health, consent_at) on public.clients to authenticated;

grant insert (client_id, injuries, parq, conditions, pregnancy_status, emergency_name, emergency_phone,
  notes_for_trainer) on public.client_health to authenticated;
grant update (injuries, parq, conditions, pregnancy_status, emergency_name, emergency_phone,
  notes_for_trainer) on public.client_health to authenticated;

-- The forms save with "insert or update" (upsert), which also writes the key
-- columns. RLS below still pins every row to its owner (id = auth.uid()).
grant update (id, market) on public.clients to authenticated;
grant update (id, market) on public.trainers to authenticated;
grant update (client_id) on public.client_health to authenticated;

-- matches: no direct writes at all — only through the functions below.

-- ---------------------------------------------------------------------------
-- Row-level security
-- ---------------------------------------------------------------------------

alter table public.profiles      enable row level security;
alter table public.trainers      enable row level security;
alter table public.clients       enable row level security;
alter table public.client_health enable row level security;
alter table public.matches       enable row level security;

do $$ declare r record; begin
  for r in select policyname, tablename from pg_policies
           where schemaname = 'public' and tablename in ('profiles','trainers','clients','client_health','matches') loop
    execute format('drop policy if exists %I on public.%I', r.policyname, r.tablename);
  end loop;
end $$;

-- profiles (contact details): yourself, admin, or someone you're connected with.
create policy profiles_select on public.profiles for select to authenticated using (
  id = auth.uid() or public.is_admin()
  or public.has_match_with(id, array['client_confirmed','ended'])
);
create policy profiles_update on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- trainers: yourself, admin, or a client whose intro the trainer accepted.
create policy trainers_select on public.trainers for select to authenticated using (
  id = auth.uid() or public.is_admin()
  or public.has_match_with(id, array['trainer_accepted','client_confirmed','ended'])
);
create policy trainers_insert on public.trainers for insert to authenticated
  with check (id = auth.uid() and public.my_role() in ('trainer','admin'));
create policy trainers_update on public.trainers for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- clients (anonymous intake, no name/contact): yourself, admin, or a trainer
-- who has been sent an intro for you.
create policy clients_select on public.clients for select to authenticated using (
  id = auth.uid() or public.is_admin()
  or public.has_match_with(id, array['offered','trainer_accepted','client_confirmed','ended'])
);
create policy clients_insert on public.clients for insert to authenticated
  with check (id = auth.uid() and public.my_role() in ('client','admin'));
create policy clients_update on public.clients for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- client_health: yourself, admin, or your CONFIRMED trainer — and only if you consented.
create policy health_select on public.client_health for select to authenticated using (
  client_id = auth.uid() or public.is_admin()
  or (public.has_match_with(client_id, array['client_confirmed'])
      and exists (select 1 from public.clients c where c.id = client_id and c.consent_share_health))
);
create policy health_insert on public.client_health for insert to authenticated
  with check (client_id = auth.uid());
create policy health_update on public.client_health for update to authenticated
  using (client_id = auth.uid()) with check (client_id = auth.uid());

-- matches: admin sees all; trainers see their intros; clients only see a
-- match once the trainer has said yes.
create policy matches_select on public.matches for select to authenticated using (
  public.is_admin()
  or (trainer_id = auth.uid() and status <> 'suggested')
  or (client_id = auth.uid() and status in ('trainer_accepted','client_confirmed','client_declined','ended'))
);

-- ---------------------------------------------------------------------------
-- Matching engine
-- 100-point score: location 20 · availability 20 · goals 25 · injuries 10
--                  budget 10 · coaching style 10 · population fit 5
-- Hard filters: approved + accepting, same market, at least one shared
-- format, trainer gender / language preference, not previously declined.
-- ---------------------------------------------------------------------------

drop function if exists public.score_trainers(uuid);
create or replace function public.score_trainers(p_client uuid)
returns table (trainer_id uuid, score int, breakdown jsonb)
language plpgsql stable security definer set search_path = public as $$
declare c public.clients%rowtype;
begin
  if not public.is_admin() then raise exception 'admin only'; end if;
  select * into c from public.clients where id = p_client;
  if not found then return; end if;

  return query
  with base as (
    select t.*,
      (select count(*) from unnest(t.availability) a where a = any(c.availability))::int   as avail_n,
      (select count(*) from unnest(c.goals) g where g = any(t.specialties))::int            as goal_n,
      (select count(*) from unnest(c.injury_areas) i where i = any(t.injury_experience))::int as inj_n,
      coalesce(array_length(c.injury_areas, 1), 0)                                          as inj_total,
      (select count(*) from unnest(c.coaching_styles) s where s = any(t.coaching_styles))::int as style_n,
      (select count(*) from unnest(c.populations) p where p = any(t.populations))::int      as pop_n
    from public.trainers t
    where t.status = 'approved'
      and t.accepting_clients
      and t.market = c.market
      and t.formats && c.formats
      and (coalesce(c.trainer_gender_pref, 'any') = 'any' or t.gender = c.trainer_gender_pref)
      and (coalesce(c.language_pref, 'English') = 'English' or c.language_pref = any(t.languages))
      and not exists (
        select 1 from public.matches m
        where m.client_id = c.id and m.trainer_id = t.id
          and m.status in ('trainer_declined','client_declined','withdrawn'))
  ),
  scored as (
    select b.id,
      (case
         when c.neighborhood is not null and c.neighborhood = any(b.service_areas) then 20
         when 'virtual' = any(c.formats) and 'virtual' = any(b.formats) then 15
         when b.travels and 'home' = any(c.formats) then 10
         else 0 end) as s_loc,
      (least(b.avail_n, 6) * 20 / 6) as s_avail,
      ((case when c.primary_goal = any(b.specialties) then 13 else 0 end)
        + least(b.goal_n * 4, 12)) as s_goal,
      (case when b.inj_total = 0 then 10 else b.inj_n * 10 / b.inj_total end) as s_inj,
      (case
         when c.budget_max is null or b.rate_min is null then 5
         when c.budget_max >= b.rate_min then 10
         when c.budget_max >= b.rate_min * 0.85 then 5
         else 0 end) as s_budget,
      (case when coalesce(array_length(c.coaching_styles, 1), 0) = 0 then 5
            else least(b.style_n * 5, 10) end) as s_style,
      (case when coalesce(array_length(c.populations, 1), 0) = 0 then 5
            else least(b.pop_n * 5, 5) end) as s_pop,
      b.avail_n
    from base b
  )
  select s.id,
    (s.s_loc + s.s_avail + s.s_goal + s.s_inj + s.s_budget + s.s_style + s.s_pop)::int,
    jsonb_build_object(
      'location', s.s_loc, 'availability', s.s_avail, 'goals', s.s_goal,
      'injuries', s.s_inj, 'budget', s.s_budget, 'style', s.s_style,
      'population', s.s_pop, 'shared_slots', s.avail_n)
  from scored s
  order by 2 desc;
end $$;

-- Admin: score trainers for a client and save the top N as 'suggested'.
drop function if exists public.admin_suggest_matches(uuid, int);
create or replace function public.admin_suggest_matches(p_client uuid, p_limit int default 5)
returns setof public.matches
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'admin only'; end if;

  insert into public.matches (client_id, trainer_id, score, breakdown, status)
  select p_client, s.trainer_id, s.score, s.breakdown, 'suggested'
  from public.score_trainers(p_client) s
  limit p_limit
  on conflict (client_id, trainer_id) do update
    set score = excluded.score, breakdown = excluded.breakdown
    where public.matches.status = 'suggested';

  return query select * from public.matches where client_id = p_client order by score desc nulls last;
end $$;

-- Admin: send an intro to the trainer.
drop function if exists public.admin_offer_match(uuid, text);
create or replace function public.admin_offer_match(p_match uuid, p_note text default null)
returns public.matches
language plpgsql security definer set search_path = public as $$
declare m public.matches;
begin
  if not public.is_admin() then raise exception 'admin only'; end if;
  update public.matches set status = 'offered', offered_at = now(), admin_note = coalesce(p_note, admin_note)
   where id = p_match and status in ('suggested','withdrawn') returning * into m;
  if m.id is null then raise exception 'match not found or already sent'; end if;
  update public.clients set status = 'matching' where id = m.client_id and status = 'new';
  return m;
end $$;

-- Admin: withdraw or end a match.
drop function if exists public.admin_set_match_status(uuid, text);
create or replace function public.admin_set_match_status(p_match uuid, p_status text)
returns public.matches
language plpgsql security definer set search_path = public as $$
declare m public.matches;
begin
  if not public.is_admin() then raise exception 'admin only'; end if;
  if p_status not in ('withdrawn','ended','suggested') then raise exception 'invalid status'; end if;
  update public.matches set status = p_status where id = p_match returning * into m;
  return m;
end $$;

-- Admin: approve / pause / reject a trainer, verify credentials, add notes.
drop function if exists public.admin_set_trainer(uuid, text, boolean, text);
create or replace function public.admin_set_trainer(p_trainer uuid, p_status text default null,
  p_verified boolean default null, p_note text default null)
returns public.trainers
language plpgsql security definer set search_path = public as $$
declare t public.trainers;
begin
  if not public.is_admin() then raise exception 'admin only'; end if;
  if p_status is not null and p_status not in ('pending','approved','paused','rejected') then
    raise exception 'invalid status'; end if;
  update public.trainers set
    status = coalesce(p_status, status),
    cert_verified = coalesce(p_verified, cert_verified),
    admin_note = coalesce(p_note, admin_note)
  where id = p_trainer returning * into t;
  return t;
end $$;

-- Admin: change a client's status or add notes.
drop function if exists public.admin_set_client(uuid, text, text);
create or replace function public.admin_set_client(p_client uuid, p_status text default null, p_note text default null)
returns public.clients
language plpgsql security definer set search_path = public as $$
declare c public.clients;
begin
  if not public.is_admin() then raise exception 'admin only'; end if;
  update public.clients set status = coalesce(p_status, status), admin_note = coalesce(p_note, admin_note)
   where id = p_client returning * into c;
  return c;
end $$;

-- Trainer: accept or decline an intro.
drop function if exists public.trainer_respond(uuid, boolean, text);
create or replace function public.trainer_respond(p_match uuid, p_accept boolean, p_note text default null)
returns public.matches
language plpgsql security definer set search_path = public as $$
declare m public.matches;
begin
  update public.matches set
    status = case when p_accept then 'trainer_accepted' else 'trainer_declined' end,
    trainer_note = case when p_accept then p_note else trainer_note end,
    decline_reason = case when p_accept then decline_reason else p_note end,
    trainer_responded_at = now()
  where id = p_match and trainer_id = auth.uid() and status = 'offered'
  returning * into m;
  if m.id is null then raise exception 'intro not found or already answered'; end if;
  return m;
end $$;

-- Client: confirm or pass on a trainer who accepted.
drop function if exists public.client_respond(uuid, boolean, text);
create or replace function public.client_respond(p_match uuid, p_accept boolean, p_reason text default null)
returns public.matches
language plpgsql security definer set search_path = public as $$
declare m public.matches;
begin
  update public.matches set
    status = case when p_accept then 'client_confirmed' else 'client_declined' end,
    decline_reason = case when p_accept then decline_reason else p_reason end,
    client_responded_at = now()
  where id = p_match and client_id = auth.uid() and status = 'trainer_accepted'
  returning * into m;
  if m.id is null then raise exception 'match not found or already answered'; end if;
  if p_accept then
    update public.clients set status = 'matched' where id = auth.uid();
  end if;
  return m;
end $$;

revoke all on function public.score_trainers(uuid) from public, anon;
grant execute on function
  public.score_trainers(uuid),
  public.admin_suggest_matches(uuid, int),
  public.admin_offer_match(uuid, text),
  public.admin_set_match_status(uuid, text),
  public.admin_set_trainer(uuid, text, boolean, text),
  public.admin_set_client(uuid, text, text),
  public.trainer_respond(uuid, boolean, text),
  public.client_respond(uuid, boolean, text)
to authenticated;

-- ---------------------------------------------------------------------------
-- Storage: trainer profile photos (public bucket, each trainer writes only
-- inside a folder named with their own user id).
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('trainer-photos', 'trainer-photos', true, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

drop policy if exists "trainer photos insert" on storage.objects;
drop policy if exists "trainer photos update" on storage.objects;
drop policy if exists "trainer photos delete" on storage.objects;
drop policy if exists "trainer photos select" on storage.objects;

-- Upserting a photo also needs SELECT on the user's own files.
create policy "trainer photos select" on storage.objects for select to authenticated
  using (bucket_id = 'trainer-photos' and (storage.foldername(name))[1] = auth.uid()::text);

create policy "trainer photos insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'trainer-photos' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "trainer photos update" on storage.objects for update to authenticated
  using (bucket_id = 'trainer-photos' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "trainer photos delete" on storage.objects for delete to authenticated
  using (bucket_id = 'trainer-photos' and (storage.foldername(name))[1] = auth.uid()::text);

-- ---------------------------------------------------------------------------
-- New-submission email alerts
-- On the first insert into clients or trainers, email Levi a short summary
-- through FormSubmit. The email is queued in private.alert_outbox and sent in
-- the background (pg_net), so it never blocks a sign-up. A job every 10 minutes
-- resends anything not confirmed (5 tries). Health details (client_health,
-- injury areas) are never sent. Replaced a Zapier webhook on 24 Dec 2026.
-- ---------------------------------------------------------------------------
create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron;
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table if not exists private.alert_outbox (
  id          bigint generated always as identity primary key,
  created_at  timestamptz not null default now(),
  body        jsonb not null,
  request     bigint,
  tries       int not null default 0,
  tried_at    timestamptz,
  sent_at     timestamptz
);
revoke all on private.alert_outbox from public, anon, authenticated;

create or replace function private.send_alert(p_id bigint) returns void
language plpgsql security definer set search_path = '' as $$
declare b jsonb; r bigint;
begin
  select body into b from private.alert_outbox where id = p_id and sent_at is null;
  if b is null then return; end if;
  r := net.http_post(
    url := 'https://formsubmit.co/ajax/levicoxfitness@gmail.com',
    body := b || '{"_template":"table","_captcha":"false"}'::jsonb,
    headers := '{"Content-Type":"application/json","Accept":"application/json","Origin":"https://levicox.com","Referer":"https://levicox.com/find-a-trainer/"}'::jsonb,
    timeout_milliseconds := 240000);
  update private.alert_outbox set request = r, tries = tries + 1, tried_at = now() where id = p_id;
end $$;

create or replace function private.check_alerts() returns void
language plpgsql security definer set search_path = '' as $$
declare a record;
begin
  update private.alert_outbox o set sent_at = now()
    from net._http_response h
   where o.sent_at is null and h.id = o.request
     and h.status_code = 200 and h.content ~ '"success"\s*:\s*"?true';
  for a in select id from private.alert_outbox
            where sent_at is null and tries < 5
              and coalesce(tried_at, created_at) < now() - interval '8 minutes'
            order by created_at limit 20
  loop perform private.send_alert(a.id); end loop;
  delete from private.alert_outbox where sent_at < now() - interval '7 days';
end $$;
revoke all on all functions in schema private from public, anon, authenticated;

create or replace function public.notify_new_submission()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  p public.profiles%rowtype;
  who text;
  b jsonb;
  v_id bigint;
begin
  select * into p from public.profiles where id = new.id;
  who := coalesce(nullif(regexp_replace(btrim(p.full_name), '\s+', ' ', 'g'), ''), 'Someone');

  if tg_table_name = 'clients' then
    b := jsonb_build_object(
      '_subject', 'New client sign-up: ' || who,
      'name', who, 'email', p.email, 'phone', coalesce(p.phone, '-'),
      'prefers', coalesce(p.preferred_contact, '-'),
      'main_goal', coalesce(case new.primary_goal
        when 'lose_fat' then 'Lose body fat' when 'build_muscle' then 'Build muscle'
        when 'strength' then 'Get stronger' when 'general_health' then 'General fitness'
        when 'performance' then 'Sport performance' when 'mobility' then 'Move pain-free'
        when 'injury_return' then 'Come back from injury' when 'pre_postnatal' then 'Pre / postnatal'
        when 'consistency' then 'Build the habit' else new.primary_goal end, '-'),
      'area', coalesce(new.neighborhood, '-'),
      'formats', coalesce(nullif(array_to_string(new.formats, ', '), ''), '-'),
      'sessions_per_week', coalesce(new.sessions_per_week, '-'),
      'start', coalesce(new.start_timeline, '-'),
      'budget', coalesce(case new.budget_max when 60 then 'Under $60' when 80 then '$60-80'
        when 100 then '$80-100' when 130 then '$100-130' when 999 then '$130+'
        else new.budget_max::text end, '-'),
      'next_step', 'Open the Clients tab and tap Find matches: https://levicox.com/find-a-trainer/dashboard/');
  else
    b := jsonb_build_object(
      '_subject', 'New trainer application: ' || who,
      'name', who, 'email', p.email, 'phone', coalesce(p.phone, '-'),
      'prefers', coalesce(p.preferred_contact, '-'),
      'headline', coalesce(new.headline, '-'),
      'years_experience', coalesce(new.years_experience, '-'),
      'certifications', coalesce(nullif(array_to_string(new.certifications, ', '), ''), '-'),
      'areas', coalesce(nullif(array_to_string(new.service_areas, ', '), ''), '-'),
      'formats', coalesce(nullif(array_to_string(new.formats, ', '), ''), '-'),
      'rates', '$' || coalesce(new.rate_min::text, '-') || ' to $' || coalesce(new.rate_max::text, '-') || ' per session',
      'next_step', 'Check their certifications, then approve them in the Trainers tab: https://levicox.com/find-a-trainer/dashboard/');
  end if;

  insert into private.alert_outbox (body) values (jsonb_strip_nulls(b)) returning id into v_id;
  begin
    perform private.send_alert(v_id);
  exception when others then null;  -- the retry job picks it up
  end;
  return new;
exception when others then
  return new;  -- an alert failure must never block a sign-up
end;
$$;

revoke all on function public.notify_new_submission() from public, anon, authenticated;

select cron.schedule('find-a-trainer-alerts', '*/10 * * * *', 'select private.check_alerts()');

drop trigger if exists clients_notify_new on public.clients;
create trigger clients_notify_new after insert on public.clients
  for each row execute function public.notify_new_submission();

drop trigger if exists trainers_notify_new on public.trainers;
create trigger trainers_notify_new after insert on public.trainers
  for each row execute function public.notify_new_submission();

-- ---------------------------------------------------------------------------
-- Share a trainer's profile with a client (admin only)
-- Levi creates a share link from the dashboard. Anyone with the link sees the
-- trainer's public profile (no account needed). Contact details are left out
-- unless Levi ticks "include contact details" for that link. Links expire
-- after 30 days, stop working if the trainer is no longer approved, and can
-- be revoked.
-- ---------------------------------------------------------------------------
create table if not exists public.trainer_shares (
  token           text primary key default replace(gen_random_uuid()::text, '-', ''),
  trainer_id      uuid not null references public.trainers(id) on delete cascade,
  client_id       uuid references public.clients(id) on delete set null,
  include_contact boolean not null default false,
  created_by      uuid references public.profiles(id) on delete set null,
  created_at      timestamptz not null default now(),
  expires_at      timestamptz not null default now() + interval '30 days',
  revoked         boolean not null default false,
  views           int not null default 0,
  last_viewed_at  timestamptz
);
create index if not exists trainer_shares_trainer_idx on public.trainer_shares (trainer_id);
alter table public.trainer_shares enable row level security;
drop policy if exists trainer_shares_admin on public.trainer_shares;
create policy trainer_shares_admin on public.trainer_shares for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
revoke all on public.trainer_shares from anon;
grant select, update (revoked) on public.trainer_shares to authenticated;

create or replace function public.admin_share_trainer(p_trainer uuid, p_client uuid default null, p_include_contact boolean default false)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_token text;
begin
  if not public.is_admin() then raise exception 'Not allowed'; end if;
  if not exists (select 1 from public.trainers where id = p_trainer and status = 'approved') then
    raise exception 'Only approved trainers can be shared';
  end if;
  select token into v_token from public.trainer_shares
   where trainer_id = p_trainer and client_id is not distinct from p_client
     and include_contact = p_include_contact and not revoked
     and expires_at > now() + interval '7 days'
   order by created_at desc limit 1;
  if v_token is null then
    insert into public.trainer_shares (trainer_id, client_id, include_contact, created_by)
    values (p_trainer, p_client, p_include_contact, auth.uid())
    returning token into v_token;
  end if;
  return v_token;
end;
$$;
revoke all on function public.admin_share_trainer(uuid, uuid, boolean) from public, anon;
grant execute on function public.admin_share_trainer(uuid, uuid, boolean) to authenticated;

create or replace function public.get_shared_trainer(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare s public.trainer_shares%rowtype; t public.trainers%rowtype; p public.profiles%rowtype; cfirst text; out jsonb;
begin
  select * into s from public.trainer_shares where token = p_token;
  if not found or s.revoked or s.expires_at < now() then return null; end if;
  select * into t from public.trainers where id = s.trainer_id and status = 'approved';
  if not found then return null; end if;
  select * into p from public.profiles where id = t.id;
  if s.client_id is not null then
    select split_part(coalesce(full_name, ''), ' ', 1) into cfirst from public.profiles where id = s.client_id;
  end if;

  update public.trainer_shares set views = views + 1, last_viewed_at = now() where token = p_token;

  out := jsonb_build_object(
    'name', coalesce(t.display_name, p.full_name),
    'headline', t.headline, 'bio', t.bio, 'photo_url', t.photo_url,
    'languages', to_jsonb(t.languages), 'years_experience', t.years_experience,
    'certifications', to_jsonb(t.certifications), 'cert_verified', t.cert_verified,
    'has_insurance', t.has_insurance, 'cpr_certified', t.cpr_certified,
    'specialties', to_jsonb(t.specialties), 'populations', to_jsonb(t.populations),
    'injury_experience', to_jsonb(t.injury_experience), 'coaching_styles', to_jsonb(t.coaching_styles),
    'formats', to_jsonb(t.formats), 'gyms', t.gyms, 'service_areas', to_jsonb(t.service_areas),
    'travels', t.travels, 'availability', to_jsonb(t.availability),
    'accepting_clients', t.accepting_clients,
    'rate_min', t.rate_min, 'rate_max', t.rate_max,
    'offers_packages', t.offers_packages, 'offers_free_consult', t.offers_free_consult,
    'website', t.website,
    'for_client', nullif(cfirst, ''),
    'expires_at', s.expires_at);
  if s.include_contact then
    out := out || jsonb_build_object('contact', jsonb_build_object(
      'full_name', p.full_name, 'email', p.email, 'phone', p.phone,
      'preferred_contact', p.preferred_contact, 'instagram', p.instagram));
  end if;
  return out;
end;
$$;
revoke all on function public.get_shared_trainer(text) from public;
grant execute on function public.get_shared_trainer(text) to anon, authenticated;
