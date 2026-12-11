// MenuiPro — modèles d'armoires courants au Sénégal (annonces « armoire 2, 3, 4, 6 battants », avec miroir, coulissante…).
// Ce sont des réglages tout prêts de l'armoire du catalogue (« armoire-2 ») : cotes de départ habituelles,
// que le menuisier ajuste à la demande du client. Aucune photo : la 3D se fait avec les vraies pièces.
const base = { type: "battantes", etageres: 4, penderie: 1, tiroirs: 0, miroir: 0 };
const A = (id, nom, dims, o) => ({ id: "sn-" + id, nom, famille: "Armoires de chambre", recette: "armoire-2", dims, o: { ...base, ...o } });

export const MODELES_SENEGAL = [
  A("armoire-2b-miroir", "Armoire 2 battants avec miroir", [100, 200, 58], { portes: 2, miroir: 1 }),
  A("armoire-3b", "Armoire 3 battants", [140, 210, 58], { portes: 3 }),
  A("armoire-3b-miroir", "Armoire 3 battants avec miroir", [140, 210, 58], { portes: 3, miroir: 1 }),
  A("armoire-4b", "Armoire 4 battants avec tiroirs", [180, 210, 58], { portes: 4, tiroirs: 2 }),
  A("armoire-5b", "Armoire 5 battants avec miroir", [225, 215, 60], { portes: 5, miroir: 1 }),
  A("armoire-6b", "Armoire 6 battants", [270, 220, 60], { portes: 6, tiroirs: 2 }),
  A("armoire-2c", "Armoire 2 portes coulissantes", [160, 210, 62], { type: "coulissantes", portesCoul: 2 }),
  A("armoire-6b-coul", "Armoire 6 battants coulissante (3 portes)", [270, 220, 62], { type: "coulissantes", portesCoul: 3, miroir: 1 })
];
