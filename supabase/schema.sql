-- =====================================================================
-- Ma boutique en poche : base de données (plusieurs boutiques + abonnements)
-- À coller dans Supabase → SQL Editor → New query → Run.
-- Le script peut être relancé sans danger : il ne supprime aucune donnée.
-- =====================================================================


-- ---------- Administrateurs de l'application (toi, le vendeur) ----------
create table if not exists public.app_admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);
alter table public.app_admins enable row level security;
-- Aucune règle : personne ne peut lire ou modifier cette table depuis l'application.

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.app_admins where user_id = auth.uid())
$$;

-- ---------- Réglages généraux ----------
create table if not exists public.app_settings (
  id               int primary key default 1 check (id = 1),
  trial_days       int     not null default 12 check (trial_days between 0 and 365),
  payments_enabled boolean not null default false,   -- true quand FlexPay est configuré
  usd_to_cdf       numeric not null default 2800 check (usd_to_cdf > 0),
  support_phone    text    not null default '',       -- numéro Mobile Money pour le paiement manuel
  support_whatsapp text    not null default '',
  manual_note      text    not null default ''        -- consignes de paiement manuel
);
insert into public.app_settings (id) values (1) on conflict (id) do nothing;
alter table public.app_settings enable row level security;
drop policy if exists settings_read on public.app_settings;
drop policy if exists settings_admin on public.app_settings;
create policy settings_read  on public.app_settings for select to authenticated using (true);
create policy settings_admin on public.app_settings for update to authenticated using (public.is_admin()) with check (public.is_admin());

-- ---------- Formules d'abonnement (prix fixés dans la page d'administration) ----------
create table if not exists public.plans (
  id          text primary key check (id ~ '^[a-z0-9-]{2,30}$'),
  name        text    not null,
  description text    not null default '',
  price_usd   numeric(10,2) not null check (price_usd > 0),
  period_days int     not null check (period_days between 1 and 1100),
  active      boolean not null default false,
  sort        int     not null default 0
);
-- Formules de départ (modifiables ensuite dans admin.html).
insert into public.plans (id, name, description, price_usd, period_days, active, sort) values
  ('mensuel', 'Mensuel', 'Une boutique, 1 mois', 10, 30, true, 1),
  ('annuel',  'Annuel',  'Une boutique, 12 mois · 2 mois offerts', 100, 365, true, 2)
on conflict (id) do nothing;
alter table public.plans enable row level security;
drop policy if exists plans_read on public.plans;
drop policy if exists plans_admin_ins on public.plans;
drop policy if exists plans_admin_upd on public.plans;
drop policy if exists plans_admin_del on public.plans;
create policy plans_read      on public.plans for select to authenticated using (active or public.is_admin());
create policy plans_admin_ins on public.plans for insert to authenticated with check (public.is_admin());
create policy plans_admin_upd on public.plans for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy plans_admin_del on public.plans for delete to authenticated using (public.is_admin());

-- ---------- Boutiques ----------
create table if not exists public.shops (
  id          uuid primary key default gen_random_uuid(),
  owner       uuid not null references auth.users(id) on delete cascade,
  owner_email text not null default '',
  name        text not null check (char_length(name) between 1 and 80),
  created_at  timestamptz not null default now(),
  trial_ends  timestamptz not null default now(),
  paid_until  timestamptz,
  plan_id     text references public.plans(id),
  blocked     boolean not null default false,
  admin_note  text not null default ''
);
create index if not exists shops_owner on public.shops(owner);
alter table public.shops enable row level security;
drop policy if exists shops_read on public.shops;
create policy shops_read on public.shops for select to authenticated using (owner = auth.uid() or public.is_admin());
-- Pas de règle d'écriture : les boutiques sont créées et modifiées seulement par les fonctions ci-dessous,
-- pour qu'un client ne puisse pas changer lui-même sa date d'abonnement.

create or replace function public.shop_is_active(s public.shops) returns boolean
language sql stable as $$
  select not s.blocked and greatest(s.trial_ends, coalesce(s.paid_until, '-infinity'::timestamptz)) > now()
$$;

create or replace function public.owns_shop(p_shop uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.shops where id = p_shop and owner = auth.uid())
$$;

