-- MenuiPro — sécurité de la connexion (11 décembre 2026)
--  1. Code PIN : 5 erreurs → numéro bloqué 15 minutes. Le mot de passe stocké n'est plus le PIN
--     mais une empreinte HMAC (clé aléatoire tirée ici, gardée dans prive.secrets, jamais montrée),
--     donc on ne peut plus essayer les PIN directement contre Supabase : il faut passer par « compte-qr ».
--  2. Carte QR : valable 12 mois ; une carte refaite par quelqu'un d'autre (quincaillerie, admin)
--     déconnecte tous les téléphones du compte (téléphone perdu).
--  3. Code d'invitation : 30 codes faux par heure et par adresse IP, ensuite plus de réponse.

-- ---------- 1. Code PIN ----------
create table if not exists prive.essais_pin (
  telephone    text primary key,
  echecs       int not null default 0,
  bloque_jusqu timestamptz,
  maj          timestamptz not null default now()
);
alter table prive.essais_pin enable row level security;
revoke all on prive.essais_pin from public, anon, authenticated;

create table if not exists prive.secrets (nom text primary key, valeur text not null);
alter table prive.secrets enable row level security;
revoke all on prive.secrets from public, anon, authenticated;
insert into prive.secrets (nom, valeur) values ('pin', encode(extensions.gen_random_bytes(32), 'hex')) on conflict do nothing;

-- Mot de passe Supabase d'un PIN : « p1_ » + HMAC-SHA256(numéro:PIN). Réservé au serveur.
create or replace function public.svc_mdp_pin(p_tel text, p_pin text)
returns text language sql stable security definer set search_path = prive, public, extensions as $$
  select 'p1_' || encode(extensions.hmac(p_tel || ':' || p_pin, (select valeur from prive.secrets where nom = 'pin'), 'sha256'), 'hex')
$$;

-- Vérifie un PIN (nouveau format, ou PIN brut des anciens comptes, migrés à la connexion).
-- Réponse : {user_id, migrer} ou {erreur:'pin_faux', restants} ou {erreur:'pin_bloque', minutes}.
create or replace function public.svc_verifier_pin(p_tel text, p_pin text)
returns json language plpgsql security definer set search_path = prive, public, extensions as $$
declare e prive.essais_pin; v_id uuid; v_hash text; v_ok_mdp boolean := false; v_ok_pin boolean := false;
  p_mdp text := public.svc_mdp_pin(p_tel, p_pin);
begin
  if random() < 0.02 then
    delete from prive.essais_pin where maj < now() - interval '1 day' and (bloque_jusqu is null or bloque_jusqu < now());
  end if;
  insert into prive.essais_pin (telephone) values (p_tel) on conflict do nothing;
  select * into e from prive.essais_pin where telephone = p_tel for update;
  if e.bloque_jusqu > now() then
    return json_build_object('erreur', 'pin_bloque', 'minutes', greatest(1, ceil(extract(epoch from e.bloque_jusqu - now()) / 60)::int));
  end if;
  select id, encrypted_password into v_id, v_hash from auth.users where email = p_tel || '@menuipro.app';
  if v_id is not null and coalesce(v_hash, '') <> '' then
    v_ok_mdp := v_hash = extensions.crypt(p_mdp, v_hash);
    if not v_ok_mdp then v_ok_pin := v_hash = extensions.crypt(p_pin, v_hash); end if;
    if v_ok_mdp or v_ok_pin then
      delete from prive.essais_pin where telephone = p_tel;
      return json_build_object('user_id', v_id, 'migrer', v_ok_pin);
    end if;
  end if;
  -- Échec (numéro inconnu compris : même réponse, on ne révèle pas qui a un compte).
  update prive.essais_pin
     set echecs = case when maj < now() - interval '1 hour' then 1 else echecs + 1 end, maj = now()
   where telephone = p_tel returning * into e;
  if e.echecs >= 5 then
    update prive.essais_pin set echecs = 0, bloque_jusqu = now() + interval '15 minutes' where telephone = p_tel;
    return json_build_object('erreur', 'pin_bloque', 'minutes', 15);
  end if;
  return json_build_object('erreur', 'pin_faux', 'restants', 5 - e.echecs);
end $$;

-- Un nouveau PIN donné par l'admin ou le propriétaire débloque le numéro tout de suite.
create or replace function public.svc_debloquer_pin(p_tel text)
returns void language sql security definer set search_path = prive, public as $$
  delete from prive.essais_pin where telephone = p_tel
