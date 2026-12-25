-- taskline: schema inicial. Um único dono por projeto; anexos são somente links.
create schema if not exists private;

create table public.app_owner (
  user_id uuid primary key references auth.users(id) on delete cascade,
  only_one boolean not null default true unique check (only_one)
);
alter table public.app_owner enable row level security;

create function private.is_owner() returns boolean
language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.app_owner where user_id = (select auth.uid())) $$;

create table public.projects (
  id           uuid primary key default gen_random_uuid(),
  name         text not null check (length(trim(name)) > 0),
  status       text not null default 'new'
               check (status in ('new','planned','on_hold','doing','ongoing','done')),
  color        text not null default 'lime',          -- nome do token de cor do design
  tags         text[] not null default '{}',
  start_date   date,
  due_date     date,
  end_date     date,
  archived_at  timestamptz,
  source       text not null default 'app',
  external_ref text,                                  -- id em outro sistema
  legacy_ref   text unique,                           -- id da página no Notion
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
create unique index projects_external on public.projects (source, external_ref) where external_ref is not null;

create table public.tasks (
  id            uuid primary key default gen_random_uuid(),  -- o app pode gerar (captura offline)
  project_id    uuid references public.projects(id) on delete set null,
  parent_id     uuid references public.tasks(id) on delete cascade,  -- subtarefa (1 nível)
  title         text not null check (length(trim(title)) > 0),
  description   text not null default '',
  status        text not null default 'todo' check (status in ('todo','doing','done','canceled')),
  priority      text not null default 'medium' check (priority in ('low','medium','high')),
  pinned        boolean not null default false,
  due_date      date,
  due_time      time,
  scheduled_at  timestamptz,                                -- início do bloco
  duration_min  integer check (duration_min between 5 and 1440),
  position      double precision not null default 0,
  recur_interval integer check (recur_interval > 0),
  recur_unit    text check (recur_unit in ('hours','days','weeks','months','years')),
  recur_anchor  date,
  recur_index   integer not null default 0,
  recurred_from uuid unique references public.tasks(id) on delete set null,
  completed_at  timestamptz,
  deleted_at    timestamptz,                                -- lixeira (nada é apagado de verdade)
  archived_at   timestamptz,                                -- "Arquivar": sai das telas abertas
  agent_name    text,
  agent_state   text check (agent_state in ('mine','with_agent','awaiting_ok')),
  location      text check (length(location) <= 300),
  meeting_url   text check (meeting_url ~* '^https://'),
  remind_at     timestamptz,
  source        text not null default 'app',
  external_ref  text,
  legacy_ref    text unique,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  check ((recur_interval is null) = (recur_unit is null)),
  check (parent_id is distinct from id),
  check (agent_state is null or agent_state = 'mine' or agent_name is not null)
);
create unique index tasks_external on public.tasks (source, external_ref) where external_ref is not null;
create index tasks_open_due on public.tasks (due_date) where status in ('todo','doing') and deleted_at is null;
create index tasks_scheduled on public.tasks (scheduled_at) where scheduled_at is not null;
create index tasks_project on public.tasks (project_id);
create index tasks_parent on public.tasks (parent_id);

create table public.checklist_items (
  id       uuid primary key default gen_random_uuid(),
  task_id  uuid not null references public.tasks(id) on delete cascade,
  title    text not null,
  done     boolean not null default false,
  position double precision not null default 0,
  updated_at timestamptz not null default now()
);
create index checklist_task on public.checklist_items (task_id);

-- Uma linha por calendário marcado pelo dono. Sem linha = o calendário não sobe.
-- Local, link e notas NUNCA sobem: cada aparelho lê direto do EventKit.
create table public.calendar_prefs (
  calendar_key   text primary key,             -- identificador do calendário no Mac
  name           text not null,
  account_name   text,                         -- para o iPhone reconhecer o mesmo calendário (Fase 2)
  mode           text not null default 'busy' check (mode in ('busy','title')),
  project_id     uuid references public.projects(id) on delete set null,
  updated_at     timestamptz not null default now()
);

create table public.calendar_events_mirror (
  event_key  text primary key,            -- hash(identificador externo + início da ocorrência)
  title      text not null,               -- ou 'Ocupado' conforme a agenda
  starts_at  timestamptz not null,
  ends_at    timestamptz not null,
  all_day    boolean not null default false,
  synced_at  timestamptz not null default now(),
  calendar_key  text not null references public.calendar_prefs(calendar_key) on delete cascade,
  calendar_name text,                     -- nulo quando o calendário é "Ocupado"
  check (ends_at >= starts_at)
);
create index mirror_range on public.calendar_events_mirror (starts_at, ends_at);

create table public.mirror_state (
  only_one boolean primary key default true check (only_one),
  last_synced_at timestamptz not null
);

-- Lembrete e selo "Importante" de um evento (o evento continua só leitura).
-- Sem chave estrangeira: o espelho é reescrito a cada sincronização.
create table public.event_prefs (
  event_key        text primary key,
  remind_at        timestamptz,
  anchor_starts_at timestamptz,            -- início do evento quando o lembrete foi criado
  important        boolean not null default false,
  updated_at       timestamptz not null default now()
);

create table public.task_attachments (
  id         uuid primary key default gen_random_uuid(),
  task_id    uuid not null references public.tasks(id) on delete cascade,
  kind       text not null default 'link' check (kind = 'link'),
  name       text not null check (length(trim(name)) between 1 and 200),
  url        text not null check (url ~* '^https?://'),
  created_at timestamptz not null default now()
);
create index attachments_task on public.task_attachments (task_id);

create table public.agent_proposals (
  id           uuid primary key default gen_random_uuid(),
  agent        text not null,
  kind         text not null check (kind in ('agendar','criar','prazo')),
  payload      jsonb not null check (jsonb_typeof(payload) = 'object' and pg_column_size(payload) < 8192),
  reason       text not null default '' check (length(reason) <= 500),
  source_label text check (length(source_label) <= 120),
  source_url   text check (source_url ~* '^https://'),
  task_id      uuid references public.tasks(id) on delete cascade,
  status       text not null default 'pending' check (status in ('pending','accepted','edited','discarded')),
  external_ref text not null,              -- repetir o envio não duplica
  previous     jsonb,                      -- como estava antes, para o Desfazer
  created_at   timestamptz not null default now(),
  decided_at   timestamptz,
  unique (agent, external_ref),
  check (kind <> 'prazo' or task_id is not null)
);

create table public.day_reviews (
  date          date primary key,
  closed_at     timestamptz not null default now(),
  done_count    integer not null,
  pending_count integer not null,
  summary       jsonb not null,            -- {done:[{id,title}], pending:[{id,title}]}
  note          text not null default '' check (length(note) <= 2000)
);

create table public.daily_briefings (
  date          date primary key,
  generated_at  timestamptz not null default now(),
  payload       jsonb not null check (jsonb_typeof(payload) = 'object' and pg_column_size(payload) < 65536),
  read_at       timestamptz,
  source_run_id text
);

create table public.agent_tokens (
  id         uuid primary key default gen_random_uuid(),
  agent      text not null,               -- nome do agente, ex.: 'assistente', 'briefing'
  token_hash text not null unique,        -- SHA-256; o token em si nunca é guardado
  scopes     text[] not null check (scopes <@ array['read','create','update','propose','briefing_write']),
  created_at timestamptz not null default now(),
  revoked_at timestamptz
);
create table public.agent_audit (
  id       bigint generated always as identity primary key,
  agent    text not null,
  action   text not null,
  task_id  uuid,
  at       timestamptz not null default now()
);

-- Regras no banco, iguais para Mac, PWA e agentes --------------------------
create function private.touch() returns trigger language plpgsql set search_path = '' as $$
begin new.updated_at := now(); return new; end $$;
create trigger projects_touch before update on public.projects for each row execute function private.touch();
create trigger tasks_touch before update on public.tasks for each row execute function private.touch();
create trigger checklist_touch before update on public.checklist_items for each row execute function private.touch();

create function private.task_rules() returns trigger language plpgsql set search_path = '' as $$
begin
  if new.parent_id is not null and (
       exists (select 1 from public.tasks p where p.id = new.parent_id and p.parent_id is not null)
    or exists (select 1 from public.tasks c where c.parent_id = new.id)) then
    raise exception 'subtarefa só tem um nível';
  end if;
  if new.status = 'done' then
    if tg_op = 'INSERT' or old.status <> 'done' then new.completed_at := coalesce(new.completed_at, now()); end if;
  else
    new.completed_at := null;
  end if;
  if new.recur_interval is not null and new.recur_anchor is null then
    new.recur_anchor := coalesce(new.due_date, (now() at time zone 'America/Sao_Paulo')::date);
  end if;
  return new;
end $$;
create trigger tasks_rules before insert or update on public.tasks for each row execute function private.task_rules();

create function private.spawn_recurrence() returns trigger language plpgsql set search_path = '' as $$
declare
  step interval; n integer; nxt timestamp; prev timestamp; new_id uuid;
  agora timestamp := now() at time zone 'America/Sao_Paulo';
begin
  -- reaberta (desfazer): guarda na lixeira a próxima, se ninguém mexeu nela
  if old.status = 'done' and new.status <> 'done' then
    update public.tasks set deleted_at = now()
     where recurred_from = new.id and status = 'todo' and updated_at = created_at;
    return new;
  end if;
  if new.status <> 'done' or old.status = 'done' or new.recur_interval is null then return new; end if;
  step := case new.recur_unit
    when 'hours'  then make_interval(hours  => new.recur_interval)
    when 'days'   then make_interval(days   => new.recur_interval)
    when 'weeks'  then make_interval(weeks  => new.recur_interval)
    when 'months' then make_interval(months => new.recur_interval)
    else               make_interval(years  => new.recur_interval) end;
  n := new.recur_index;
  if new.recur_unit = 'hours' then
    -- conta a partir do prazo anterior (data + hora) até cair no futuro
    prev := coalesce(new.due_date + coalesce(new.due_time, time '00:00'), agora);
    nxt := prev;
    loop n := n + 1; nxt := nxt + step; exit when nxt > agora; end loop;
  else
    -- conta sempre da data original (31/jan não vira dia 28 para sempre)
    prev := coalesce(new.due_date, new.recur_anchor) + coalesce(new.due_time, time '00:00');
    loop
      n := n + 1;
      nxt := (new.recur_anchor + step * n)::date + coalesce(new.due_time, time '00:00');
      exit when nxt::date >= agora::date;
    end loop;
  end if;
  insert into public.tasks (project_id, parent_id, title, description, priority, pinned, due_date, due_time,
      scheduled_at, duration_min, position, recur_interval, recur_unit, recur_anchor, recur_index, recurred_from, source,
      location, meeting_url, remind_at, agent_name, agent_state)
  values (new.project_id, new.parent_id, new.title, new.description, new.priority, new.pinned, nxt::date,
      case when new.recur_unit = 'hours' then nxt::time else new.due_time end,
      new.scheduled_at + (nxt - prev),
      new.duration_min, new.position, new.recur_interval, new.recur_unit, new.recur_anchor, n, new.id, new.source,
      new.location, new.meeting_url, new.remind_at + (nxt - prev), new.agent_name,
      case when new.agent_name is not null then 'mine' end)
  on conflict (recurred_from) do update set deleted_at = null
  returning id into new_id;
  if new_id is not null and not exists (select 1 from public.checklist_items where task_id = new_id) then
    insert into public.checklist_items (task_id, title, position)
    select new_id, title, position from public.checklist_items where task_id = new.id;
  end if;
  if new_id is not null and not exists (select 1 from public.task_attachments where task_id = new_id) then
    insert into public.task_attachments (task_id, kind, name, url)
    select new_id, kind, name, url from public.task_attachments where task_id = new.id and kind = 'link';
  end if;
  return new;
end $$;
create trigger tasks_recurrence after update of status on public.tasks for each row execute function private.spawn_recurrence();

-- "Urgente" calculado em um só lugar ---------------------------------------
create view public.tasks_view with (security_invoker = true) as
select t.*,
  (t.status in ('todo','doing') and t.archived_at is null and (
       t.pinned or (t.priority = 'high' and t.due_date is null)
    or t.due_date <= (now() at time zone 'America/Sao_Paulo')::date)) is true as is_urgent,
  (t.status in ('todo','doing') and t.archived_at is null
     and t.due_date < (now() at time zone 'America/Sao_Paulo')::date) is true as is_overdue
from public.tasks t
where t.deleted_at is null;

-- Troca atômica da janela de agenda ----------------------------------------
-- Só horário e título/"Ocupado". Qualquer outro campo enviado é ignorado.
create function public.replace_calendar_window(p_from timestamptz, p_to timestamptz, p_events jsonb)
returns integer language plpgsql security invoker set search_path = '' as $$
declare n integer;
begin
  if not private.is_owner() then raise exception 'sem permissão'; end if;
  delete from public.calendar_events_mirror m
   where (m.starts_at < p_to and m.ends_at > p_from
          and not exists (select 1 from jsonb_array_elements(p_events) e
                           join public.calendar_prefs c on c.calendar_key = e->>'calendar_key'
                          where e->>'event_key' = m.event_key))
      or m.ends_at <= p_from;   -- descarta o que ficou velho
  insert into public.calendar_events_mirror
         (event_key, title, starts_at, ends_at, all_day, calendar_key, calendar_name)
  -- mesmo convite em dois calendários: vale a regra mais restritiva
  select distinct on (e->>'event_key')
         e->>'event_key',
         case when c.mode = 'title' then coalesce(nullif(e->>'title',''),'Sem título') else 'Ocupado' end,
         (e->>'starts_at')::timestamptz, (e->>'ends_at')::timestamptz,
         coalesce((e->>'all_day')::boolean, false),
         c.calendar_key,
         case when c.mode = 'title' then c.name end
    from jsonb_array_elements(p_events) e
    join public.calendar_prefs c on c.calendar_key = e->>'calendar_key'
   order by e->>'event_key', (c.mode = 'title'), c.calendar_key
  on conflict (event_key) do update set title = excluded.title, starts_at = excluded.starts_at,
         ends_at = excluded.ends_at, all_day = excluded.all_day, calendar_key = excluded.calendar_key,
         calendar_name = excluded.calendar_name, synced_at = now();
  get diagnostics n = row_count;
  insert into public.mirror_state (only_one, last_synced_at) values (true, now())
  on conflict (only_one) do update set last_synced_at = now();
  return n;
end $$;

-- Mudou a regra de um calendário: apaga o que já subiu; a próxima sincronização repõe.
create function private.scrub_calendar() returns trigger language plpgsql set search_path = '' as $$
begin
  if new.mode is distinct from old.mode then
    delete from public.calendar_events_mirror where calendar_key = new.calendar_key;
  end if;
  new.updated_at := now();
  return new;
end $$;
create trigger calendar_prefs_scrub before update on public.calendar_prefs for each row execute function private.scrub_calendar();
create trigger event_prefs_touch before update on public.event_prefs for each row execute function private.touch();

-- Propostas dos agentes: só o dono decide -----------------------------------
create function public.decide_proposal(p_id uuid, p_action text, p_payload jsonb default null)
returns uuid language plpgsql security invoker set search_path = '' as $$
declare r public.agent_proposals; d jsonb; tid uuid; before jsonb;
begin
  if not private.is_owner() then raise exception 'sem permissão'; end if;
  if p_action not in ('accept','discard') then raise exception 'ação inválida'; end if;
  select * into r from public.agent_proposals where id = p_id for update;
  if not found then raise exception 'proposta não existe'; end if;
  if r.status <> 'pending' then return r.task_id; end if;     -- clique duplo não repete
  if p_action = 'discard' then
    update public.agent_proposals set status = 'discarded', decided_at = now() where id = p_id;
    return r.task_id;
  end if;
  d := r.payload || coalesce(p_payload, '{}'::jsonb);         -- "Editar" sobrepõe campos
  tid := r.task_id;
  if tid is null then
    if nullif(trim(d->>'title'),'') is null then raise exception 'proposta sem título'; end if;
    insert into public.tasks (title, description, project_id, due_date, due_time, scheduled_at, duration_min,
                              priority, source, agent_name, agent_state)
    values (d->>'title', coalesce(d->>'description',''), (d->>'project_id')::uuid, (d->>'due_date')::date,
            (d->>'due_time')::time, (d->>'scheduled_at')::timestamptz, (d->>'duration_min')::int,
            coalesce(d->>'priority','medium'), 'agent:' || r.agent, r.agent, 'mine')
    returning id into tid;
    before := jsonb_build_object('created', true);
  else
    select jsonb_build_object('due_date', due_date, 'due_time', due_time,
                              'scheduled_at', scheduled_at, 'duration_min', duration_min)
      into before from public.tasks where id = tid and deleted_at is null;
    if before is null then raise exception 'tarefa não existe mais'; end if;
    if r.kind = 'prazo' then
      if d->>'due_date' is null then raise exception 'proposta sem prazo'; end if;
      update public.tasks set due_date = (d->>'due_date')::date,
             due_time = coalesce((d->>'due_time')::time, due_time) where id = tid;
    else
      if d->>'scheduled_at' is null then raise exception 'proposta sem horário'; end if;
      update public.tasks set scheduled_at = (d->>'scheduled_at')::timestamptz,
             duration_min = coalesce((d->>'duration_min')::int, duration_min) where id = tid;
    end if;
  end if;
  update public.agent_proposals
     set status = case when p_payload is null then 'accepted' else 'edited' end,
         decided_at = now(), task_id = tid, previous = before
   where id = p_id;
  return tid;
end $$;

create function public.undo_proposal(p_id uuid) returns void
language plpgsql security invoker set search_path = '' as $$
declare r public.agent_proposals;
begin
  if not private.is_owner() then raise exception 'sem permissão'; end if;
  select * into r from public.agent_proposals where id = p_id for update;
  if not found or r.status = 'pending' then return; end if;
  if r.status <> 'discarded' then
    if r.previous ? 'created' then
      update public.tasks set deleted_at = now() where id = r.task_id;
    else
      update public.tasks set due_date = (r.previous->>'due_date')::date, due_time = (r.previous->>'due_time')::time,
             scheduled_at = (r.previous->>'scheduled_at')::timestamptz,
             duration_min = (r.previous->>'duration_min')::int where id = r.task_id;
    end if;
  end if;
  update public.agent_proposals set status = 'pending', decided_at = null, previous = null,
         task_id = case when r.previous ? 'created' then null else r.task_id end
   where id = p_id;
end $$;

-- Fechar o dia (não move nenhuma tarefa) ------------------------------------
create function public.close_day(p_date date, p_note text default '') returns public.day_reviews
language plpgsql security invoker set search_path = '' as $$
declare done jsonb; pend jsonb; r public.day_reviews;
begin
  if not private.is_owner() then raise exception 'sem permissão'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'title', title) order by completed_at), '[]'::jsonb)
    into done from public.tasks
   where status = 'done' and deleted_at is null and (completed_at at time zone 'America/Sao_Paulo')::date = p_date;
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'title', title) order by due_date nulls last, title), '[]'::jsonb)
    into pend from public.tasks
   where status in ('todo','doing') and deleted_at is null and archived_at is null
     and (due_date <= p_date or (scheduled_at at time zone 'America/Sao_Paulo')::date = p_date);
  insert into public.day_reviews (date, done_count, pending_count, summary, note)
  values (p_date, jsonb_array_length(done), jsonb_array_length(pend),
          jsonb_build_object('done', done, 'pending', pend), coalesce(p_note,''))
  on conflict (date) do update set closed_at = now(), done_count = excluded.done_count,
         pending_count = excluded.pending_count, summary = excluded.summary, note = excluded.note
  returning * into r;
  return r;
