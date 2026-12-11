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

// Cuisines toutes prêtes : tailles de murs courantes dans les appartements et villas (estimations, à mesurer chez le client).
// Remplissage automatique des murs : le menuisier n'a qu'à changer la longueur des murs.
const baseCuisine = { auto: 1, hautsAuto: 1, cuisson: "cuisiniere60", hotte: 1, frigo: "frigo", frigoArmoire: "non", evier: 1000, position: "milieu" };
const C = (id, nom, o) => ({ id: "sn-" + id, nom, famille: "Cuisines", recette: "cuisine", dims: [60, 82, 46], o: { ...baseCuisine, ...o } });

export const CUISINES_SENEGAL = [
  C("cuisine-i-240", "Petite cuisine en I (2,40 m)", { forme: "I", mur1: 240, evier: 800 }),
  C("cuisine-i-300", "Cuisine en I (3 m)", { forme: "I", mur1: 300 }),
  C("cuisine-l-300", "Cuisine en L (3 m × 2,40 m)", { forme: "L", mur1: 300, mur2: 240, retour: "gauche" }),
  C("cuisine-l-americain", "Grande cuisine en L, frigo américain", { forme: "L", mur1: 350, mur2: 280, retour: "gauche", cuisson: "cuisiniere90", frigo: "americain", evier: 1200 }),
  C("cuisine-u", "Cuisine en U (3 m)", { forme: "U", mur1: 300, mur2: 240, mur3: 240 })
];
