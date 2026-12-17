begin;
insert into auth.users(id) select ('10000000-0000-4000-8000-00000000000'||i)::uuid from generate_series(1,3) i;
insert into workout_social.teams(id,name,symbol) values
  ('20000000-0000-4000-8000-000000000001','홈','🌲'),('20000000-0000-4000-8000-000000000002','원정','🌊');
insert into workout_social.players(id,nickname,animal,sport,team)
  select ('10000000-0000-4000-8000-00000000000'||i)::uuid,'대표'||i,'cat','fieldHockey',
    ('20000000-0000-4000-8000-00000000000'||case when i=2 then 2 else 1 end)::uuid from generate_series(1,3) i;

create function pg_temp.check_true(ok boolean,msg text) returns void language plpgsql as $$
begin
  if ok is distinct from true then raise exception 'Failed: %',msg using errcode='XX000'; end if;
end;
$$;
create function pg_temp.blocked(command text) returns void language plpgsql as $$
begin
  execute command;
  raise exception 'Unexpected success: %',command using errcode='XX000';
exception when raise_exception or insufficient_privilege or unique_violation then null;
end;
$$;

set local role service_role;
select public.goal_register(fixture,season,official,starts_at,
  '20000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002',
  '10000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002')
  from (values ('m1','winter',true,now()),('m2','winter',true,now()),('m3','spring',true,now()),
               ('practice','friendly',false,now()),('future','winter',true,now()+interval '1 day')) f(fixture,season,official,starts_at);

set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
select pg_temp.check_true(not has_function_privilege(current_user,
  'public.goal_register(text,text,boolean,timestamptz,uuid,uuid,uuid,uuid)','execute'),'organizer only');
select pg_temp.check_true(not has_function_privilege('anon','public.goal_board(text)','execute'),'anonymous read');
select pg_temp.blocked('update workout_social.goal_matches set official=true');
select pg_temp.check_true(not exists(select from public.goal_seasons() where season='friendly'),'practice season hidden');
select pg_temp.blocked($q$select public.goal_submit('practice',0,9,1,'p')$q$);
select pg_temp.blocked($q$select public.goal_submit('future',0,9,1,'p')$q$);
select pg_temp.blocked($q$select public.goal_submit('m1',0,-1,1,'p')$q$);
select pg_temp.blocked($q$select public.goal_submit('m1',0,1,1,' ')$q$);
select public.goal_submit('m1',0,3,1,'sheet-A');
select pg_temp.blocked($q$select public.goal_review('m1',1,true)$q$);
select pg_temp.check_true(not exists(select from public.goal_board('winter')),'pending excluded');

-- A teammate who was not nominated cannot review or see the score sheet.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000003',true);
select pg_temp.blocked($q$select public.goal_review('m1',1,true)$q$);
select pg_temp.check_true(not exists(select from public.goal_inbox('winter')),'private inbox');

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',true);
select pg_temp.check_true((select can_review and sheet='sheet-A' from public.goal_inbox('winter') where fixture='m1'),'opponent review');
select public.goal_review('m1',1,false);
select pg_temp.check_true(not exists(select from public.goal_board('winter')),'disputed excluded');
select public.goal_submit('m1',2,3,0,'sheet-A corrected');

select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
select pg_temp.blocked($q$select public.goal_review('m1',1,true)$q$);
select public.goal_review('m1',3,true);
select pg_temp.blocked($q$select public.goal_review('m1',3,true)$q$);
select pg_temp.blocked($q$select public.goal_submit('m1',4,9,0,'overwrite')$q$);
select pg_temp.check_true((select points=0 and place=2 and played=1 from public.goal_board('winter') where title='원정'),'shutout');
select pg_temp.check_true((select points=3 and place=1 from public.goal_board('winter') where title='홈'),'winner');
select public.goal_submit('m2',0,0,3,'sheet-B');
select public.goal_submit('m3',0,8,1,'sheet-C');
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',true);
select public.goal_review('m2',1,true);
select public.goal_review('m3',1,true);
select pg_temp.check_true((select count(*)=2 and bool_and(points=3 and played=2 and place=1) from public.goal_board('winter')),'season totals and ties');
select pg_temp.check_true((select points=8 and played=1 from public.goal_board('spring') where title='홈'),'separate seasons');
select pg_temp.check_true((select bool_and(score=0) from public.ranking_board('week','teams')),'XP independent');
rollback;
