-- Melbourne waitlist (levicox.com/links). Same Supabase project as Trainer Match.
-- The page calls join_melbourne_waitlist(), which saves the sign-up at once. The email
-- to Levi goes out in the background and is retried if the email service does not confirm.
create extension if not exists pg_cron;
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table if not exists public.melbourne_waitlist (
  id              uuid primary key default gen_random_uuid(),
  created_at      timestamptz not null default now(),
  name            text not null check (char_length(name) between 1 and 80),
  email           text not null check (char_length(email) <= 200 and email ~ '^\S+@\S+\.\S+$'),
  phone           text check (char_length(phone) <= 40),
  goal            text check (char_length(goal) <= 60),
  times           text check (char_length(times) <= 120),
  alert_request   bigint,
  alert_tries     int not null default 0,
  alert_tried_at  timestamptz,
  alert_sent_at   timestamptz
);
create index if not exists melbourne_waitlist_created_idx on public.melbourne_waitlist (created_at desc);
alter table public.melbourne_waitlist enable row level security;
revoke all on public.melbourne_waitlist from anon, authenticated;
grant select on public.melbourne_waitlist to authenticated;
drop policy if exists "waitlist admin select" on public.melbourne_waitlist;
create policy "waitlist admin select" on public.melbourne_waitlist for select to authenticated
  using ((select public.is_admin()));

-- Queue one email to Levi (async, so the visitor never waits for it).
create or replace function private.send_waitlist_alert(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare w public.melbourne_waitlist%rowtype; r bigint;
begin
  select * into w from public.melbourne_waitlist where id = p_id;
  if not found then return; end if;
  r := net.http_post(
    url := 'https://formsubmit.co/ajax/levicoxfitness@gmail.com',
    body := jsonb_build_object(
      'name', w.name, 'email', w.email, 'phone', coalesce(w.phone, '-'),
      'goal', coalesce(w.goal, '-'), 'times', coalesce(w.times, '-'),
      '_subject', 'Melbourne waitlist: ' || regexp_replace(w.name, '\s+', ' ', 'g'), '_template', 'table', '_captcha', 'false'),
    headers := '{"Content-Type":"application/json","Accept":"application/json","Origin":"https://levicox.com","Referer":"https://levicox.com/links/"}'::jsonb,
    timeout_milliseconds := 240000);
  update public.melbourne_waitlist
     set alert_request = r, alert_tries = alert_tries + 1, alert_tried_at = now() where id = p_id;
end $$;

-- Every 10 minutes: mark confirmed emails as sent, resend the rest (5 tries at most).
create or replace function private.check_waitlist_alerts() returns void
language plpgsql security definer set search_path = '' as $$
declare w record;
begin
  update public.melbourne_waitlist m set alert_sent_at = now()
    from net._http_response h
   where m.alert_sent_at is null and h.id = m.alert_request
     and h.status_code = 200 and h.content ~ '"success"\s*:\s*"?true';
  for w in select id from public.melbourne_waitlist
            where alert_sent_at is null and alert_tries < 5
              and coalesce(alert_tried_at, created_at) < now() - interval '8 minutes'
            order by created_at limit 20
  loop perform private.send_waitlist_alert(w.id); end loop;
end $$;

-- The only way in from the website. Returns nothing about who is already on the list.
create or replace function public.join_melbourne_waitlist(
  p_name text, p_email text, p_phone text default null, p_goal text default null,
  p_times text default null, p_hp text default null) returns boolean
language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if coalesce(p_hp, '') <> '' then return true; end if;  -- filled by bots only
  if (select count(*) from public.melbourne_waitlist where created_at > now() - interval '1 hour') >= 60 then
    raise exception 'busy';
  end if;
  insert into public.melbourne_waitlist (name, email, phone, goal, times)
  values (btrim(p_name), lower(btrim(p_email)), nullif(btrim(p_phone), ''), nullif(btrim(p_goal), ''), nullif(btrim(p_times), ''))
  returning id into v_id;
  begin
    perform private.send_waitlist_alert(v_id);
  exception when others then null;  -- the retry job picks it up; a sign-up is never lost
  end;
  return true;
end $$;

revoke all on all functions in schema private from public, anon, authenticated;
revoke all on function public.join_melbourne_waitlist(text, text, text, text, text, text) from public;
grant execute on function public.join_melbourne_waitlist(text, text, text, text, text, text) to anon, authenticated;

select cron.schedule('melbourne-waitlist-alerts', '*/10 * * * *', 'select private.check_waitlist_alerts()');
