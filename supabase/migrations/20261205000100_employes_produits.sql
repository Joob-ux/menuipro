-- Employés : ajouter un produit (panneau) au catalogue, sans pouvoir modifier ni supprimer les produits existants.
create or replace function public.employe_ajouter_panneau(p_nom text, p_ep integer, p_prix integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare q uuid; cat jsonb; nouveau jsonb;
begin
  select quincaillerie_id into q from profils where id = auth.uid() and role in ('employe', 'quincaillerie');
  if q is null then select id into q from quincailleries where owner_id = auth.uid(); end if;
  if q is null or not prive.est_membre(q) then raise exception 'modification_interdite'; end if;
  p_nom := btrim(coalesce(p_nom, ''));
  if char_length(p_nom) < 2 or char_length(p_nom) > 60 then raise exception 'nom_invalide'; end if;
  if p_ep is null or p_ep < 1 or p_ep > 100 then raise exception 'epaisseur_invalide'; end if;
  if p_prix is null or p_prix < 0 or p_prix > 10000000 then raise exception 'prix_invalide'; end if;
  select catalogue into cat from quincailleries where id = q for update;
  if jsonb_array_length(coalesce(cat->'panneaux', '[]'::jsonb)) >= 60 then raise exception 'catalogue_plein'; end if;
  nouveau := jsonb_build_object('id', 'pan' || replace(gen_random_uuid()::text, '-', ''), 'nom', p_nom, 'ep', p_ep, 'prix', p_prix, 'ajoute_par', auth.uid());
  update quincailleries set catalogue = jsonb_set(coalesce(cat, '{}'::jsonb), '{panneaux}', coalesce(cat->'panneaux', '[]'::jsonb) || nouveau), updated_at = now() where id = q;
  return nouveau;
end $$;
revoke all on function public.employe_ajouter_panneau(text, integer, integer) from public, anon;
grant execute on function public.employe_ajouter_panneau(text, integer, integer) to authenticated;