end $$;

-- Briefing das 07:00: só a função dos agentes (service_role) grava ----------
create function public.upsert_daily_briefing(p_date date, p_payload jsonb, p_run_id text default null)
returns void language plpgsql security invoker set search_path = '' as $$
declare snap jsonb;
begin
  if jsonb_typeof(p_payload) is distinct from 'object' then raise exception 'payload inválido'; end if;
  if jsonb_typeof(coalesce(p_payload->'news','[]')) <> 'array'
     or jsonb_array_length(coalesce(p_payload->'news','[]')) > 5
     or exists (select 1 from jsonb_array_elements(coalesce(p_payload->'news','[]')) e
                 where coalesce(e->>'url','') !~* '^https://') then
    raise exception 'notícias inválidas (até 5, com link https)';
  end if;
  if jsonb_typeof(coalesce(p_payload->'agent_pending','[]')) <> 'array'
     or exists (select 1 from jsonb_array_elements(coalesce(p_payload->'agent_pending','[]')) e
                 where nullif(e->>'ref','') is null or nullif(e->>'title','') is null or nullif(e->>'agent','') is null) then
    raise exception 'pendência sem agent, ref ou title';
  end if;
  if exists (select 1 from jsonb_array_elements(coalesce(p_payload->'news','[]')) e
              where nullif(trim(e->>'title'),'') is null
                 or (e ? 'category' and (jsonb_typeof(e->'category') <> 'string' or length(e->>'category') > 40))) then
    raise exception 'notícia sem título ou com categoria inválida';
  end if;
  -- categoria em branco não derruba o briefing: vira "Tecnologia"
  p_payload := p_payload || jsonb_build_object('news', (
    select coalesce(jsonb_agg(e || jsonb_build_object('category', coalesce(nullif(trim(e->>'category'),''),'Tecnologia')) order by n), '[]'::jsonb)
      from jsonb_array_elements(coalesce(p_payload->'news','[]')) with ordinality as x(e, n)));
  -- o retrato das tarefas vem do banco, não do texto do agente
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'title', title, 'status', status, 'priority', priority,
                  'due_date', due_date, 'overdue', coalesce(due_date < p_date, false))
                  order by due_date nulls last, title), '[]'::jsonb)
    into snap from public.tasks
   where status in ('todo','doing') and deleted_at is null and archived_at is null
     and (due_date <= p_date or status = 'doing' or (priority = 'high' and due_date is null) or pinned);
  insert into public.daily_briefings (date, payload, source_run_id)
  values (p_date, p_payload || jsonb_build_object('tasks', snap,
            'yesterday_review', (select to_jsonb(d) from public.day_reviews d where d.date = p_date - 1)), p_run_id)
  on conflict (date) do update set payload = excluded.payload, source_run_id = excluded.source_run_id, generated_at = now();
