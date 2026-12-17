begin;

-- Organizers import the fixture and nominate one representative per side.
-- The official fixture identifier is unique even across imports and seasons.
create table workout_social.goal_matches (
  fixture text primary key check (length(trim(fixture)) between 1 and 80),
  season text not null check (length(trim(season)) between 1 and 60),
  official boolean not null,
  starts_at timestamptz not null,
  home uuid not null references workout_social.teams,
  away uuid not null references workout_social.teams,
  home_rep uuid not null,
  away_rep uuid not null,
  check (home <> away and home_rep <> away_rep),
  revision integer not null default 0,
  status text not null default 'open' check (status in ('open','pending','approved','disputed')),
  home_goals integer check (home_goals between 0 and 99),
  away_goals integer check (away_goals between 0 and 99),
  sheet text check (length(trim(sheet)) between 1 and 160),
  submitted_by uuid,
  reviewed_by uuid,
  check (submitted_by is null or submitted_by in (home_rep,away_rep)),
  check (reviewed_by is null or reviewed_by in (home_rep,away_rep)),
  check (reviewed_by is null or reviewed_by <> submitted_by),
  check ((status = 'open' and home_goals is null and away_goals is null and sheet is null and submitted_by is null)
      or (status <> 'open' and official and home_goals is not null and away_goals is not null and sheet is not null and submitted_by is not null)),
  check ((reviewed_by is not null) = (status in ('approved','disputed')))
);
create index goal_matches_season on workout_social.goal_matches(season,starts_at) where official;
revoke all on workout_social.goal_matches from public, anon, authenticated;

create function public.goal_register(p_fixture text,p_season text,p_official boolean,p_starts_at timestamptz,
  p_home uuid,p_away uuid,p_home_rep uuid,p_away_rep uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists(select 1 from workout_social.players where id=p_home_rep and team=p_home)
     or not exists(select 1 from workout_social.players where id=p_away_rep and team=p_away) then
    raise exception '양 팀 소속 대표를 각각 지정해 주세요.';
  end if;
  insert into workout_social.goal_matches(fixture,season,official,starts_at,home,away,home_rep,away_rep)
    values(trim(p_fixture),trim(p_season),p_official,p_starts_at,p_home,p_away,p_home_rep,p_away_rep);
end;
$$;
revoke all on function public.goal_register(text,text,boolean,timestamptz,uuid,uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function public.goal_register(text,text,boolean,timestamptz,uuid,uuid,uuid,uuid) to service_role;

create function public.goal_submit(p_fixture text,p_revision integer,p_home integer,p_away integer,p_sheet text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_sheet is null or length(trim(p_sheet)) not between 1 and 160
     or p_home is null or p_home not between 0 and 99 or p_away is null or p_away not between 0 and 99 then
    raise exception '양 팀의 최종 득점과 공식 기록지 번호를 확인해 주세요.';
  end if;
  update workout_social.goal_matches m
     set home_goals=p_home, away_goals=p_away, sheet=trim(p_sheet), submitted_by=auth.uid(),
         reviewed_by=null, status='pending', revision=revision+1
   where fixture=p_fixture and official and starts_at <= now() and revision=p_revision
     and status in ('open','disputed') and exists (
       select 1 from workout_social.players p where p.id=auth.uid()
       and ((p.id=m.home_rep and p.team=m.home) or (p.id=m.away_rep and p.team=m.away)));
  if not found then raise exception '제출할 수 없는 경기예요. 새로고침해 주세요.'; end if;
end;
$$;

create function public.goal_review(p_fixture text,p_revision integer,p_approve boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_approve is null then raise exception '확인 결과를 선택해 주세요.'; end if;
  update workout_social.goal_matches m
     set status=case when p_approve then 'approved' else 'disputed' end,
         reviewed_by=auth.uid(), revision=revision+1
   where fixture=p_fixture and official and status='pending' and revision=p_revision
     and submitted_by <> auth.uid() and exists (
       select 1 from workout_social.players p where p.id=auth.uid()
       and ((p.id=m.home_rep and p.team=m.home) or (p.id=m.away_rep and p.team=m.away)));
  if not found then raise exception '확인할 수 없는 결과예요. 새로고침해 주세요.'; end if;
end;
$$;

create function public.goal_seasons() returns table(season text)
language sql stable security definer set search_path = '' as $$
  select m.season from workout_social.goal_matches m where m.official
    and exists(select 1 from workout_social.players where id=auth.uid())
    group by m.season order by max(m.starts_at) desc,m.season;
$$;

create function public.goal_board(p_season text)
returns table(id uuid,title text,symbol text,played bigint,points bigint,place bigint)
language sql stable security definer set search_path = '' as $$
  with totals as (
    select side.team, count(*) played, sum(side.goals) points
    from workout_social.goal_matches m
    cross join lateral (values (m.home,m.home_goals),(m.away,m.away_goals)) side(team,goals)
    where m.official and m.status='approved' and m.season=p_season
      and exists(select 1 from workout_social.players where id=auth.uid())
    group by side.team
  )
  select t.id,t.name,t.symbol,s.played,s.points,rank() over(order by s.points desc)
    from totals s join workout_social.teams t on t.id=s.team
    order by s.points desc,t.name,t.id;
$$;

-- Only the two nominated and currently affiliated representatives see evidence.
create function public.goal_inbox(p_season text)
returns table(fixture text,home_name text,away_name text,starts_at timestamptz,status text,
  revision integer,home_goals integer,away_goals integer,sheet text,can_submit boolean,can_review boolean)
language sql stable security definer set search_path = '' as $$
  select m.fixture,h.name,a.name,m.starts_at,m.status,m.revision,m.home_goals,m.away_goals,m.sheet,
    m.status in ('open','disputed') and m.starts_at<=now(),
    m.status='pending' and m.submitted_by<>p.id
  from workout_social.goal_matches m
  join workout_social.teams h on h.id=m.home join workout_social.teams a on a.id=m.away
  join workout_social.players p on p.id=auth.uid()
    and ((p.id=m.home_rep and p.team=m.home) or (p.id=m.away_rep and p.team=m.away))
  where m.season=p_season and m.official order by m.starts_at desc,m.fixture;
$$;

revoke all on function public.goal_submit(text,integer,integer,integer,text),
  public.goal_review(text,integer,boolean), public.goal_seasons(),public.goal_board(text),public.goal_inbox(text)
  from public,anon;
grant execute on function public.goal_submit(text,integer,integer,integer,text),
  public.goal_review(text,integer,boolean), public.goal_seasons(),public.goal_board(text),public.goal_inbox(text)
  to authenticated;
commit;