$$;

revoke all on function public.svc_mdp_pin(text, text) from public, anon, authenticated;
revoke all on function public.svc_verifier_pin(text, text) from public, anon, authenticated;
revoke all on function public.svc_debloquer_pin(text) from public, anon, authenticated;
grant execute on function public.svc_mdp_pin(text, text) to service_role;
grant execute on function public.svc_verifier_pin(text, text) to service_role;
grant execute on function public.svc_debloquer_pin(text) to service_role;

-- ---------- 2. Carte QR ----------
alter table prive.cartes add column if not exists expire_le timestamptz;
update prive.cartes set expire_le = now() + interval '12 months' where expire_le is null;
alter table prive.cartes alter column expire_le set default now() + interval '12 months';
alter table prive.cartes alter column expire_le set not null;

create or replace function public.svc_poser_carte(p_user uuid, p_empreinte text, p_par uuid default null)
returns void language plpgsql security definer set search_path = prive, public as $$
begin
  insert into prive.cartes (user_id, empreinte, cree_par, expire_le) values (p_user, p_empreinte, p_par, now() + interval '12 months')
  on conflict (user_id) do update set empreinte = excluded.empreinte, cree_le = now(), cree_par = excluded.cree_par,
    utilisee_le = null, expire_le = now() + interval '12 months';
  -- Carte refaite par quelqu'un d'autre : téléphone perdu ou volé, on ferme toutes les sessions du compte.
  if p_par is distinct from p_user then
    delete from auth.sessions where user_id = p_user;
  end if;
end $$;

create or replace function public.svc_lire_carte(p_empreinte text)
returns uuid language plpgsql security definer set search_path = prive, public as $$
declare v_id uuid; v_exp timestamptz;
begin
  select user_id, expire_le into v_id, v_exp from prive.cartes where empreinte = p_empreinte for update;
  if v_id is null then return null; end if;
  if v_exp < now() then raise exception 'carte_expiree'; end if;
  update prive.cartes set utilisee_le = now() where user_id = v_id;
  return v_id;
end $$;
revoke all on function public.svc_poser_carte(uuid, text, uuid) from public, anon, authenticated;
revoke all on function public.svc_lire_carte(text) from public, anon, authenticated;
grant execute on function public.svc_poser_carte(uuid, text, uuid) to service_role;
grant execute on function public.svc_lire_carte(text) to service_role;

-- Date de fin de sa propre carte (affichée dans « Ma carte »).
create or replace function public.ma_carte()
returns json language sql stable security definer set search_path = prive, public as $$
  select json_build_object('expire_le', expire_le, 'utilisee_le', utilisee_le) from prive.cartes where user_id = auth.uid()
$$;
revoke all on function public.ma_carte() from public, anon;
grant execute on function public.ma_carte() to authenticated;

-- ---------- 3. Code d'invitation ----------
create table if not exists prive.essais_invitation (
  ip    text not null,
  heure timestamptz not null,
  n     int not null default 0,
  primary key (ip, heure)
);
alter table prive.essais_invitation enable row level security;
revoke all on prive.essais_invitation from public, anon, authenticated;

create or replace function public.apercu_invitation(p_code text)
returns json language plpgsql volatile security definer set search_path = public, prive as $$
declare v_h json; v_ip text; v_heure timestamptz := date_trunc('hour', now()); v_n int; r json;
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    v_h := nullif(current_setting('request.headers', true), '')::json;
    v_ip := coalesce(nullif(v_h->>'cf-connecting-ip', ''), nullif(trim(split_part(coalesce(v_h->>'x-forwarded-for', ''), ',', 1)), ''), 'inconnue');
    select n into v_n from prive.essais_invitation where ip = v_ip and heure = v_heure;
    if coalesce(v_n, 0) >= 30 then return null; end if;
  end if;
  select json_build_object('nom', q.nom, 'commune', q.commune, 'actif', q.actif) into r
    from public.quincailleries q
   where q.code = upper(trim(p_code)) and char_length(trim(p_code)) = 6;
  if r is null and v_ip is not null then
    insert into prive.essais_invitation (ip, heure, n) values (v_ip, v_heure, 1)
    on conflict (ip, heure) do update set n = prive.essais_invitation.n + 1;
    if random() < 0.02 then delete from prive.essais_invitation where heure < now() - interval '1 day'; end if;
  end if;
  return r;
end $$;
grant execute on function public.apercu_invitation(text) to anon, authenticated, service_role;