create or replace function public.can_write_shop(p_shop uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.shops s where s.id = p_shop and s.owner = auth.uid() and public.shop_is_active(s))
$$;

-- Créer une boutique : la première boutique d'un compte a l'essai gratuit, les suivantes sont à payer.
create or replace function public.create_shop(p_name text) returns public.shops
language plpgsql security definer set search_path = public as $$
declare
  v_shop public.shops;
  v_trial int;
  v_count int;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  p_name := btrim(coalesce(p_name, ''));
  if char_length(p_name) < 1 or char_length(p_name) > 80 then raise exception 'Nom de boutique invalide'; end if;
  select count(*) into v_count from public.shops where owner = auth.uid();
  if v_count >= 50 then raise exception 'Nombre maximum de boutiques atteint'; end if;
  select trial_days into v_trial from public.app_settings where id = 1;
  insert into public.shops (owner, owner_email, name, trial_ends)
  values (auth.uid(), coalesce(auth.jwt() ->> 'email', ''), p_name,
          case when v_count = 0 then now() + make_interval(days => coalesce(v_trial, 0)) else now() end)
  returning * into v_shop;
  return v_shop;
end $$;

create or replace function public.rename_shop(p_shop uuid, p_name text) returns void
language plpgsql security definer set search_path = public as $$
begin
  p_name := btrim(coalesce(p_name, ''));
  if char_length(p_name) < 1 or char_length(p_name) > 80 then raise exception 'Nom de boutique invalide'; end if;
  update public.shops set name = p_name where id = p_shop and owner = auth.uid();
end $$;

-- ---------- Données des boutiques (stock, ventes, clients...) ----------
create table if not exists public.docs (
  shop_id    uuid        not null references public.shops(id) on delete cascade,
  col        text        not null check (char_length(col) <= 30),
  id         text        not null check (char_length(id) <= 64),
  data       jsonb       check (data is null or octet_length(data::text) < 300000),
  deleted    boolean     not null default false,
  updated_at timestamptz not null default now(),
  primary key (shop_id, col, id)
);
create index if not exists docs_shop_updated on public.docs (shop_id, updated_at);
alter table public.docs enable row level security;
drop policy if exists docs_read on public.docs;
drop policy if exists docs_insert on public.docs;
drop policy if exists docs_update on public.docs;
-- Lecture : toujours permise au propriétaire (même abonnement expiré, pour consulter et exporter).
create policy docs_read   on public.docs for select to authenticated using (public.owns_shop(shop_id));
-- Écriture : seulement si l'essai ou l'abonnement est en cours.
create policy docs_insert on public.docs for insert to authenticated with check (public.can_write_shop(shop_id));
create policy docs_update on public.docs for update to authenticated using (public.owns_shop(shop_id)) with check (public.can_write_shop(shop_id));

create or replace function public.docs_touch() returns trigger language plpgsql as $$
begin new.updated_at := clock_timestamp(); return new; end $$;
drop trigger if exists docs_touch on public.docs;
create trigger docs_touch before insert or update on public.docs for each row execute function public.docs_touch();

do $$ begin
  alter publication supabase_realtime add table public.docs;
exception when duplicate_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.shops;
exception when duplicate_object then null; end $$;

-- ---------- Paiements ----------
create table if not exists public.payments (
  id           uuid primary key default gen_random_uuid(),
  shop_id      uuid not null references public.shops(id) on delete cascade,
  plan_id      text references public.plans(id),
  period_days  int  not null,
  amount       numeric(12,2) not null,
  currency     text not null check (currency in ('USD','CDF')),
  amount_usd   numeric(12,2) not null,
  phone        text not null default '',
  provider     text not null default 'flexpay',   -- flexpay | manuel
  reference    text unique,
  order_number text,
  status       text not null default 'pending' check (status in ('pending','paid','failed')),
  message      text not null default '',
  created_by   uuid,
  created_at   timestamptz not null default now(),
  paid_at      timestamptz
);
create index if not exists payments_shop on public.payments(shop_id, created_at desc);
alter table public.payments enable row level security;
drop policy if exists payments_read on public.payments;
create policy payments_read on public.payments for select to authenticated using (public.owns_shop(shop_id) or public.is_admin());
-- Écriture uniquement par les fonctions serveur (Edge Functions) et l'administrateur.

