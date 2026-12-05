-- MenuiPro — les employés ajoutent et suppriment des articles et des panneaux du catalogue.
-- Ils ne modifient toujours pas les prix existants (seul le propriétaire le fait).
-- Chaque ajout et chaque suppression est noté dans un journal que le propriétaire consulte.

-- ---------- Journal des changements du catalogue ----------
create table if not exists public.catalogue_journal (
  id bigint generated always as identity primary key,
  quincaillerie_id uuid not null references public.quincailleries(id) on delete cascade,
  par uuid references auth.users(id) on delete set null,
  action text not null check (action in ('ajout_panneau', 'suppression_panneau', 'ajout_article', 'suppression_article')),
  element jsonb not null check (pg_column_size(element) < 4000),
  le timestamptz not null default now()
);
create index if not exists catalogue_journal_quinc on public.catalogue_journal(quincaillerie_id, le desc);
alter table public.catalogue_journal enable row level security;
-- Lecture : le propriétaire de la quincaillerie seulement. Écriture : uniquement par les fonctions ci-dessous.
drop policy if exists catalogue_journal_lire on public.catalogue_journal;
create policy catalogue_journal_lire on public.catalogue_journal for select to authenticated
  using (prive.est_proprietaire(quincaillerie_id));
revoke insert, update, delete on public.catalogue_journal from anon, authenticated;

-- Quincaillerie de l'appelant (employé ou propriétaire), sinon refus.
create or replace function prive.ma_quinc_membre() returns uuid
language plpgsql stable security definer set search_path = public as $$
declare q uuid;
begin
  select quincaillerie_id into q from profils where id = auth.uid() and role in ('employe', 'quincaillerie');
  if q is null then select id into q from quincailleries where owner_id = auth.uid(); end if;
  if q is null or not prive.est_membre(q) then raise exception 'modification_interdite'; end if;
  return q;
end $$;
revoke all on function prive.ma_quinc_membre() from public, anon;
grant execute on function prive.ma_quinc_membre() to authenticated;

