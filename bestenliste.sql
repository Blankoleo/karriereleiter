-- Tim auf der Karriereleiter – öffentliche Bestenliste (Supabase, im Projekt vom Gewohnheits-Garten)
-- Einmal im SQL-Editor ausführen. Zugriff nur über die zwei Funktionen.

create table if not exists public.karriere_scores (
  id bigserial primary key,
  name text not null,
  score int not null,
  day date not null default (now() at time zone 'Europe/Berlin')::date,
  created_at timestamptz not null default now()
);
create index if not exists karriere_scores_score on public.karriere_scores (score desc, created_at);
create index if not exists karriere_scores_day on public.karriere_scores (day, score desc);
alter table public.karriere_scores enable row level security;   -- keine Policies = kein Direktzugriff

create table if not exists public.karriere_rate (
  ip text primary key, last_at timestamptz not null, count_day int not null, day date not null
);
alter table public.karriere_rate enable row level security;

create or replace function public.karriere_submit(p_name text, p_score int, p_ms int)
returns int language plpgsql security definer set search_path = public as $$
declare
  v_name text := btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g'));
  v_today date := (now() at time zone 'Europe/Berlin')::date;
  v_ip text; r public.karriere_rate; v_rank int;
begin
  if char_length(v_name) < 2 or char_length(v_name) > 16 or v_name !~ '^[[:alnum:]ÄÖÜäöüß _.-]+$' then raise exception 'name'; end if;
  if lower(v_name) ~ '(hitler|nazi|fick|fotze|hure|nutte|wichser|schlampe|nigg|neger|fuck|cunt|bitch|whore|penis|vagina)' then raise exception 'name'; end if;
  -- Plausibel? höchstens ~9 Sprossen pro Sekunde
  if p_score is null or p_score < 1 or p_score > 5000 then raise exception 'score'; end if;
  if p_ms is null or p_ms < 0 or p_score > 3 + p_ms / 110 then raise exception 'score'; end if;

  v_ip := md5(coalesce(split_part(current_setting('request.headers', true)::json ->> 'x-forwarded-for', ',', 1), '?') || 'karriere');
  perform pg_advisory_xact_lock(hashtext(v_ip));
  select * into r from public.karriere_rate where ip = v_ip;
  if found then
    if r.last_at > now() - interval '10 seconds' then raise exception 'rate'; end if;
    if r.day = v_today and r.count_day >= 60 then raise exception 'rate'; end if;
    update public.karriere_rate set last_at = now(),
      count_day = case when day = v_today then count_day + 1 else 1 end, day = v_today where ip = v_ip;
  else
    insert into public.karriere_rate values (v_ip, now(), 1, v_today);
  end if;

  insert into public.karriere_scores (name, score, day) values (v_name, p_score, v_today);
  select count(*) + 1 into v_rank from public.karriere_scores where score > p_score;
  return v_rank;
end $$;

create or replace function public.karriere_top(p_scope text default 'all')
returns table (name text, score int, day date) language sql stable security definer set search_path = public as $$
  select name, score, day from public.karriere_scores
  where p_scope <> 'today' or day = (now() at time zone 'Europe/Berlin')::date
  order by score desc, created_at asc limit 50
$$;

revoke all on function public.karriere_submit(text, int, int) from public;
revoke all on function public.karriere_top(text) from public;
grant execute on function public.karriere_submit(text, int, int) to anon, authenticated;
grant execute on function public.karriere_top(text) to anon, authenticated;
