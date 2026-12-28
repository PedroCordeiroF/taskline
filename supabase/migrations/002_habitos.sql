-- Hábitos: algo que se repete e nunca vira tarefa nem atraso. Depende de 001_initial.sql.
-- O app funciona sem esta migração; ele só esconde a parte de Hábitos.
begin;

create table public.habits (
  id            uuid primary key default gen_random_uuid(),       -- o app pode gerar (offline)
  name          text not null check (length(trim(name)) between 1 and 40),
  color         text not null default 'blue' check (length(color) <= 20),  -- nome do token de cor
  kind          text not null default 'check' check (kind in ('check','count')),
  target        integer not null default 1 check (target between 1 and 100000),
  unit          text check (length(trim(unit)) between 1 and 12),
  step          integer not null default 1 check (step between 1 and 100000),
  frequency     text not null default 'daily' check (frequency in ('daily','days','weekly')),
  weekdays      smallint[],                                        -- ISO: 1 = segunda ... 7 = domingo
  times_per_week smallint check (times_per_week between 1 and 7),
  suggested_min integer not null default 30 check (suggested_min between 5 and 480),
  position      double precision not null default 0,
  -- regra atual vale desde rule_since; as anteriores ficam guardadas para não reescrever o passado
  rule_since    date not null default (now() at time zone 'America/Sao_Paulo')::date,
  previous_rules jsonb not null default '[]'::jsonb check (jsonb_typeof(previous_rules) = 'array'),
  -- vínculo com calendário: só a regra. Eventos nunca sobem; a comparação é feita no aparelho.
  calendar_match_mode    text not null default 'none' check (calendar_match_mode in ('none','title','keyword')),
  calendar_match_value   text check (length(trim(calendar_match_value)) between 2 and 80),
  calendar_auto_complete boolean not null default false,
  archived_at   timestamptz,                                       -- nada é apagado
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  check (kind = 'count' or (target = 1 and step = 1 and unit is null)),
  check (kind = 'check' or unit is not null),
  check ((frequency = 'days') = (weekdays is not null)),
  check (weekdays is null or (cardinality(weekdays) between 1 and 7 and weekdays <@ array[1,2,3,4,5,6,7]::smallint[])),
  check ((frequency = 'weekly') = (times_per_week is not null)),
  check ((calendar_match_mode = 'none') = (calendar_match_value is null)),
  check (not calendar_auto_complete or calendar_match_mode <> 'none')
);

create table public.habit_logs (
  habit_id    uuid not null references public.habits(id) on delete cascade,
  date        date not null,                                       -- data LOCAL do usuário
  value       integer not null default 0 check (value between 0 and 1000000),
  target      integer not null check (target between 1 and 100000),  -- meta daquele dia
  skipped     boolean not null default false,                      -- folga
  source      text not null default 'manual' check (source in ('manual','block','calendar')),
  block_start timestamptz,                                         -- "Reservar horário hoje"
  block_min   integer check (block_min between 5 and 480),
  applied_ops uuid[] not null default '{}',                        -- operações já somadas (offline)
  updated_at  timestamptz not null default now(),
  primary key (habit_id, date),
  check ((block_start is null) = (block_min is null))
);
create index habit_logs_date on public.habit_logs (date);

create trigger habits_touch before update on public.habits for each row execute function private.touch();
create trigger habit_logs_touch before update on public.habit_logs for each row execute function private.touch();

-- Mudou a frequência: guarda a regra antiga até ontem.
create function private.habit_rules() returns trigger language plpgsql set search_path = '' as $$
declare today date := (now() at time zone 'America/Sao_Paulo')::date;
begin
  new.previous_rules := old.previous_rules;          -- o app não reescreve o histórico
  new.rule_since := old.rule_since;
  if (new.frequency, new.weekdays, new.times_per_week) is distinct from
     (old.frequency, old.weekdays, old.times_per_week) then
    if old.rule_since < today then                   -- várias mudanças no mesmo dia contam como uma
      new.previous_rules := old.previous_rules || jsonb_build_object(
        'from', old.rule_since, 'until', today - 1, 'frequency', old.frequency,
        'weekdays', old.weekdays, 'times_per_week', old.times_per_week);
    end if;
    new.rule_since := today;
  end if;
  return new;