-- ---------- Ajouter un panneau (comme avant, mais noté au journal) ----------
create or replace function public.employe_ajouter_panneau(p_nom text, p_ep integer, p_prix integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare q uuid := prive.ma_quinc_membre(); cat jsonb; nouveau jsonb;
begin
  p_nom := btrim(coalesce(p_nom, ''));
  if char_length(p_nom) < 2 or char_length(p_nom) > 60 then raise exception 'nom_invalide'; end if;
  if p_ep is null or p_ep < 1 or p_ep > 100 then raise exception 'epaisseur_invalide'; end if;
  if p_prix is null or p_prix < 0 or p_prix > 10000000 then raise exception 'prix_invalide'; end if;
  select catalogue into cat from quincailleries where id = q for update;
  if jsonb_array_length(coalesce(cat->'panneaux', '[]'::jsonb)) >= 60 then raise exception 'catalogue_plein'; end if;
  nouveau := jsonb_build_object('id', 'pan' || replace(gen_random_uuid()::text, '-', ''), 'nom', p_nom, 'ep', p_ep, 'prix', p_prix, 'ajoute_par', auth.uid());
  update quincailleries set catalogue = jsonb_set(coalesce(cat, '{}'::jsonb), '{panneaux}', coalesce(cat->'panneaux', '[]'::jsonb) || nouveau), updated_at = now() where id = q;
  insert into catalogue_journal (quincaillerie_id, par, action, element) values (q, auth.uid(), 'ajout_panneau', nouveau);
  return nouveau;
end $$;

-- ---------- Supprimer un panneau (jamais le contreplaqué des dos, jamais le dernier panneau du caisson) ----------
create or replace function public.employe_supprimer_panneau(p_id text)
returns void language plpgsql security definer set search_path = public as $$
declare q uuid := prive.ma_quinc_membre(); cat jsonb; cible jsonb; reste jsonb;
begin
  select catalogue into cat from quincailleries where id = q for update;
  select x into cible from jsonb_array_elements(coalesce(cat->'panneaux', '[]'::jsonb)) x where x->>'id' = p_id;
  if cible is null then raise exception 'element_inconnu'; end if;
  if coalesce((cible->>'dos')::boolean, false) then raise exception 'panneau_dos'; end if;
  select coalesce(jsonb_agg(x), '[]'::jsonb) into reste from jsonb_array_elements(cat->'panneaux') x where x->>'id' <> p_id;
  if not exists (select 1 from jsonb_array_elements(reste) x where not coalesce((x->>'dos')::boolean, false)) then raise exception 'dernier_panneau'; end if;
  update quincailleries set catalogue = jsonb_set(cat, '{panneaux}', reste), updated_at = now() where id = q;
  insert into catalogue_journal (quincaillerie_id, par, action, element) values (q, auth.uid(), 'suppression_panneau', cible);
end $$;

-- ---------- Ajouter un article (accessoire vendu par la quincaillerie) ----------
create or replace function public.employe_ajouter_article(p_nom text, p_unite text, p_prix integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare q uuid := prive.ma_quinc_membre(); cat jsonb; nouveau jsonb;
begin
  p_nom := btrim(coalesce(p_nom, '')); p_unite := coalesce(nullif(btrim(coalesce(p_unite, '')), ''), 'pièce');
  if char_length(p_nom) < 2 or char_length(p_nom) > 60 then raise exception 'nom_invalide'; end if;
  if char_length(p_unite) > 20 then raise exception 'unite_invalide'; end if;
  if p_prix is null or p_prix < 0 or p_prix > 10000000 then raise exception 'prix_invalide'; end if;
  select catalogue into cat from quincailleries where id = q for update;
  if jsonb_array_length(coalesce(cat->'articles', '[]'::jsonb)) >= 200 then raise exception 'catalogue_plein'; end if;
  nouveau := jsonb_build_object('id', 'art' || replace(gen_random_uuid()::text, '-', ''), 'e', '🛍️', 'nom', p_nom, 'unite', p_unite, 'prix', p_prix, 'ajoute_par', auth.uid());
  update quincailleries set catalogue = jsonb_set(coalesce(cat, '{}'::jsonb), '{articles}', coalesce(cat->'articles', '[]'::jsonb) || nouveau), updated_at = now() where id = q;
  insert into catalogue_journal (quincaillerie_id, par, action, element) values (q, auth.uid(), 'ajout_article', nouveau);
  return nouveau;
end $$;

-- ---------- Supprimer un article ----------
create or replace function public.employe_supprimer_article(p_id text)
returns void language plpgsql security definer set search_path = public as $$
declare q uuid := prive.ma_quinc_membre(); cat jsonb; cible jsonb;
begin
  select catalogue into cat from quincailleries where id = q for update;
  select x into cible from jsonb_array_elements(coalesce(cat->'articles', '[]'::jsonb)) x where x->>'id' = p_id;
  if cible is null then raise exception 'element_inconnu'; end if;
  update quincailleries set catalogue = jsonb_set(cat, '{articles}',
    (select coalesce(jsonb_agg(x), '[]'::jsonb) from jsonb_array_elements(cat->'articles') x where x->>'id' <> p_id)), updated_at = now() where id = q;
  insert into catalogue_journal (quincaillerie_id, par, action, element) values (q, auth.uid(), 'suppression_article', cible);
end $$;

-- ---------- Le propriétaire lit le journal (avec le nom de qui a fait le changement) ----------
create or replace function public.journal_catalogue()
returns json language sql stable security definer set search_path = public as $$
  select coalesce(json_agg(x order by x.le desc), '[]'::json) from (
    select j.action, j.element, j.le, p.nom, p.telephone
    from catalogue_journal j join quincailleries q on q.id = j.quincaillerie_id left join profils p on p.id = j.par
    where q.owner_id = auth.uid()
    order by j.le desc limit 100) x
$$;

revoke all on function public.employe_ajouter_panneau(text, integer, integer), public.employe_supprimer_panneau(text),
  public.employe_ajouter_article(text, text, integer), public.employe_supprimer_article(text), public.journal_catalogue() from public, anon;
grant execute on function public.employe_ajouter_panneau(text, integer, integer), public.employe_supprimer_panneau(text),
  public.employe_ajouter_article(text, text, integer), public.employe_supprimer_article(text), public.journal_catalogue() to authenticated;
