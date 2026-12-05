-- MenuiPro — employés d'une quincaillerie.
-- Chaque employé a son propre compte (son numéro + son code PIN) mais travaille sur le compte de la quincaillerie :
-- il voit et traite les commandes reçues. Le propriétaire garde seul : prix/catalogue, employés, retrait de menuisiers.
-- Traçabilité : chaque changement sur une commande enregistre QUI l'a fait (commandes.traite_par + historique).

-- ---------- 1. Nouveau rôle « employe » ----------
alter table public.profils drop constraint if exists profils_role_check;
alter table public.profils add constraint profils_role_check check (role in ('menuisier', 'quincaillerie', 'admin', 'employe'));

-- Membre d'une quincaillerie = son propriétaire ou un de ses employés.
create or replace function prive.est_membre(q uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.quincailleries where id = q and owner_id = auth.uid())
      or exists (select 1 from public.profils where id = auth.uid() and role = 'employe' and quincaillerie_id = q)
$$;
create or replace function prive.est_employe() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profils where id = auth.uid() and role = 'employe')
$$;
revoke all on function prive.est_membre(uuid), prive.est_employe() from public, anon;
grant execute on function prive.est_membre(uuid), prive.est_employe() to authenticated;

-- ---------- 2. Commandes : les employés les voient et les traitent, mais n'en passent pas ----------
drop policy if exists commandes_lire on public.commandes;
create policy commandes_lire on public.commandes for select to authenticated
  using (menuisier_id = (select auth.uid()) or prive.est_membre(quincaillerie_id));
drop policy if exists commandes_statut on public.commandes;
create policy commandes_statut on public.commandes for update to authenticated
  using (prive.est_membre(quincaillerie_id)) with check (prive.est_membre(quincaillerie_id));
drop policy if exists commandes_creer on public.commandes;
create policy commandes_creer on public.commandes for insert to authenticated
  with check (menuisier_id = (select auth.uid()) and quincaillerie_id = (select prive.ma_quincaillerie())
              and prive.quinc_active(quincaillerie_id) and not prive.est_employe());

-- ---------- 3. Traçabilité ----------
alter table public.commandes add column if not exists traite_par uuid references public.profils(id) on delete set null;
alter table public.commandes add column if not exists traite_le timestamptz;