-- Valider un paiement et prolonger l'abonnement (appelé par le serveur, une seule fois par paiement).
create or replace function public.settle_payment(p_payment uuid) returns public.shops
language plpgsql security definer set search_path = public as $$
declare
  v_pay  public.payments;
  v_shop public.shops;
begin
  select * into v_pay from public.payments where id = p_payment for update;
  if not found then raise exception 'Paiement introuvable'; end if;
  if v_pay.status = 'paid' then
    select * into v_shop from public.shops where id = v_pay.shop_id; return v_shop;
  end if;
  update public.payments set status = 'paid', paid_at = now() where id = p_payment;
  update public.shops
     set paid_until = greatest(now(), coalesce(paid_until, now()), trial_ends) + make_interval(days => v_pay.period_days),
         plan_id = coalesce(v_pay.plan_id, plan_id)
   where id = v_pay.shop_id
  returning * into v_shop;
  return v_shop;
end $$;
revoke all on function public.settle_payment(uuid) from public, anon, authenticated;
grant execute on function public.settle_payment(uuid) to service_role;

-- ---------- Fonctions d'administration ----------
-- Activation manuelle (paiement reçu hors application) : prolonge et garde une trace.
create or replace function public.admin_extend_shop(p_shop uuid, p_days int, p_plan text default null,
                                                    p_amount_usd numeric default 0, p_note text default '')
returns public.shops
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.is_admin() then raise exception 'Réservé à l''administrateur'; end if;
  if p_days is null or p_days < 1 or p_days > 1100 then raise exception 'Durée invalide'; end if;
  insert into public.payments (shop_id, plan_id, period_days, amount, currency, amount_usd, provider, reference, status, message, created_by)
  values (p_shop, p_plan, p_days, coalesce(p_amount_usd, 0), 'USD', coalesce(p_amount_usd, 0), 'manuel',
          'MAN-' || replace(gen_random_uuid()::text, '-', ''), 'pending', coalesce(p_note, ''), auth.uid())
  returning id into v_id;
  return public.settle_payment(v_id);
end $$;

create or replace function public.admin_update_shop(p_shop uuid, p_paid_until timestamptz, p_blocked boolean, p_note text)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Réservé à l''administrateur'; end if;
  update public.shops set paid_until = p_paid_until, blocked = coalesce(p_blocked, false), admin_note = coalesce(p_note, '')
   where id = p_shop;
end $$;

revoke all on function public.admin_extend_shop(uuid, int, text, numeric, text) from public, anon;
revoke all on function public.admin_update_shop(uuid, timestamptz, boolean, text) from public, anon;
revoke all on function public.create_shop(text) from public, anon;
revoke all on function public.rename_shop(uuid, text) from public, anon;
grant execute on function public.admin_extend_shop(uuid, int, text, numeric, text) to authenticated;
grant execute on function public.admin_update_shop(uuid, timestamptz, boolean, text) to authenticated;
grant execute on function public.create_shop(text) to authenticated;
grant execute on function public.rename_shop(uuid, text) to authenticated;

-- ---------- Droits d'accès aux tables (indispensable sur les nouveaux projets Supabase) ----------
-- Les règles RLS ci-dessus décident ensuite QUI voit QUOI.
grant usage on schema public to anon, authenticated, service_role;
grant select, insert, update on public.docs to authenticated;
grant select on public.shops, public.payments, public.app_settings to authenticated;
grant update on public.app_settings to authenticated;
grant select, insert, update, delete on public.plans to authenticated;
grant all on public.docs, public.shops, public.payments, public.plans, public.app_settings, public.app_admins to service_role;
grant execute on function public.is_admin(), public.owns_shop(uuid), public.can_write_shop(uuid),
  public.shop_is_active(public.shops) to anon, authenticated, service_role;

-- ---------- Après avoir créé TON compte dans l'application, deviens administrateur : ----------
-- insert into public.app_admins (user_id) select id from auth.users where email = 'ton-email@exemple.com';
