-- Additive FS4 foundation. Apply only after review.
create table fitness.life_areas (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references auth.users(id) on delete cascade,
 name text not null, color text, unique(owner_id,name), unique(owner_id,id)
);
create table fitness.goals (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references auth.users(id) on delete cascade,
 area_id uuid, title text not null, description text, motivation text, start_day date not null, target_day date,
 baseline numeric, target numeric, unit text, kind text not null check(kind in ('cumulative','regular','result','project','binary','qualitative')),
 status text not null default 'active' check(status in ('active','paused','completed','archived')), priority integer not null default 2,
 source text not null default 'manual', reward text, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 unique(owner_id,id), foreign key(owner_id,area_id) references fitness.life_areas(owner_id,id), check(target_day is null or target_day>=start_day)
);
create table fitness.habit_schedules (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references auth.users(id) on delete cascade,
 goal_id uuid, area_id uuid, title text not null, start_day date not null, end_day date, weekdays integer[] not null,
 target_value numeric check(target_value>0), unit text, duration_minutes integer check(duration_minutes>0),
 active boolean not null default true, unique(owner_id,id),
 foreign key(owner_id,goal_id) references fitness.goals(owner_id,id), foreign key(owner_id,area_id) references fitness.life_areas(owner_id,id),
 check(end_day is null or end_day>=start_day), check(cardinality(weekdays)>0 and weekdays <@ array[1,2,3,4,5,6,7])
);
create table fitness.planned_tasks (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references auth.users(id) on delete cascade,
 goal_id uuid, area_id uuid, schedule_id uuid, occurrence_day date, planned_day date not null, title text not null, description text,
 planned_time time, duration_minutes integer check(duration_minutes>0), target_value numeric check(target_value>0), unit text,
 status text not null default 'planned' check(status in ('planned','completed','partial','skipped','moved','cancelled')),
 comment text, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 unique(owner_id,id), unique(owner_id,schedule_id,occurrence_day),
 foreign key(owner_id,goal_id) references fitness.goals(owner_id,id), foreign key(owner_id,area_id) references fitness.life_areas(owner_id,id),
 foreign key(owner_id,schedule_id) references fitness.habit_schedules(owner_id,id),
 check((schedule_id is null)=(occurrence_day is null))
);
create table fitness.activity_logs (
 owner_id uuid not null references auth.users(id) on delete cascade, task_id uuid not null,
 actual_day date not null, actual_value numeric check(actual_value>=0), source text not null default 'manual',
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 primary key(owner_id,task_id), foreign key(owner_id,task_id) references fitness.planned_tasks(owner_id,id) on delete cascade
);
create index fs4_tasks_day on fitness.planned_tasks(owner_id,planned_day);
create index fs4_tasks_goal on fitness.planned_tasks(owner_id,goal_id);
create index fs4_activity_day on fitness.activity_logs(owner_id,actual_day);
alter table fitness.life_areas enable row level security;
revoke all on fitness.life_areas from public, anon;
grant select,insert,update,delete on fitness.life_areas to authenticated;
create policy fs4_owner on fitness.life_areas for all to authenticated using ((select auth.uid())=owner_id) with check ((select auth.uid())=owner_id);
alter table fitness.goals enable row level security;
revoke all on fitness.goals from public, anon;
grant select,insert,update,delete on fitness.goals to authenticated;
create policy fs4_owner on fitness.goals for all to authenticated using ((select auth.uid())=owner_id) with check ((select auth.uid())=owner_id);
alter table fitness.habit_schedules enable row level security;
revoke all on fitness.habit_schedules from public, anon;
grant select,insert,update,delete on fitness.habit_schedules to authenticated;
create policy fs4_owner on fitness.habit_schedules for all to authenticated using ((select auth.uid())=owner_id) with check ((select auth.uid())=owner_id);
alter table fitness.planned_tasks enable row level security;
revoke all on fitness.planned_tasks from public, anon;
grant select,insert,update,delete on fitness.planned_tasks to authenticated;
create policy fs4_owner on fitness.planned_tasks for all to authenticated using ((select auth.uid())=owner_id) with check ((select auth.uid())=owner_id);
alter table fitness.activity_logs enable row level security;
revoke all on fitness.activity_logs from public, anon;
grant select,insert,update,delete on fitness.activity_logs to authenticated;
create policy fs4_owner on fitness.activity_logs for all to authenticated using ((select auth.uid())=owner_id) with check ((select auth.uid())=owner_id);
-- Atomic manual completion and undo. No future completion, no duplicate facts.
create function fitness.fs4_set_task_done(p_task uuid,p_done boolean,p_actual_day date) returns void
language plpgsql security invoker set search_path='' as $$
declare t fitness.planned_tasks%rowtype;
begin
 select * into strict t from fitness.planned_tasks where id=p_task and owner_id=auth.uid() for update;
 if t.status not in ('planned','completed') or t.target_value is not null then raise exception 'Unsupported task status or quantitative task'; end if;
 if p_done then
  if p_actual_day is null or p_actual_day>(now() at time zone 'Europe/Moscow')::date then raise exception 'Future completion forbidden'; end if;
  insert into fitness.activity_logs(owner_id,task_id,actual_day) values(auth.uid(),p_task,p_actual_day)
  on conflict(owner_id,task_id) do update set actual_day=excluded.actual_day,updated_at=now();
 else
  delete from fitness.activity_logs where owner_id=auth.uid() and task_id=p_task and source='manual';
 end if;
 update fitness.planned_tasks set status=case when p_done then 'completed' else 'planned' end,updated_at=now() where id=p_task and owner_id=auth.uid();
end $$;
revoke all on function fitness.fs4_set_task_done(uuid,boolean,date) from public,anon;
grant execute on function fitness.fs4_set_task_done(uuid,boolean,date) to authenticated;