create table if not exists public.commandes_historique (
  id bigint generated always as identity primary key,
  commande_id uuid not null references public.commandes(id) on delete cascade,
  par uuid references public.profils(id) on delete set null,
  statut text,
  reponse_modifiee boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists commandes_historique_cmd on public.commandes_historique(commande_id, created_at desc);
alter table public.commandes_historique enable row level security; -- lu uniquement par fonction

-- Qui a traité : posé par la base (impossible à falsifier depuis l'application).
create or replace function public.tracer_commande() returns trigger language plpgsql set search_path = public as $$
begin
  if auth.uid() is not null and (new.statut is distinct from old.statut or new.reponse is distinct from old.reponse) then
    new.traite_par = auth.uid(); new.traite_le = now();
  else
    new.traite_par = old.traite_par; new.traite_le = old.traite_le;
  end if;
  return new;
end $$;
drop trigger if exists t_tracer_commande on public.commandes;
create trigger t_tracer_commande before update on public.commandes for each row execute function public.tracer_commande();

create or replace function public.historiser_commande() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.statut is distinct from old.statut or new.reponse is distinct from old.reponse then
    insert into commandes_historique (commande_id, par, statut, reponse_modifiee)
    values (new.id, auth.uid(), new.statut, new.reponse is distinct from old.reponse);
  end if;
  return new;
end $$;
revoke all on function public.historiser_commande() from public, anon, authenticated;
drop trigger if exists t_historiser_commande on public.commandes;
create trigger t_historiser_commande after update on public.commandes for each row execute function public.historiser_commande();

-- ---------- 4. Commandes reçues : pour le propriétaire ET ses employés, avec qui a traité ----------
create or replace function public.commandes_recues()
returns json language sql stable security definer set search_path = public as $$
  select coalesce(json_agg(x order by x.created_at desc), '[]'::json) from (
    select c.id, c.meuble, c.lignes, c.total, c.statut, c.reponse, c.repondu_le, c.created_at, c.traite_le,
           json_build_object('nom', p.nom, 'telephone', p.telephone) as profils,
           case when t.id is null then null else json_build_object('nom', t.nom, 'telephone', t.telephone, 'role', t.role) end as traite_par,
           (select coalesce(json_agg(json_build_object('statut', h.statut, 'reponse', h.reponse_modifiee, 'le', h.created_at,
                     'nom', hp.nom, 'telephone', hp.telephone) order by h.created_at desc), '[]'::json)
              from commandes_historique h left join profils hp on hp.id = h.par where h.commande_id = c.id) as historique
    from commandes c left join profils p on p.id = c.menuisier_id left join profils t on t.id = c.traite_par
    where prive.est_membre(c.quincaillerie_id)
    order by c.created_at desc limit 100) x
$$;

-- Les employés voient aussi la liste des menuisiers (nom, téléphone).
create or replace function public.mes_menuisiers()
returns table (id uuid, nom text, telephone text, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select m.id, m.nom, m.telephone, m.created_at
  from profils m
  where m.role = 'menuisier' and m.quincaillerie_id is not null and prive.est_membre(m.quincaillerie_id)
  order by m.created_at desc
$$;

-- ---------- 5. Le propriétaire liste ses employés (avec leur activité) ----------
create or replace function public.mes_employes()
returns json language sql stable security definer set search_path = public as $$
  select coalesce(json_agg(x order by x.created_at desc), '[]'::json) from (
    select e.id, e.nom, e.telephone, e.created_at,
           (u.banned_until is not null and u.banned_until > now()) as bloque,
           (select count(*) from commandes_historique h where h.par = e.id) as actions,
           (select max(created_at) from commandes_historique h where h.par = e.id) as derniere_action
    from profils e join quincailleries q on q.id = e.quincaillerie_id left join auth.users u on u.id = e.id
    where q.owner_id = auth.uid() and e.role = 'employe') x
$$;
revoke all on function public.commandes_recues(), public.mes_menuisiers(), public.mes_employes() from public, anon;
grant execute on function public.commandes_recues(), public.mes_menuisiers(), public.mes_employes() to authenticated;

-- ---------- 6. Création d'un compte employé (par la fonction serveur, clé de service) ----------
create or replace function public.svc_configurer_compte(p_user uuid, p_type text, p_quinc_nom text default null,
  p_whatsapp text default null, p_commune text default null, p_code text default null)
returns json language plpgsql security definer set search_path = public as $$
declare q public.quincailleries;
begin
  perform set_config('menuipro.autorise', 'oui', true);
  if p_type = 'quincaillerie' then
    if coalesce(char_length(trim(p_quinc_nom)), 0) < 2 then raise exception 'nom_quincaillerie_manquant'; end if;
    insert into quincailleries (owner_id, nom, whatsapp, commune)
    values (p_user, trim(p_quinc_nom), nullif(trim(p_whatsapp), ''), nullif(trim(p_commune), '')) returning * into q;
    update profils set role = 'quincaillerie', quincaillerie_id = q.id where id = p_user;
    return json_build_object('code', q.code, 'quincaillerie', q.nom);
  elsif p_type = 'employe' then
    select * into q from quincailleries where code = upper(trim(coalesce(p_code, '')));
    if not found then raise exception 'code_inconnu'; end if;
    update profils set role = 'employe', quincaillerie_id = q.id where id = p_user;
    return json_build_object('quincaillerie', q.nom);
  elsif p_type = 'menuisier' then
    if nullif(trim(p_code), '') is not null then
      select * into q from quincailleries where code = upper(trim(p_code));
      if not found then raise exception 'code_inconnu'; end if;
    else
      select * into q from quincailleries where id = prive.quinc_par_defaut();
      if not found then return json_build_object(); end if;
    end if;
    update profils set quincaillerie_id = q.id where id = p_user;
    return json_build_object('quincaillerie', q.nom);
  elsif p_type = 'admin' then
    update profils set role = 'admin' where id = p_user;
    return json_build_object();
  end if;
  raise exception 'type_inconnu';
end $$;
revoke all on function public.svc_configurer_compte(uuid, text, text, text, text, text) from public, anon, authenticated;
grant execute on function public.svc_configurer_compte(uuid, text, text, text, text, text) to service_role;
