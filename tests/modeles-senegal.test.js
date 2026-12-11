import { describe, it, expect } from "vitest";
import { RECIPES, buildRecipe, pack } from "../src/engine/index.js";
import { MODELES_SENEGAL, CUISINES_SENEGAL } from "../src/modeles-senegal.js";
import { MODELES_KILIFEU } from "../src/kilifeu.js";

const R = id => RECIPES.find(r => r.id === id);

describe("Armoires courantes au Sénégal", () => {
  it("des 2 aux 6 battants, avec et sans miroir, et des coulissantes ; ids uniques", () => {
    const tous = [...MODELES_KILIFEU, ...MODELES_SENEGAL, ...CUISINES_SENEGAL];
    expect(new Set(tous.map(m => m.id)).size).toBe(tous.length);
    const portes = MODELES_SENEGAL.filter(m => m.o.type === "battantes").map(m => m.o.portes);
    [2, 3, 4, 5, 6].forEach(n => expect(portes).toContain(n));
    expect(MODELES_SENEGAL.some(m => m.o.type === "coulissantes")).toBe(true);
    expect(MODELES_SENEGAL.some(m => m.o.miroir)).toBe(true);
  });
  it("chaque modèle a des options valides et se construit sans pièce plus grande qu'une feuille", () => {
    for (const m of [...MODELES_SENEGAL, ...CUISINES_SENEGAL]) {
      const r = R(m.recette), o = {};
      r.opts.forEach(x => (o[x.k] = x.def));
      for (const [k, v] of Object.entries(m.o)) {
        const opt = r.opts.find(x => x.k === k);
        expect(opt, m.nom + " option " + k).toBeTruthy();
        if (opt.choice) expect(opt.options.map(x => x[0])).toContain(v);
        else { expect(v).toBeGreaterThanOrEqual(opt.min); expect(v).toBeLessThanOrEqual(opt.max); }
      }
      const c = buildRecipe(r.id, { L: m.dims[0] * 10, H: m.dims[1] * 10, P: m.dims[2] * 10, ep: 18 }, { ...o, ...m.o });
      const items = c.parts.filter(p => p.mat === "caisson" && p.cut).flatMap(p => Array.from({ length: p.qty }, () => ({ l: p.cut[0], w: p.cut[1], name: p.name })));
      expect(pack(items, 4, true).over, m.nom).toEqual([]);
    }
  });
});

describe("Cuisines toutes prêtes", () => {
  it("en I, en L et en U, et les murs sont remplis sans dépasser", () => {
    expect(new Set(CUISINES_SENEGAL.map(m => m.o.forme))).toEqual(new Set(["I", "L", "U"]));
    const r = R("cuisine"), o = {};
    r.opts.forEach(x => (o[x.k] = x.def));
    for (const m of CUISINES_SENEGAL) {
      const c = buildRecipe("cuisine", { L: 600, H: 820, P: 460, ep: 18 }, { ...o, ...m.o });
      expect(r.resume(c), m.nom).not.toMatch(/⚠️/);
    }
  });
  it("les réglages avancés de la cuisine sont rangés sous « Plus de choix »", () => {
    const plus = R("cuisine").opts.filter(x => x.plus).map(x => x.k);
    ["largeurHaut", "hauteurHaut", "profHaut", "micro", "lv"].forEach(k => expect(plus).toContain(k));
    // Les options qui portent un petit titre de groupe restent visibles.
    expect(R("cuisine").opts.filter(x => x.titre && x.plus)).toEqual([]);
  });
});

describe("Salon et chambre complète : moins de choix au départ", () => {
  it("pieds et vue 3D rangés sous « Plus de choix » ; le tissu reste visible", () => {
    for (const id of ["canape-tissu", "fauteuil-tissu", "banquette-tissu", "salon-complet"]) {
      const opts = R(id).opts;
      expect(opts.find(x => x.k === "pieds").plus, id).toBe(true);
      expect(opts.find(x => x.k === "vue").plus, id).toBe(true);
      expect(opts.find(x => x.k === "tissu").plus, id).toBeFalsy();
    }
  });
  it("chambre complète : les tailles et tiroirs détaillés sont rangés, pas les titres", () => {
    const opts = R("chambre").opts;
    expect(opts.filter(x => x.plus).map(x => x.k)).toEqual(["tiroirsChevet", "largeurChevet", "largeurArmoire", "hauteurArmoire", "tiroirsArmoire"]);
    expect(opts.filter(x => x.titre && x.plus)).toEqual([]);
  });
});
