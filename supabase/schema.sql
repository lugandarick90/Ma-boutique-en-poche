-- Ma boutique en poche : base de données de synchronisation.
-- À coller une seule fois dans Supabase → SQL Editor → New query → Run.

create table if not exists public.docs (
  owner      uuid        not null default auth.uid() references auth.users(id) on delete cascade,
  col        text        not null,
  id         text        not null,
  data       jsonb,
  deleted    boolean     not null default false,
  updated_at timestamptz not null default now(),
  primary key (owner, col, id)
);
create index if not exists docs_owner_updated on public.docs (owner, updated_at);

-- Chaque compte de boutique ne voit et ne modifie que ses propres données.
alter table public.docs enable row level security;
drop policy if exists docs_select_own on public.docs;
drop policy if exists docs_insert_own on public.docs;
drop policy if exists docs_update_own on public.docs;
create policy docs_select_own on public.docs for select to authenticated using (auth.uid() = owner);
create policy docs_insert_own on public.docs for insert to authenticated with check (auth.uid() = owner);
create policy docs_update_own on public.docs for update to authenticated using (auth.uid() = owner) with check (auth.uid() = owner);
-- Pas de suppression physique : l'application marque les lignes « deleted » pour que les autres téléphones le sachent.

-- L'heure de modification est donnée par le serveur (les horloges des téléphones peuvent être fausses).
create or replace function public.docs_touch() returns trigger language plpgsql as $$
begin new.updated_at := clock_timestamp(); return new; end $$;
drop trigger if exists docs_touch on public.docs;
create trigger docs_touch before insert or update on public.docs for each row execute function public.docs_touch();

-- Mises à jour en direct entre les téléphones.
do $$ begin
  alter publication supabase_realtime add table public.docs;
exception when duplicate_object then null; end $$;
