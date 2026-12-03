create table public.rounds (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  course_name text not null,
  length text not null check (length in ('nine', 'eighteen')),
  date_played timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create table public.hole_scores (
  id uuid primary key default gen_random_uuid(),
  round_id uuid not null references public.rounds(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  hole_number int not null check (hole_number between 1 and 18),
  par int not null check (par between 3 and 6),
  score int not null default 0 check (score >= 0),
  putts int not null default 0 check (putts >= 0),
  fairway_hit boolean,
  green_in_regulation boolean not null default false,
  unique (round_id, hole_number)
);

create table public.shots (
  id uuid primary key default gen_random_uuid(),
  round_id uuid not null references public.rounds(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  hole_number int not null check (hole_number between 1 and 18),
  shot_number int not null check (shot_number >= 1),
  club text,
  start_lat double precision,
  start_lng double precision,
  end_lat double precision,
  end_lng double precision,
  distance_yards int check (distance_yards is null or distance_yards >= 0),
  created_at timestamptz not null default now()
);

-- Indexes for RLS predicates and foreign keys
create index rounds_user_id_date_played_idx on public.rounds (user_id, date_played desc);
create index hole_scores_round_id_idx on public.hole_scores (round_id);
create index hole_scores_user_id_idx on public.hole_scores (user_id);
create index shots_round_id_idx on public.shots (round_id);
create index shots_user_id_idx on public.shots (user_id);

-- Explicit privileges for authenticated users (anonymous sign-ins use the authenticated role)
revoke all on public.rounds, public.hole_scores, public.shots from anon;
grant select, insert, update, delete on public.rounds, public.hole_scores, public.shots to authenticated;

-- Enable Row Level Security
alter table public.rounds enable row level security;
alter table public.hole_scores enable row level security;
alter table public.shots enable row level security;

-- RLS Policies: rounds
create policy "Users can view their own rounds"
  on public.rounds for select
  to authenticated
  using ((select auth.uid()) = user_id);

create policy "Users can insert their own rounds"
  on public.rounds for insert
  to authenticated
  with check ((select auth.uid()) = user_id);

create policy "Users can update their own rounds"
  on public.rounds for update
  to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

create policy "Users can delete their own rounds"
  on public.rounds for delete
  to authenticated
  using ((select auth.uid()) = user_id);

-- RLS Policies: hole_scores
create policy "Users can view their own hole scores"
  on public.hole_scores for select
  to authenticated
  using ((select auth.uid()) = user_id);

create policy "Users can insert their own hole scores"
  on public.hole_scores for insert
  to authenticated
  with check (
    (select auth.uid()) = user_id
    and exists (
      select 1 from public.rounds r
      where r.id = round_id and r.user_id = (select auth.uid())
    )
  );

create policy "Users can update their own hole scores"
  on public.hole_scores for update
  to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

create policy "Users can delete their own hole scores"
  on public.hole_scores for delete
  to authenticated
  using ((select auth.uid()) = user_id);

-- RLS Policies: shots
create policy "Users can view their own shots"
  on public.shots for select
  to authenticated
  using ((select auth.uid()) = user_id);

create policy "Users can insert their own shots"
  on public.shots for insert
  to authenticated
  with check (
    (select auth.uid()) = user_id
    and exists (
      select 1 from public.rounds r
      where r.id = round_id and r.user_id = (select auth.uid())
    )
  );

create policy "Users can update their own shots"
  on public.shots for update
  to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

create policy "Users can delete their own shots"
  on public.shots for delete
  to authenticated
  using ((select auth.uid()) = user_id);
