-- MenuiPro — alerte sur le téléphone de la quincaillerie à chaque nouvelle commande (notification web push),
-- même quand l'appli est fermée. Pas de compte WhatsApp ni de service payant.
create table if not exists public.abonnements_push (
  id        bigint generated always as identity primary key,
  user_id   uuid not null default auth.uid() references auth.users(id) on delete cascade,
  endpoint  text not null unique check (char_length(endpoint) <= 1000 and endpoint like 'https://%'),
  p256dh    text not null check (char_length(p256dh) <= 200),
  auth      text not null check (char_length(auth) <= 100),
  cree_le   timestamptz not null default now()
);
alter table public.abonnements_push enable row level security;
create policy "abonnements_push_moi_lire" on public.abonnements_push for select to authenticated using (user_id = (select auth.uid()));
create policy "abonnements_push_moi_ajouter" on public.abonnements_push for insert to authenticated with check (user_id = (select auth.uid()));
create policy "abonnements_push_moi_retirer" on public.abonnements_push for delete to authenticated using (user_id = (select auth.uid()));
revoke all on public.abonnements_push from anon;
grant select, insert, delete on public.abonnements_push to authenticated;
create index if not exists abonnements_push_user on public.abonnements_push (user_id);

-- Une commande ne déclenche qu'une seule alerte, même si la fonction est appelée plusieurs fois.
create table if not exists prive.commandes_alertees (commande_id uuid primary key, le timestamptz not null default now());
alter table prive.commandes_alertees enable row level security;
revoke all on prive.commandes_alertees from public, anon, authenticated;
create or replace function public.svc_marquer_alerte(p_commande uuid)
returns boolean language plpgsql security definer set search_path = prive, public as $$
begin
  insert into prive.commandes_alertees (commande_id) values (p_commande) on conflict do nothing;
  return found;
end $$;

-- Clés VAPID (créées par la fonction serveur au premier appel, jamais montrées hors serveur).
create or replace function public.svc_lire_secret(p_nom text)
returns text language sql stable security definer set search_path = prive, public as $$
  select valeur from prive.secrets where nom = p_nom and p_nom like 'vapid%'
$$;
create or replace function public.svc_poser_secret(p_nom text, p_valeur text)
returns text language sql security definer set search_path = prive, public as $$
  insert into prive.secrets (nom, valeur) select p_nom, p_valeur where p_nom like 'vapid%'
  on conflict (nom) do nothing;
  select valeur from prive.secrets where nom = p_nom and p_nom like 'vapid%';
$$;
revoke all on function public.svc_marquer_alerte(uuid) from public, anon, authenticated;
revoke all on function public.svc_lire_secret(text) from public, anon, authenticated;
revoke all on function public.svc_poser_secret(text, text) from public, anon, authenticated;
grant execute on function public.svc_marquer_alerte(uuid) to service_role;
grant execute on function public.svc_lire_secret(text) to service_role;
grant execute on function public.svc_poser_secret(text, text) to service_role;