end $$;
create trigger habits_rules before update on public.habits for each row execute function private.habit_rules();

-- Única porta de escrita do registro do dia.
--   p_delta: soma (negativo desfaz). p_set: valor exato (marcar/desmarcar, correção).
--   p_op: id gerado no aparelho; repetir o envio não soma de novo.
create function public.apply_habit_log(
  p_habit uuid, p_date date, p_op uuid,
  p_delta integer default null, p_set integer default null,
  p_skipped boolean default null, p_source text default 'manual'
) returns public.habit_logs
language plpgsql security invoker set search_path = '' as $$
declare h public.habits; r public.habit_logs;
begin
  if not private.is_owner() then raise exception 'sem permissão'; end if;
  if p_op is null then raise exception 'operação sem id'; end if;
  if p_delta is not null and p_set is not null then raise exception 'use soma ou valor, não os dois'; end if;
  if p_date > (now() at time zone 'America/Sao_Paulo')::date + 1 then raise exception 'data no futuro'; end if;
  select * into h from public.habits where id = p_habit;
  if not found then raise exception 'hábito não existe'; end if;
  insert into public.habit_logs (habit_id, date, target) values (p_habit, p_date, h.target)
  on conflict (habit_id, date) do nothing;
  select * into r from public.habit_logs where habit_id = p_habit and date = p_date for update;
  if p_op = any (r.applied_ops) then return r; end if;
  update public.habit_logs set
    value      = greatest(0, coalesce(p_set, value + coalesce(p_delta, 0))),
    skipped    = coalesce(p_skipped, case when p_set > 0 or p_delta > 0 then false else skipped end),
    source     = p_source,
    applied_ops = applied_ops || p_op
   where habit_id = p_habit and date = p_date
   returning * into r;
  return r;
end $$;

-- "Reservar horário hoje" (p_start nulo = tirar da agenda). Não vira tarefa, então nunca atrasa.
create function public.book_habit(p_habit uuid, p_date date, p_start timestamptz default null, p_min integer default null)
returns void language plpgsql security invoker set search_path = '' as $$
declare h public.habits;
begin
  if not private.is_owner() then raise exception 'sem permissão'; end if;
  select * into h from public.habits where id = p_habit;
  if not found then raise exception 'hábito não existe'; end if;
  insert into public.habit_logs (habit_id, date, target, block_start, block_min)
  values (p_habit, p_date, h.target, p_start, case when p_start is not null then coalesce(p_min, h.suggested_min) end)
  on conflict (habit_id, date) do update
    set block_start = excluded.block_start, block_min = excluded.block_min;
end $$;

-- Acesso: o dono escreve. Agentes só leem, pela Edge Function (escopo habits_read).
alter table public.habits enable row level security;
alter table public.habit_logs enable row level security;
create policy owner_all on public.habits for all to authenticated
  using (private.is_owner()) with check (private.is_owner());
create policy owner_all on public.habit_logs for all to authenticated
  using (private.is_owner()) with check (private.is_owner());
revoke all on public.habits, public.habit_logs from anon, authenticated, service_role;
grant select, insert, update on public.habits, public.habit_logs to authenticated;  -- sem delete

revoke execute on function private.habit_rules() from public;
revoke execute on function public.apply_habit_log(uuid, date, uuid, integer, integer, boolean, text),
  public.book_habit(uuid, date, timestamptz, integer) from public, anon, authenticated, service_role;
grant execute on function public.apply_habit_log(uuid, date, uuid, integer, integer, boolean, text),
  public.book_habit(uuid, date, timestamptz, integer) to authenticated;

-- A Edge Function (chave do servidor) só LÊ, e sem a regra do calendário nem ids de operação.
grant select (id, name, color, kind, target, unit, step, frequency, weekdays, times_per_week, suggested_min,
  position, rule_since, previous_rules, archived_at, created_at) on public.habits to service_role;
grant select (habit_id, date, value, target, skipped, source, block_start, block_min)
  on public.habit_logs to service_role;

alter table public.agent_tokens drop constraint agent_tokens_scopes_check;
alter table public.agent_tokens add constraint agent_tokens_scopes_check
  check (scopes <@ array['read','create','update','propose','briefing_write','habits_read']);
commit;
