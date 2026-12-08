begin;

create schema workout_social;
revoke all on schema workout_social from public, anon, authenticated;

create table workout_social.teams (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 24),
  symbol text not null check (symbol in ('🦊','🐯','🌲','⚡','🌊'))
);
create table workout_social.players (
  id uuid primary key references auth.users(id) on delete cascade,
  nickname text not null check (length(trim(nickname)) between 1 and 20),
  animal text not null check (animal in ('cat','dog','rabbit','raccoon')),
  sport text not null check (sport in ('running','fieldHockey','weightTraining','basic')),
  team uuid references workout_social.teams(id)
);
create table workout_social.friends (
  a uuid references workout_social.players(id) on delete cascade,
  b uuid references workout_social.players(id) on delete cascade,
  primary key(a,b), check (a < b)
);
create index on workout_social.friends(b);
create table workout_social.invites (
  issuer uuid references workout_social.players(id) on delete cascade,
  kind text check (kind in ('friend','team')),
  token uuid not null unique default gen_random_uuid(),
  team uuid references workout_social.teams(id) on delete cascade,
  expires timestamptz not null default now() + interval '48 hours',
  recipient uuid references workout_social.players(id) on delete cascade,
  primary key(issuer,kind),
  check ((kind = 'team') = (team is not null))
);
create table workout_social.points (
  player uuid references workout_social.players(id) on delete cascade,
  workout uuid not null,
  day date not null,
  xp numeric(12,3) not null check (xp >= 0),
  primary key(player,workout)
);
create index on workout_social.points(player,day);

create function public.ranking_profile(p_nickname text,p_animal text,p_sport text)
returns void language sql security definer set search_path = '' as $$
  insert into workout_social.players(id,nickname,animal,sport)
  values(auth.uid(),trim(p_nickname),p_animal,p_sport)
  on conflict(id) do update set nickname=excluded.nickname, animal=excluded.animal, sport=excluded.sport;
$$;

create function public.ranking_me() returns table(nickname text, team_name text)
language sql stable security definer set search_path = '' as $$
  select p.nickname,t.name from workout_social.players p
  left join workout_social.teams t on t.id=p.team where p.id=auth.uid();
$$;

create function public.ranking_create_team(p_name text,p_symbol text) returns void
language plpgsql security definer set search_path = '' as $$
declare current_team uuid; new_team uuid;
begin
  select team into strict current_team from workout_social.players where id=auth.uid() for update;
  if current_team is not null then raise exception '이미 팀에 가입했어요.'; end if;
  insert into workout_social.teams(name,symbol) values(trim(p_name),p_symbol) returning id into new_team;
  update workout_social.players set team=new_team where id=auth.uid();
end;
$$;

