-- Run against an isolated database after applying the migration. Rolls back all fixtures.
begin;
insert into auth.users(id) values
 ('00000000-0000-4000-8000-000000000001'),('00000000-0000-4000-8000-000000000002'),
 ('00000000-0000-4000-8000-000000000003');

set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',true);
select public.ranking_profile('민지','cat','basic');
select public.ranking_create_team('서울','🌲');
select set_config('test.friend_invite',public.ranking_invite('friend')::text,true);
select set_config('test.team_invite',public.ranking_invite('team')::text,true);
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000002',true);
select public.ranking_profile('지수','rabbit','running');
do $$
begin
  if (select count(*) from public.ranking_board('day','friends')) <> 1 then raise exception 'private standings'; end if;
  perform public.ranking_accept(current_setting('test.friend_invite')::uuid);
  perform public.ranking_accept(current_setting('test.friend_invite')::uuid);
  perform public.ranking_accept(current_setting('test.team_invite')::uuid);
  if (select count(*) from public.ranking_board('week','friends')) <> 2 then raise exception 'friend symmetry'; end if;
  if (select team_name from public.ranking_me()) <> '서울' then raise exception 'team missing'; end if;
end;
$$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000003',true);
select public.ranking_profile('수연','dog','fieldHockey');
do $$
begin
  begin
    perform public.ranking_accept(current_setting('test.friend_invite')::uuid);
    raise exception 'used invite accepted' using errcode='XX000';
  exception when raise_exception then null;
  end;
  if exists(select 1 from public.ranking_board('month','teams')) then raise exception 'unrelated team visible'; end if;
  if has_function_privilege(current_user,'public.ranking_verified_workout(uuid,uuid,timestamptz,integer,integer,integer)','EXECUTE')
    then raise exception 'client can award points'; end if;
end;
$$;
reset role;
set local role service_role;
select public.ranking_verified_workout('00000000-0000-4000-8000-000000000001','aaaaaaaa-0000-4000-8000-000000000001',now(),5400,8000,650);
select public.ranking_verified_workout('00000000-0000-4000-8000-000000000001','aaaaaaaa-0000-4000-8000-000000000001',now(),5400,8000,650);
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',true);
do $$
declare period text;
begin
  foreach period in array array['day','week','month'] loop
    if (select score from public.ranking_board(period,'friends') where place=1) is distinct from 127.0 then raise exception 'personal score'; end if;
    if (select score from public.ranking_board(period,'teams')) is distinct from 63.5 then raise exception 'team score'; end if;
  end loop;
  perform public.ranking_leave_team();
  if (select team_name from public.ranking_me()) is not null then raise exception 'leave failed'; end if;
end;
$$;
rollback;