end $$;

-- "Virar tarefa": clicar duas vezes (ou em dois aparelhos) dá uma só --------
create function public.task_from_briefing(p_date date, p_ref text, p_project uuid default null)
returns uuid language plpgsql security invoker set search_path = '' as $$
declare item jsonb; tid uuid;
begin
  if not private.is_owner() then raise exception 'sem permissão'; end if;
  select e into item from public.daily_briefings b, jsonb_array_elements(b.payload->'agent_pending') e
   where b.date = p_date and e->>'ref' = p_ref limit 1;
  if item is null then raise exception 'pendência não encontrada'; end if;
  insert into public.tasks (title, description, project_id, source, external_ref, agent_name, agent_state)
  values (item->>'title', concat_ws(E'\n', item->>'status', item->>'next_step'), p_project,
          'briefing', p_ref, item->>'agent', 'mine')
  on conflict (source, external_ref) where external_ref is not null
  do update set deleted_at = null, archived_at = null
  returning id into tid;
  return tid;
end $$;

-- Acesso: só o dono; anônimo não vê nada ------------------------------------
do $$
declare t text;
begin
  foreach t in array array['projects','tasks','checklist_items','calendar_events_mirror','mirror_state',
                           'calendar_prefs','event_prefs','task_attachments','agent_proposals','day_reviews','daily_briefings'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy owner_all on public.%I for all to authenticated using (private.is_owner()) with check (private.is_owner())', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('grant all on public.%I to service_role', t);
  end loop;
end $$;
-- tarefas e projetos não são apagados pelos apps (usa deleted_at / archived_at)
revoke delete on public.tasks, public.projects from authenticated;
-- propostas nascem só pela função dos agentes; briefing o app só lê e marca como lido
revoke insert, delete on public.agent_proposals from authenticated;
revoke insert, update, delete on public.daily_briefings from authenticated;
grant update (read_at) on public.daily_briefings to authenticated;

alter table public.agent_tokens enable row level security;   -- sem política: só a Edge Function
alter table public.agent_audit enable row level security;
create policy owner_read on public.agent_audit for select to authenticated using (private.is_owner());
revoke all on public.app_owner, public.agent_tokens, public.agent_audit from anon, authenticated;
grant select on public.agent_audit to authenticated;
grant all on public.app_owner, public.agent_tokens, public.agent_audit to service_role;

revoke all on public.tasks_view from anon, authenticated;
grant select on public.tasks_view to authenticated, service_role;

grant usage on schema private to authenticated, service_role;
revoke execute on all functions in schema private from public;
grant execute on function private.is_owner() to authenticated, service_role;
revoke execute on function public.replace_calendar_window(timestamptz, timestamptz, jsonb) from public, anon;
grant execute on function public.replace_calendar_window(timestamptz, timestamptz, jsonb) to authenticated;
revoke execute on function public.decide_proposal(uuid, text, jsonb), public.undo_proposal(uuid),
  public.close_day(date, text), public.task_from_briefing(date, text, uuid),
  public.upsert_daily_briefing(date, jsonb, text) from public, anon, authenticated;
grant execute on function public.decide_proposal(uuid, text, jsonb), public.undo_proposal(uuid),
  public.close_day(date, text), public.task_from_briefing(date, text, uuid) to authenticated;
grant execute on function public.upsert_daily_briefing(date, jsonb, text) to service_role;

-- alter publication supabase_realtime add table public.projects, public.tasks, public.checklist_items,
--   public.calendar_events_mirror, public.event_prefs, public.task_attachments, public.agent_proposals, public.daily_briefings;