create function public.ranking_invite(p_kind text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare team_id uuid; code uuid;
begin
  select team into strict team_id from workout_social.players where id=auth.uid() for update;
  if p_kind='team' and team_id is null then raise exception '먼저 팀에 가입해 주세요.'; end if;
  insert into workout_social.invites as i(issuer,kind,team)
    values(auth.uid(),p_kind,case when p_kind='team' then team_id end)
    on conflict(issuer,kind) do update set token=excluded.token,expires=excluded.expires,
      recipient=null,team=excluded.team returning i.token into code;
  return code;
end;
$$;

create function public.ranking_accept(p_code uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare invitation workout_social.invites; current_team uuid; me uuid := auth.uid();
begin
  select team into strict current_team from workout_social.players where id=me for update;
  select * into invitation from workout_social.invites where token=p_code for update;
  if not found or invitation.expires <= now() then raise exception '초대가 만료되었거나 유효하지 않아요.'; end if;
  if invitation.issuer=me then raise exception '내 초대는 수락할 수 없어요.'; end if;
  if invitation.recipient=me then return invitation.kind; end if;
  if invitation.recipient is not null then raise exception '이미 사용된 초대예요.'; end if;
  if invitation.kind='friend' then
    insert into workout_social.friends values(least(me,invitation.issuer),greatest(me,invitation.issuer))
      on conflict do nothing;
  else
    if current_team is not null and current_team<>invitation.team then raise exception '기존 팀에서 먼저 나와 주세요.'; end if;
    update workout_social.players set team=invitation.team where id=me;
  end if;
  update workout_social.invites set recipient=me where token=p_code;
  return invitation.kind;
end;
$$;

create function public.ranking_leave_team() returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from workout_social.players where id=auth.uid() for update;
  delete from workout_social.invites where issuer=auth.uid() and kind='team';
  update workout_social.players set team=null where id=auth.uid();
end;
$$;

-- A trusted verifier supplies one canonical workout ID for all evidence of a session.
-- Resubmission replaces its previous award. Consumers cannot submit their own totals.
create function public.ranking_verified_workout(p_player uuid,p_workout uuid,p_started timestamptz,
  p_seconds integer,p_meters integer,p_active_kcal integer) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if p_started is null or p_started>now() or p_seconds is null or p_seconds<0 or p_meters<0 or p_active_kcal<0 then
    raise exception 'Invalid workout measurements';
  end if;
  insert into workout_social.points(player,workout,day,xp)
    values(p_player,p_workout,(p_started at time zone 'Asia/Seoul')::date,
      p_seconds/60.0 + coalesce(p_meters,0)*0.003 + coalesce(p_active_kcal,0)/50.0)
    on conflict(player,workout) do update set day=excluded.day,xp=excluded.xp;
end;
$$;

create function public.ranking_board(p_period text,p_scope text)
returns table(id uuid,title text,animal text,sport text,symbol text,score numeric,place bigint)
language plpgsql stable security definer set search_path = '' as $$
declare today date := (now() at time zone 'Asia/Seoul')::date; first_day date;
begin
  first_day := case p_period when 'day' then today when 'week' then date_trunc('week',today)::date
    when 'month' then date_trunc('month',today)::date end;
  if first_day is null or p_scope not in ('friends','teams') or p_scope is null then raise exception 'Invalid board'; end if;
  return query
  with visible as (
    select auth.uid() as player
    union select f.b from workout_social.friends f where f.a=auth.uid()
    union select f.a from workout_social.friends f where f.b=auth.uid()
  ), visible_teams as (
    select distinct p.team from workout_social.players p join visible v on v.player=p.id where p.team is not null
  ), participants as (
    select p.*,coalesce(sum(w.xp),0) as points from workout_social.players p
    left join workout_social.points w on w.player=p.id and w.day between first_day and today
    where (p_scope='friends' and p.id in (select player from visible))
       or (p_scope='teams' and p.team in (select team from visible_teams))
    group by p.id
  ), rows as (
    select p.id,p.nickname as title,p.animal,p.sport,null::text as symbol, round(p.points,1) as score
    from participants p where p_scope='friends'
    union all
    select t.id,t.name,null,null,t.symbol,round(avg(p.points),1)
    from participants p join workout_social.teams t on p.team=t.id where p_scope='teams' group by t.id
  )
  select r.*,rank() over(order by r.score desc) from rows r order by r.score desc,r.title,r.id;
end;
$$;

revoke all on function public.ranking_verified_workout(uuid,uuid,timestamptz,integer,integer,integer)
  from public,anon,authenticated;
grant execute on function public.ranking_verified_workout(uuid,uuid,timestamptz,integer,integer,integer) to service_role;
revoke all on function public.ranking_profile(text,text,text),public.ranking_me(),
  public.ranking_invite(text),public.ranking_accept(uuid),public.ranking_create_team(text,text),
  public.ranking_leave_team(),public.ranking_board(text,text) from public,anon;
grant execute on function public.ranking_profile(text,text,text),public.ranking_me(),
  public.ranking_invite(text),public.ranking_accept(uuid),public.ranking_create_team(text,text),
  public.ranking_leave_team(),public.ranking_board(text,text) to authenticated;
commit;
