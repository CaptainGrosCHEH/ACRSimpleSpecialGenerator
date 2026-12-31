"use strict";
// Mode simple (pack français) : on pose les points de passage sur la carte, l'appli enchaîne tout le reste avec ses
// propres étapes : enregistrer, récupérer, placer les décors, générer, installer. Le mode avancé reste l'appli d'origine.
const rapide = {
  on: true, // mode simple affiché
  vue: "accueil", // accueil, trace, travail, manque, fini
  nouveau: true, // l'accueil montre le formulaire d'un nouveau rallye
  nom: "",
  id: null, // la spéciale en cours (stage_id)
  options: { arbres: true, bords: true, rallye: true, installer: true, inverse: false, courte: false, revetement: "auto", reel: true, region: "auto", lignes: "auto", qualite: "normal", sol: "auto" },
  etapes: [],
  detail: "",
  erreur: "",
  notes: [],
  infos: [], // ce qui a été ajouté, dit à la fin
  manque: [],
  stop: false,
  occupe: false, // l'enchaînement tourne
  coupure: null, // une route coupée, à l'utilisateur de choisir
  installe: false,
};
const RAPIDE_BORDS = ["ditch", "wall", "rockface", "guardrail", "parapet"];
const RAPIDE_ETAPES = {
  tracer: "Enregistrer le tracé",
  modifier: "Enregistrer les modifications",
  recuperer: "Télécharger relief, routes et photos",
  decors: "Placer arbres, glissières et spectateurs",
  generer: "Générer la route et les notes du copilote",
  installer: "Installer dans le jeu",
};
// les étapes techniques de l'appli, en clair (celles qui n'y sont pas gardent leur nom)
const RAPIDE_TECHNIQUE = {
  terrain: "relief LiDAR", roads: "routes", route: "itinéraire", reach: "zone à couvrir", side_candidates: "routes adjacentes",
  canopy: "hauteur des arbres", junctions: "intersections", corridor: "relief autour de la route", pointcloud: "nuage de points (souvent le plus long)",
  surface: "surface de la route", vista: "paysage lointain", imagery: "photos aériennes", landuse: "champs et forêts",
  ground_classes: "nature du sol", centreline: "mesure de la route", scenery: "arbres et bâtiments", stage_ir: "spéciale finale",
  replay_cameras: "caméras du replay",
};

class RapideArret extends Error {}
const rapideAttendre = (ms) => new Promise((r) => setTimeout(r, ms));
const rapideSpeciale = () => state.outlines.find((o) => o.stage_id === rapide.id);

// ---------- l'enchaînement ----------
// une récupération ou une génération de l'appli, attendue jusqu'à sa fin
async function rapideTravail(lancer) {
  const avant = build.job;
  let fini;
  const fin = new Promise((r) => (fini = r));
  build.whenDone = fini;
  await lancer();
  if (!build.job || build.job === avant) {
    build.whenDone = null;
    throw new Error("L'étape n'a pas pu démarrer. Le journal (en haut à droite) en donne la raison.");
  }
  const suivi = setInterval(() => {
    const j = build.job;
    if (!j || !j.running) return;
    const nom = RAPIDE_TECHNIQUE[j.step] || j.step || "préparation";
    rapide.detail = nom + (j.progress ? ` · ${j.progress[0]}/${j.progress[1]}` : "");
    rapideDetail();
  }, 500);
  const j = await fin;
  clearInterval(suivi);
  rapide.detail = "";
  if (j.state === "cancelled" || rapide.stop) throw new RapideArret();
  const erreurs = Object.values(j.errors || {});
  if (j.state !== "done" || erreurs.length) throw new Error(erreurs.join(" ; ") || "L'étape a échoué.");
}
// un travail de l'installation (installer, préparer le jeu, ouvrir le jeu)
async function rapideInstall(...appel) {
  const avant = inst.job;
  await startInstallJob(...appel);
  if (!inst.job || inst.job === avant) throw new Error($("inst-error").textContent || "L'installation n'a pas pu démarrer.");
  while (inst.timer) {
    if (inst.job && inst.job.running) {
      const j = inst.job;
      const faits = j.steps.filter((s) => s.status === "done").length;
      rapide.detail = `étape ${Math.min(faits + 1, j.steps.length)}/${j.steps.length}`;
      rapideDetail();
    }
    await rapideAttendre(400);
  }
  rapide.detail = "";
  const j = inst.job;
  if (j.state === "cancelled") throw new RapideArret();
  if (j.state !== "done") throw new Error(failReasons(j) || "L'installation a échoué.");
}
async function rapideEnregistrer() {
  let r = await api("save");
  if (r.confirm_move) r = await api("save", false, true);
  if (r.confirm_overwrite) throw new Error(`${r.confirm_overwrite} existe déjà : enregistrez depuis le mode avancé.`);
  await afterSave(r, "Enregistré");
  if (!rapideSpeciale()) throw new Error("La spéciale enregistrée est introuvable dans le projet.");
}

// ---------- revêtement et variantes ----------
const RAPIDE_REVETEMENTS = [
  ["auto", "Comme en vrai (OpenStreetMap)"],
  ["TarmacSmooth", "Tout en asphalte (de la région)"],
  ["TarmacSmooth montecarlo", "Asphalte usé, fissuré (Monte-Carlo)"],
  ["TarmacSmooth alsace", "Asphalte clair et lisse (Alsace)"],
  ["TarmacSmooth alsace_dark", "Asphalte sombre, récent (Alsace)"],
  ["TarmacSmooth greece", "Asphalte vieilli, taché de terre (Grèce)"],
  ["GravelHard", "Tout en gravier ferme, sombre (Galles)"],
  ["GravelFine", "Tout en gravier meuble, clair (Grèce)"],
  ["GravelFine elatia", "Tout en gravier clair et sec (Grèce, Elatia)"],
  ["GravelHard dirt", "Tout en terre claire"],
  ["GravelHard dirt_stony", "Tout en terre caillouteuse"],
  ["GravelHard dirt_dark", "Tout en terre brune de forêt"],
  ["GravelHard dirt_red", "Tout en terre rouge"],
  ["SnowSweden", "Tout en neige"],
];
const RAPIDE_COURTE = "Version courte";
const rapideMot = (o, mot) => (o.in_folder ? mot : `${o.code} ${mot}`);
// le revêtement choisi, en un repère au début du tracé ; "garder" : les repères posés en mode avancé restent
async function rapideRevetement(o, choix) {
  if (choix === "garder" || choix === rapideLireRevetement(o)) return;
  const reste = o.marks.filter((m) => m.timing).map((m) => ({ name: m.surface ? rapideMot(o, m.timing) : m.name, lat: m.lat, lon: m.lon }));
  const [lon, lat] = o.trace[0];
  if (choix !== "auto") reste.push({ name: rapideMot(o, choix), lat, lon });
  await api("set_marks", o.label, reste);
}
function rapideLireRevetement(o) {
  const poses = o.marks.filter((m) => m.surface);
  if (!poses.length) return "auto";
  const connu = RAPIDE_REVETEMENTS.find(([v]) => poses.length === 1 && poses[0].name === rapideMot(o, v));
  return connu ? connu[0] : "garder";
}
const rapideEstInverse = (v) => v.reverse && !v.given.includes("start") && !v.given.includes("finish");
const rapideEstCourte = (v) => v.label === RAPIDE_COURTE;
// sens inverse et version courte : ajoutés ou retirés selon les cases ; les autres variantes ne bougent pas
async function rapideVariantes(o, refaire = false) { // refaire : le départ ou l'arrivée a bougé, la version courte aussi
  const vue = await api("variants", o.label);
  if (!vue.file) return;
  const veut = rapide.options;
  let liste = vue.variants.filter((v) => (rapideEstInverse(v) ? veut.inverse : rapideEstCourte(v) ? veut.courte && !refaire : true));
  const avant = new Set((refaire ? liste : vue.variants).map((v) => v.name));
  const envoi = liste.map(variants.raw);
  if (veut.inverse && !vue.full_turned) envoi.push({ reverse: true, splits: vue.full_turned_splits });
  if (veut.courte && !liste.some(rapideEstCourte)) {
    if (vue.full_m < 1000) rapide.notes.push("Version courte : non créée, la spéciale fait moins d'un kilomètre.");
    else {
      if (refaire || state.stage !== o) await selectStage(o, true); // variants.middle lit la spéciale choisie
      envoi.push({ ...variants.middle(), label: RAPIDE_COURTE });
    }
  }
  if (envoi.length === vue.variants.length && liste.length === vue.variants.length) return;
  const apres = await api("set_variants", o.label, envoi.slice(0, vue.most));
  const ratees = apres.variants.filter((v) => !avant.has(v.name) && v.error);
  if (ratees.length) {
    ratees.forEach((v) => rapide.notes.push(`${v.title || v.label} : non créée (${v.error})`));
    await api("set_variants", o.label, apres.variants.filter((v) => !ratees.includes(v)).map(variants.raw));
  }
  // chaque nouvelle variante a ses propres panneaux et véhicules, tournés vers ses pilotes
  if (veut.rallye) {
    const r = await api("rally_view", o.label);
    const types = (r.drive_groups || []).filter((g) => g !== "chicane").flatMap((g) => r.groups[g] || []);
    for (const v of apres.variants)
      if (!avant.has(v.name) && !ratees.includes(v) && types.length)
        await api("place_rally", o.label, types, null, v.name).catch((e) => rapide.notes.push(`Panneaux de « ${v.title || v.name} » : non placés (${e.message})`));
  }
}

// le départ ou l'arrivée a bougé : leurs panneaux, les points radio et l'ambulance suivent ; le reste ne bouge pas
async function chronoPanneaux(o) {
  const r = await api("rally_view", o.label);
  if (!r.objects.some((x) => ["start", "finish", "stop"].includes(x.kind))) return; // pas de panneaux ici
  const types = ["signs", "points", "vehicles"].flatMap((g) => r.groups[g] || []);
  const miens = r.objects.filter((x) => types.includes(x.kind) && rallyeAMoi(x)); // posés à la main : ils restent
  for (const v of [{ name: null }, ...r.drives.filter((d) => d.reverse)])
    await api("place_rally", o.label, types, null, v.name).catch((e) => rapide.notes.push(`Panneaux de départ et d'arrivée : à vérifier (${e.message})`));
  if (!miens.length) return;
  const n = (await api("rally_view", o.label)).objects;
  await api("set_rally", o.label, { objects: [...n.filter((x) => !(types.includes(x.kind) && rallyeAMoi(x))), ...miens] });
}

// Une étape qui télécharge ne lâche pas : OpenStreetMap saturé, ou la connexion coupée (partage de connexion d'un téléphone),
// on y revient tout seul. L'appli garde ce qui est déjà téléchargé.
const RAPIDE_ESSAIS = 10;
let RAPIDE_REPRISE = 120000; // ms avant de redemander à OpenStreetMap
const RAPIDE_COUPURES = 60;
let RAPIDE_COUPURE = 30000; // ms avant de réessayer après une coupure
const RAPIDE_RESEAU = /ConnectionError|ConnectTimeout|ReadTimeout|Max retries|NameResolution|getaddrinfo|RemoteDisconnected|Connection (aborted|reset|refused|broken)|IncompleteRead|ChunkedEncoding|timed out|SSLEOF|WinError 100\d\d|WinError 11001|network is unreachable/i;
async function rapideTenace(lancer) {
  let osm = 0, coupures = 0;
  for (;;) {
    try {
      return await rapideTravail(lancer);
    } catch (e) {
      const sature = /overpass/i.test(e.message) && navigator.onLine && !/NameResolution|getaddrinfo|unreachable|WinError 1/i.test(e.message), coupe = !sature && (RAPIDE_RESEAU.test(e.message) || !navigator.onLine);
      if (e instanceof RapideArret || !(sature || coupe) || (sature ? ++osm >= RAPIDE_ESSAIS : ++coupures > RAPIDE_COUPURES)) throw e;
      const fin = Date.now() + (sature ? RAPIDE_REPRISE : RAPIDE_COUPURE);
      while (Date.now() < fin && !rapide.stop) {
        const reste = Math.ceil((fin - Date.now()) / 1000);
        rapide.detail = sature
          ? `OpenStreetMap est saturé. Nouvel essai (${osm + 1}/${RAPIDE_ESSAIS}) dans ${reste} s. Vous pouvez laisser tourner.`
          : `Connexion coupée. Ce qui est déjà téléchargé est gardé. Reprise automatique dans ${reste} s.`;
        rapideDetail();
        await rapideAttendre(500);
      }
      rapide.detail = "";
      if (rapide.stop) throw new RapideArret();
    }
  }
}
// ---------- une route coupée ----------
// L'appli retrouve le tracé dans OpenStreetMap, un repère tous les 200 m, pour en tirer noms et revêtements. Un chemin que
// l'IGN connaît mais pas OpenStreetMap, ou un repère tombé sur un bout de chemin isolé, et elle refuse tout. On cherche une
// retouche qui passe, chacune vérifiée par l'appli avant de servir ; un vrai détour, lui, se demande.
const COUPURE = /trace anchors (\d+) and \d+ do not connect/;
const COUPURE_PAS = 200;
const COUPURE_PRES = 25; // m : jusque-là, c'est la même route, dessinée autrement
class RapideCoupure extends Error {}
function coupureMesure(trace) {
  const m = [0];
  for (let i = 1; i < trace.length; i++) m.push(m[i - 1] + ignLoin(trace[i - 1], trace[i]));
  const long = m.at(-1);
  const en = (d) => {
    if (d <= 0) return trace[0];
    if (d >= long) return trace.at(-1);
    const i = m.findIndex((x) => x >= d), u = (d - m[i - 1]) / (m[i] - m[i - 1] || 1);
    return [0, 1].map((k) => trace[i - 1][k] + u * (trace[i][k] - trace[i - 1][k]));
  };
  return { m, long, en, part: (a, b) => [en(a), ...trace.filter((_, i) => m[i] > a + 0.5 && m[i] < b - 0.5), en(b)] };
}
// le plus grand écart d'un tracé à l'autre, dans les deux sens
function coupureEcart(a, b) {
  const k = Math.cos((a[0][1] * Math.PI) / 180), xy = (l) => l.map((p) => [p[0] * k * 111195, p[1] * 111195]);
  const loin = (de, vers) => Math.max(...de.map((p) => {
    let min = Infinity;
    for (let i = 1; i < vers.length; i++) {
      const [x, y] = vers[i - 1], dx = vers[i][0] - x, dy = vers[i][1] - y, u = Math.max(0, Math.min(1, ((p[0] - x) * dx + (p[1] - y) * dy) / (dx * dx + dy * dy || 1)));
      min = Math.min(min, Math.hypot(p[0] - x - u * dx, p[1] - y - u * dy));
    }
    return min;
  }));
  const A = xy(a), B = xy(b);
  return Math.max(loin(A, B), loin(B, A));
}
// le tracé passe-t-il ? 0 : oui ; sinon le numéro du repère où il coince
async function coupureEssayer(o, trace) {
  await api("set_line", o.label, trace);
  try {
    const r = await api("preview", o.label, state.opts);
    return (r.errors || []).length ? -1 : 0;
  } catch (e) {
    const n = COUPURE.exec(e.message);
    return n ? +n[1] : -1;
  }
}
async function coupureReparer(o, message) {
  const origine = o.trace.map((p) => [p[0], p[1]]);
  let trace = origine, n = +COUPURE.exec(message)[1], proposition = null;
  const faits = [];
  const chrono = (o.marks || []).some((x) => x.timing);
  rapide.detail = "une route est coupée dans OpenStreetMap : recherche d'une solution…";
  rapideDetail();
  try {
    for (let tour = 0; n > 0 && tour < 6; tour++) {
      const l = coupureMesure(trace), a = (n - 1) * COUPURE_PAS, b = Math.min(l.long, n * COUPURE_PAS);
      const avance = (x) => x === 0 || x > n; // plus loin qu'avant : ce point-là est réglé
      let suite = null, detour = null;
      for (const w of [60, 200, 500, 1000]) { // le même passage, par les routes d'OpenStreetMap
        if (rapide.stop) throw new RapideArret();
        const de = Math.max(0, a - w), vers = Math.min(l.long, b + w), vieux = l.part(de, vers);
        const r = await ignApi("draw_leg", vieux[0], vieux.at(-1), true).catch(() => null);
        if (!r || !r.on_roads || r.coords.length < 2 || ignLoin(r.coords[0], vieux[0]) > 30 || ignLoin(r.coords.at(-1), vieux.at(-1)) > 30) continue;
        const plus = coupureMesure(r.coords).long - (vers - de), ecart = coupureEcart(vieux, r.coords);
        if (plus > 5000) continue;
        const neuf = [...(de > 15 ? l.part(0, de - 15) : []), ...r.coords, ...(l.long - vers > 15 ? l.part(vers + 15, l.long) : [])];
        const x = await coupureEssayer(o, neuf);
        if (!avance(x)) continue;
        if (ecart <= COUPURE_PRES) {
          suite = { trace: neuf, n: x };
          break;
        }
        if (!detour && x === 0) detour = { trace: neuf, plus, de, vers, ecart };
      }
      if (!suite && !chrono && l.long > 1500)
        for (const coupe of [40, 80, 120, 160]) { // les repères se décalent d'autant
          if (rapide.stop) throw new RapideArret();
          const neuf = l.part(coupe, l.long), x = await coupureEssayer(o, neuf);
          if (x === 0 || x > n + 1) {
            suite = { trace: neuf, n: x, note: `Le départ est avancé de ${coupe} m, pour éviter un bout de chemin isolé dans OpenStreetMap.` };
            break;
          }
        }
      if (!suite) {
        proposition = { n, a, b, detour, avant: null, apres: null, zone: l.part(a, b) };
        // s'arrêter avant, ou partir après : ce qui reste doit passer aussi, et valoir le coup
        for (const [cle, t] of [["avant", a > 1100 ? l.part(0, a - 60) : null], ["apres", l.long - b > 1100 ? l.part(b + 60, l.long) : null]])
          if (t && !chrono && (await coupureEssayer(o, t)) === 0) proposition[cle] = { trace: t, long: coupureMesure(t).long };
        break;
      }
      ({ trace, n } = suite);
      if (suite.note) faits.push(suite.note);
    }
  } finally {
    rapide.detail = "";
    if (n !== 0) await api("set_line", o.label, origine);
  }
  if (n === 0) return coupureGarder(o, trace, faits);
  rapide.coupure = proposition || { a: 0, b: 0, zone: null };
  throw new RapideCoupure(proposition ? `Vers ${(proposition.a / 1000).toFixed(1).replace(".", ",")} km du départ, la route est coupée : OpenStreetMap n'y connaît pas de chemin entre les deux côtés.` : "Le tracé suit des routes qu'OpenStreetMap ne relie pas entre elles.");
}
async function coupureGarder(o, trace, notes = []) {
  await api("set_line", o.label, trace);
  if (!o.exists) await api("refill_side_roads", o.label).catch(() => {}); // les essais ont pu laisser les routes d'à côté d'un autre tracé
  Object.assign(o, await api("outline", o.label));
  updateSave();
  await rapideEnregistrer();
  rapide.notes.push(...notes);
  drawOverview();
}
const coupureCalque = L.layerGroup().addTo(map);
function coupureMontrer() {
  coupureCalque.clearLayers();
  const c = rapide.coupure;
  if (!c || !c.zone) return;
  const trait = L.polyline(c.zone.map(ll), { color: "#e53935", weight: 11, opacity: 0.75, interactive: false }).addTo(coupureCalque);
  let vue = trait.getBounds();
  if (c.detour) {
    const d = L.polyline(coupureMesure(c.detour.trace).part(c.detour.de - 15, c.detour.vers + c.detour.plus + 15).map(ll), { color: "#1e88e5", weight: 6, opacity: 0.9, dashArray: "10 8", interactive: false }).addTo(coupureCalque);
    vue = vue.extend(d.getBounds());
  }
  map.fitBounds(vue.pad(0.6), { maxZoom: 17 });
}
const coupureOublier = () => {
  rapide.coupure = null;
  coupureCalque.clearLayers();
};
// un travail de l'appli ; si une route coupée l'arrête, elle est réparée et il reprend
async function rapideReparable(lancer) {
  for (let essai = 0; ; essai++) {
    try {
      return await rapideTenace(lancer);
    } catch (e) {
      if (essai > 1 || !COUPURE.test(e.message)) throw e;
      await coupureReparer(rapideSpeciale(), e.message);
    }
  }
}
function coupureVue() {
  const c = rapide.coupure, km1 = (m) => `${(m / 1000).toFixed(1).replace(".", ",")} km`;
  const choisir = (t, note) => rapideOser(async () => {
    const ratee = rapide.etapes.find((e) => e.etat === "echec");
    await coupureGarder(rapideSpeciale(), t.trace, [note]);
    coupureOublier();
    rapideLancer(ratee && ratee.cle);
  });
  const plus = c.detour && Math.round(c.detour.plus / 10) * 10;
  return [
    c.zone ? rtexte(`L'endroit est en rouge sur la carte.${c.detour ? " Le passage possible est en bleu." : ""} Choisissez :`) : null,
    c.detour ? rbouton(`Passer par la route bleue (${plus >= 0 ? "+" : "−"}${Math.abs(plus)} m)`, choisir(c.detour, "Un passage coupé a été contourné par une autre route."), { className: "primary rapide-gros" }) : null,
    c.avant ? rbouton(`S'arrêter juste avant (spéciale de ${km1(c.avant.long)})`, choisir(c.avant, "La spéciale s'arrête avant le passage coupé."), { className: "rapide-gros" }) : null,
    c.apres ? rbouton(`Partir juste après (spéciale de ${km1(c.apres.long)})`, choisir(c.apres, "La spéciale part après le passage coupé."), { className: "rapide-gros" }) : null,
    rtexte("Ou retracez la spéciale en posant un point sur une autre route à cet endroit.", "muted small"),
  ].filter(Boolean);
}
const RAPIDE_FAIRE = {
  async modifier() {
    const o = rapideSpeciale();
    await rapideRevetement(o, rapide.options.revetement);
    await rapideRegion(o);
    if (!(rapide.prolonge && rapide.prolonge.id === o.stage_id)) await routeRemettre(o).catch((e) => { if (e instanceof RapideArret) throw e; routeJournal(`pas vérifiée (${e.message})`); rapide.notes.push(`Place de la route : pas vérifiée (${e.message})`); });
    if (!(rapide.prolonge && rapide.prolonge.id === o.stage_id)) await routeSoigner(o).catch((e) => rapide.notes.push(`Tracé adouci : échec (${e.message})`));
    await solEcrire(o, rapide.options.sol);
    const decor = (await qualiteEcrire(o, rapide.options.qualite)) || rapide.decor === o.stage_id;
    await lignesEcrire(o, rapide.options.lignes);
    const bouge = rapide.chrono === o.stage_id, plus = rapide.prolonge && rapide.prolonge.id === o.stage_id ? rapide.prolonge : null;
    if (rapide.options.reel && !plus) await reelAjouter(o);
    if (decor && !bouge) { // les arbres se cherchent plus ou moins loin : c'est la récupération qui le fait
      await rapideEnregistrer();
      await RAPIDE_FAIRE.recuperer();
    }
    if (bouge) { // les panneaux se placent d'après la fiche de la spéciale, que l'appli n'écrit qu'en lançant une récupération
      await rapideEnregistrer();
      await RAPIDE_FAIRE.recuperer(); // rien à retélécharger si le tracé n'a pas changé
      if (plus) {
        await prolongeBords(rapideSpeciale(), plus).catch((e) => rapide.notes.push(`Fossés, murs et glissières de la partie ajoutée : échec (${e.message})`));
        rapide.prolonge = null;
        if (rapide.options.reel) await reelAjouter(rapideSpeciale());
      }
    }
    await maisonsPoser(rapideSpeciale()).catch((e) => rapide.notes.push(`Maisons : échec (${e.message})`));
    if (rapide.options.rallye) await voituresPoser(rapideSpeciale()).catch((e) => rapide.notes.push(`Voitures garées : échec (${e.message})`));
    await foretPoser(rapideSpeciale()).catch((e) => rapide.notes.push(`Essences des arbres : échec (${e.message})`));
    await solTalus(rapideSpeciale()).catch((e) => rapide.notes.push(`Talus : échec (${e.message})`));
    await paysagePoser(rapideSpeciale()).catch((e) => rapide.notes.push(`Paysage : échec (${e.message})`));
    if (decor || bouge) await arbresDenses(rapideSpeciale()).catch((e) => rapide.notes.push(`Arbres en plus : échec (${e.message})`));
    await rapideVariantes(rapideSpeciale(), bouge);
    if (bouge) await chronoPanneaux(rapideSpeciale());
    if (rapide.options.inverse) await bossesSuivre(rapideSpeciale());
    await rapideEnregistrer();
    rapide.chrono = rapide.decor = null;
  },
  async tracer() {
    const o = rapideSpeciale();
    await rapideRevetement(o, rapide.options.revetement);
    // avant la récupération : c'est elle qui cherche les arbres et les bâtiments
    await api("set_scenery", o.label, { enabled: rapide.options.arbres });
    await qualiteEcrire(o, rapide.options.qualite);
    await routeSoigner(o).catch((e) => rapide.notes.push(`Tracé adouci : échec (${e.message})`));
    await rapideEnregistrer();
  },
  recuperer: () => rapideReparable(() => startFetch([rapideSpeciale().label])),
  async decors() {
    const o = rapideSpeciale();
    // un décor qui ne se place pas n'empêche pas de rouler : c'est dit à la fin
    const essayer = async (quoi, faire) => {
      try {
        await faire();
      } catch (e) {
        rapide.notes.push(`${quoi} : échec (${e.message})`);
      }
    };
    await essayer("Fossés en terre", () => routeSoigner(o));
    if (rapide.options.bords) await essayer("Fossés, murs et glissières", () => api("roadside_generate", o.label, RAPIDE_BORDS));
    // avant les spectateurs : ils se tiennent à l'écart de ce qui borde la route
    if (rapide.options.reel) await essayer("Vrais murs, clôtures et haies", () => reelAjouter(o));
    await essayer("Style de la région", () => rapideRegion(o));
    await essayer("Maisons", () => maisonsPoser(o));
    await essayer("Essences des arbres", () => foretPoser(o));
    await essayer("Paysage", () => paysagePoser(o));
    await essayer("Sol", () => solEcrire(o, rapide.options.sol));
    await essayer("Lignes peintes", () => lignesEcrire(o, rapide.options.lignes));
    if (rapide.options.rallye)
      await essayer("Éléments du rallye", async () => {
        const v = await api("rally_view", o.label);
        const types = Object.values(v.groups).flat();
        await api("place_rally", o.label, types, { enabled: true });
      });
    if (rapide.options.rallye) await essayer("Voitures garées", () => voituresPoser(o));
    if (rapide.options.inverse || rapide.options.courte) await essayer("Variantes", () => rapideVariantes(o));
    await rapideEnregistrer();
  },
  generer: () => rapideReparable(() => startBuild([rapideSpeciale().label], null, false)),
  async installer() {
    await rapidePreparer();
    await rapideInstall("install", [rapideSpeciale().label]);
    await inst.refresh();
    rapide.installe = true;
    const s = installRow(rapideSpeciale());
    if (s && s.start_narrow_m != null) rapide.notes.push(narrowText(s));
  },
};

// ce que l'installation demande : ce que l'appli sait faire seule est fait, le reste est demandé
class RapideManque extends Error {}
async function rapidePreparer() {
  for (let tour = 0; tour < 6; tour++) {
    await inst.refresh();
    if (!inst.states) throw new Error("L'état du jeu n'a pas pu être lu.");
    const reqs = inst.states.requirements;
    const manque = reqs.filter((q) => !q.ok);
    if (!manque.length) return;
    const jeu = reqs.find((q) => q.key === "game");
    const travail = manque.find((q) => q.key === "work");
    if (travail && jeu && jeu.ok && !(await api("settings")).builder_work && /^[A-Za-z]:/.test(jeu.detail)) {
      await api("set_builder_work", `${jeu.detail.slice(0, 2)}\\ACRMG-builder`); // le disque du jeu, exigé par le builder
      continue;
    }
    const aFaire = manque.filter((q) => !q.fix);
    if (aFaire.length || !rapide.prepare) {
      rapide.manque = manque;
      throw new RapideManque();
    }
    const pret = manque.find((q) => !(q.after || []).some((k) => manque.some((m) => m.key === k)));
    if (!pret) throw new Error(`${reqTitle(manque[0])} : ${manque[0].detail}`);
    rapide.preparation = pret.fix === "mappings" ? "Lecture du jeu : il s'ouvre puis se ferme tout seul" : "Extraction des fichiers du jeu";
    rapideDessiner();
    await rapideInstall("install_fix", pret.fix);
    rapide.preparation = "";
  }
  throw new Error("La préparation du jeu n'aboutit pas : regardez 8 · Installer dans le mode avancé.");
}

async function rapideLancer(depuis = null, etapes = null) {
  if (rapide.occupe) return;
  coupureOublier();
  Object.assign(rapide, { occupe: true, stop: false, erreur: "", vue: "travail" });
  if (!depuis) {
    rapide.notes = [];
    rapide.infos = [];
    rapide.installe = false;
    rapide.etapes = [...(etapes || ["tracer", "recuperer", "decors", "generer"]), ...(rapide.options.installer ? ["installer"] : [])].map((cle) => ({ cle, etat: "" }));
  }
  const debut = depuis ? rapide.etapes.findIndex((e) => e.cle === depuis) : 0;
  rapide.etapes.forEach((e, i) => i >= debut && (e.etat = ""));
  let courante = null;
  try {
    for (const e of rapide.etapes.slice(debut)) {
      courante = e;
      if (rapide.stop) throw new RapideArret();
      e.etat = "cours";
      rapideDessiner();
      await RAPIDE_FAIRE[e.cle]();
      e.etat = "fait";
    }
    rapide.vue = "fini";
  } catch (err) {
    courante.etat = "";
    if (err instanceof RapideManque) rapide.vue = "manque";
    else {
      courante.etat = "echec";
      rapide.erreur = err instanceof RapideArret ? "Arrêté. Ce qui est déjà téléchargé est conservé." : err.message;
      if (err instanceof RapideCoupure) coupureMontrer();
      else if (!(err instanceof RapideArret)) reportError(err.message);
    }
  } finally {
    rapide.occupe = false;
    rapide.preparation = "";
    rapide.detail = "";
    rapideDessiner();
  }
}
function rapideArreter() {
  rapide.stop = true;
  if (build.job && build.job.running) window.pywebview.api.build_cancel();
  if (inst.job && inst.job.running) window.pywebview.api.install_cancel();
  rapideDessiner();
}

// ---------- le tracé ----------
async function rapideCommencer(nom, pays) {
  if (!(await leaveOk())) return; // un projet ouvert avec des modifications : enregistrées ou abandonnées d'abord
  const r = await api("new_project", nom, pays);
  await openFile(r);
  await rapideTracer(nom);
}
async function rapideTracer(nom) {
  if (state.stepNo !== STEP.route) setStep(STEP.route);
  rapide.nom = nom;
  Object.assign(rapide.options, { inverse: false, courte: false, revetement: "auto", reel: true, region: "auto", lignes: "auto", sol: "auto", qualite: rapide.options.qualite === "garder" ? "normal" : rapide.options.qualite });
  rapide.vue = "trace";
  drawing.start(nextStageName().trim());
  drawing.place = nom;
  rapideDessiner();
}
async function rapideTerminer() {
  if (!drawing.on || drawing.pts.length + drawing.queue.length < 2) return;
  if (drawing.busy || drawing.queue.length) {
    rapide.detail = "un instant, le tracé finit de suivre les routes…";
    rapideDetail();
    while (drawing.on && (drawing.busy || drawing.queue.length)) await rapideAttendre(150);
    rapide.detail = "";
    if (!drawing.on || rapide.vue !== "trace") return;
  }
  const nom = drawing.name;
  await rapideFinirTrace.call(drawing);
  const o = state.outlines.find((x) => shown(x) === nom || x.label === nom);
  if (!o) return rapideDessiner(); // l'erreur est déjà affichée en bas
  rapide.id = o.stage_id;
  rapideLancer();
}
const rapideFinirTrace = drawing.finish;
// Entrée et double-clic terminent aussi le tracé : en mode simple, ils lancent la suite
drawing.finish = function () {
  return rapide.on && rapide.vue === "trace" ? rapideTerminer() : rapideFinirTrace.call(this);
};
const rapideAnnulerTrace = drawing.cancel;
drawing.cancel = function () {
  rapideAnnulerTrace.call(this);
  if (!this.on && rapide.vue === "trace") {
    rapide.vue = "accueil";
    rapideDessiner();
  }
};
// ---------- le secours de l'IGN ----------
// L'appli demande les routes à OpenStreetMap (Overpass), souvent saturé. En France, quand il tarde ou échoue, le tracé
// suit les routes de l'IGN (BD TOPO, calcul d'itinéraire de la Géoplateforme). Un tracé commencé avec l'un le reste :
// leurs routes diffèrent de quelques mètres.
const IGN_ROUTE = "https://data.geopf.fr/navigation/itineraire";
const IGN_ATTENTE = 8000; // ms laissées à OpenStreetMap
const IGN_PAUSE = 300000; // ms sans lui redemander après un échec
const ign = { attente: null, pause: 0, trace: false };
const ignLoin = (a, b) => map.distance(ll(a), ll(b));
async function ignItineraire(a, b, profil) {
  const q = new URLSearchParams({ resource: "bdtopo-osrm", start: a.join(","), end: b.join(","), profile: profil, optimization: "shortest", geometryFormat: "geojson", getSteps: "false" });
  for (let essai = 0; ; essai++) {
    const r = await fetch(`${IGN_ROUTE}?${q}`, { signal: AbortSignal.timeout(15000) });
    if (r.status === 429 && essai < 2) {
      await rapideAttendre(1200); // 5 demandes par seconde au plus
      continue;
    }
    if (r.status === 400 || r.status === 404) return null; // pas de chemin
    if (!r.ok) throw new Error(`IGN : ${r.status}`);
    const j = await r.json(), coords = j.geometry && j.geometry.coordinates;
    if (!coords || coords.length < 2) return null;
    // hors de France, il répond quand même : par sa route la plus proche, même à des centaines de km
    return { coords, m: j.distance, bouts: Math.max(ignLoin(a, coords[0]), ignLoin(b, coords.at(-1))), debut: ignLoin(a, coords[0]) };
  }
}
async function ignTroncon(a, b) {
  const droit = { coords: [a, b], on_roads: false };
  if (ignLoin(a, b) < 1) return { coords: [a], on_roads: true };
  const retour = (x) => x && { ...x, coords: x.coords.slice().reverse() };
  const [aller, inverse, pied] = await Promise.all([
    ignItineraire(a, b, "car"),
    ignItineraire(b, a, "car").then(retour), // un sens unique n'arrête pas un rallye
    ignItineraire(a, b, "pedestrian"), // les chemins fermés aux voitures
  ]);
  const tous = [aller, inverse, pied].filter(Boolean);
  if (tous.length && tous.every((x) => x.bouts > 5000)) return null; // hors de France
  const voiture = [aller, inverse].filter((x) => x && x.bouts <= 30).sort((x, y) => x.m - y.m)[0];
  // à pied seulement si la voiture n'y va pas, ou par un énorme détour : un sentier coupe les épingles
  const choix = voiture && !(pied && pied.bouts <= 30 && voiture.m > 3 * pied.m + 500) ? voiture : tous.filter((x) => x.bouts <= 150).sort((x, y) => x.bouts - y.bouts)[0];
  return choix ? { coords: choix.coords, on_roads: true } : droit;
}
async function ignPoint(p) {
  const b = [p[0], +(p[1] + 0.002).toFixed(7)];
  const tous = (await Promise.all(["car", "pedestrian"].map((x) => ignItineraire(p, b, x)))).filter(Boolean);
  if (tous.length && tous.every((x) => x.debut > 5000)) return null;
  const pres = tous.find((x) => x.debut <= 30) || tous.filter((x) => x.debut <= 150).sort((x, y) => x.debut - y.debut)[0];
  return pres ? { coords: [pres.coords[0]], on_road: true } : { coords: [p], on_road: false };
}
// un point déplacé : ceux d'à côté restent exactement où ils sont
async function ignDeplacer(points, deplace) {
  const pts = points.map((p) => [...p]);
  if (deplace != null) {
    const p = await ignPoint(pts[deplace]);
    if (!p) return null;
    pts[deplace] = p.coords[0];
  }
  const legs = [];
  let bien = true;
  for (let i = 1; i < pts.length; i++) {
    const t = await ignTroncon(pts[i - 1], pts[i]);
    if (!t) return null;
    bien = bien && t.on_roads;
    const milieu = t.coords.filter((c) => ignLoin(c, pts[i - 1]) > 1 && ignLoin(c, pts[i]) > 1);
    legs.push([pts[i - 1], ...milieu, pts[i]]);
  }
  return { points: pts, legs, on_roads: bien };
}
const IGN_FAIRE = {
  draw_snap: (p) => ignPoint(p),
  draw_leg: (a, b, suivre = true) => (suivre ? ignTroncon(a, b) : { coords: [a, b], on_roads: false }),
  draw_through: (points, deplace, suivre = true) => (suivre ? ignDeplacer(points, deplace) : { points, legs: points.slice(1).map((b, i) => [points[i], b]), on_roads: false }),
};
const ignApi = api;
// eslint-disable-next-line no-global-assign
api = async function (nom, ...args) {
  if (nom === "draw_roads" && (ign.attente || Date.now() < ign.pause)) return {}; // une avance seulement
  const faire = IGN_FAIRE[nom];
  if (!faire) return ignApi(nom, ...args);
  const lancer = () => { // OpenStreetMap : une seule demande à la fois
    const p = ignApi(nom, ...args);
    const suivi = p.then(() => (ign.pause = 0), () => (ign.pause = Date.now() + IGN_PAUSE)).finally(() => ign.attente === suivi && (ign.attente = null));
    ign.attente = suivi;
    return p;
  };
  let demande = null, erreur = null;
  if (!ign.trace && !ign.attente && Date.now() >= ign.pause) {
    demande = lancer();
    try {
      const r = await Promise.race([demande, rapideAttendre(IGN_ATTENTE)]);
      if (r) return r;
    } catch (e) {
      erreur = e;
    }
  }
  const r = await Promise.resolve(faire(...args)).catch(() => null);
  if (r) {
    if (drawing.on && !ign.trace) {
      ign.trace = true;
      rapideCompte();
    }
    return r;
  }
  if (erreur) throw erreur;
  return demande || ignApi(nom, ...args); // hors de France, ou l'IGN en panne : on attend OpenStreetMap
};
const ignCommencer = drawing.start;
drawing.start = function (...a) {
  ign.trace = false;
  return ignCommencer.apply(this, a);
};

// chaque point porte son nom sur la carte
const rapideNoms = L.layerGroup().addTo(map);
const rapideTraceDessin = drawing.draw;
drawing.draw = function () {
  rapideTraceDessin.call(this);
  rapideNoms.clearLayers();
  if (!rapide.on || rapide.vue !== "trace" || !this.on) return;
  const pts = [...this.pts.map((p) => p.p), ...this.queue.map((q) => q.p)];
  pts.forEach((p, i) => {
    const texte = i === 0 ? "Départ" : i === pts.length - 1 ? "Arrivée" : `${i}`;
    L.tooltip({ permanent: true, direction: "top", offset: [0, -8], className: `rapide-nom${i === 0 ? " depart" : i === pts.length - 1 ? " arrivee" : ""}` })
      .setLatLng(ll(p))
      .setContent(texte)
      .addTo(rapideNoms);
  });
  rapideCompte();
};
const rapideTraceStop = drawing.stop;
drawing.stop = function () {
  rapideTraceStop.call(this);
  rapideNoms.clearLayers();
};
const rapideTraceIndice = drawing.hint;
drawing.hint = function (extra) {
  if (rapide.on && rapide.vue === "trace") {
    if (this.on) setStatus(extra || "");
    return rapideCompte();
  }
  return rapideTraceIndice.call(this, extra);
};

// ---------- le style de la région ----------
// les maisons et arbres du jeu (scenery.palette) et ses sols (native_ground.style). L'appli prend un seul style par
// pays ; le sud de la France est ici celui de Monte-Carlo
const RAPIDE_REGIONS = [
  ["auto", "Selon la région (automatique)"],
  ["mediterranean", "Sud : Monte-Carlo, Provence"],
  ["temperate", "Tempéré : Alsace, Massif central"],
  ["boreal", "Nord : Suède"],
];
const RAPIDE_SOLS = { mediterranean: "monte_carlo", temperate: "alsace" };
function rapideMidi(o) {
  if (((state.file.location && state.file.location.country) || "") !== "FR") return false;
  const [lon, lat] = o.trace[Math.floor(o.trace.length / 2)];
  if (lon > 8.4 && lat < 43.2) return true; // la Corse
  return lon > 2.2 && lon < 7.8 && lat < (lon > 4 ? 44.5 : 43.9);
}
async function rapideRegion(o) {
  let choix = rapide.options.region;
  if (choix === "garder") return;
  if (choix === "auto") choix = rapideMidi(o) ? "mediterranean" : "auto";
  await api("set_scenery", o.label, { palette: choix });
  const sol = await api("native_ground", o.label);
  const style = RAPIDE_SOLS[choix] || (choix === "auto" ? sol.style_here : null);
  if (style && sol.file && sol.config.enabled && sol.styles.includes(style) && sol.style !== style) await api("set_native_ground", o.label, { style });
}

// ---------- la route : sans les décrochements d'OpenStreetMap, des fossés en terre ----------
// Un tracé d'OpenStreetMap a des points mal alignés : la route et ses lignes y font un coude. Il est adouci de 70 cm au
// plus, puis repris en points réguliers (tous les 6 m). Une seule fois : chaque passage rentre un peu dans les virages.
// L'appli enlève, en enregistrant, les points alignés : d'un point au suivant il reste 6, 12, 18 m…, et c'est à ça
// qu'un tracé déjà adouci se reconnaît (toujours 6 m dans les virages, où aucun point n'est en trop).
const ROUTE_PAS = 6;
function routeDejaAdoucie(trace) {
  const ky = 111195, kx = ky * Math.cos((trace[0][1] * Math.PI) / 180);
  const e = trace.slice(1, -1).map((p, i) => Math.hypot((p[0] - trace[i][0]) * kx, (p[1] - trace[i][1]) * ky));
  return e.length > 4 && e.filter((d) => d > 4 && Math.abs(d - Math.round(d / ROUTE_PAS) * ROUTE_PAS) < 0.02 * d + 0.12).length > 0.6 * e.length;
}
function routeAdoucie(trace) {
  const [lon0, lat0] = trace[0], ky = 111195, kx = ky * Math.cos((lat0 * Math.PI) / 180);
  const p = trace.map(([lon, lat]) => [(lon - lon0) * kx, (lat - lat0) * ky]).filter((q, i, t) => !i || Math.hypot(q[0] - t[i - 1][0], q[1] - t[i - 1][1]) > 0.05);
  const s = [0];
  for (let i = 1; i < p.length; i++) s.push(s[i - 1] + Math.hypot(p[i][0] - p[i - 1][0], p[i][1] - p[i - 1][1]));
  const long = s[s.length - 1], ecarts = s.slice(1).map((v, i) => v - s[i]), moyen = long / ecarts.length;
  if (long < 60 || (moyen < 7 && Math.sqrt(ecarts.reduce((t, e) => t + (e - moyen) ** 2, 0) / ecarts.length) < moyen * 0.2)) return null;
  const n = Math.round(long / 2), pas = long / n, q = [];
  for (let k = 0, i = 0; k <= n; k++) {
    const m = Math.min(long, k * pas);
    while (i < s.length - 2 && s[i + 1] < m) i++;
    const u = (m - s[i]) / (s[i + 1] - s[i] || 1);
    q.push([p[i][0] + u * (p[i + 1][0] - p[i][0]), p[i][1] + u * (p[i + 1][1] - p[i][1])]);
  }
  const large = 14, poids = Array.from({ length: large + 1 }, (_, j) => Math.exp(-0.5 * ((j * pas) / 9) ** 2));
  const r = q.map(([x, y], k) => {
    const bout = Math.min(large, k, n - k); // aux deux bouts, il ne bouge pas
    let sx = 0, sy = 0, t = 0;
    for (let j = -bout; j <= bout; j++) {
      const w = poids[Math.abs(j)];
      sx += w * q[k + j][0];
      sy += w * q[k + j][1];
      t += w;
    }
    const dx = sx / t - x, dy = sy / t - y, d = Math.hypot(dx, dy), f = d > 0.7 ? 0.7 / d : 1;
    return [x + dx * f, y + dy * f];
  });
  const saut = Math.max(1, Math.round(6 / pas));
  return r.filter((_, k) => k === n || (k % saut === 0 && k < n - saut / 2)).map(([x, y]) => [+(lon0 + x / kx).toFixed(7), +(lat0 + y / ky).toFixed(7)]);
}
// ---------- la route qui a glissé ----------
// Jusqu'à la 1.2, le tracé était adouci à chaque génération : il coupait un peu plus les virages, jusque dans la falaise
// ou les maisons. Le vrai est redemandé, d'une ligne droite à l'autre (là, il n'a pas bougé), et la largeur choisie le suit.
const routeJournal = (t) => { try { window.pywebview.api.page_error(`route : ${t}`); } catch { /* le journal attendra */ } };
const GLISSE = { pas: 350, min: 2, max: 32 }; // m
async function routeVraie(trace) {
  const l = coupureMesure(trace), cap = (d) => { const a = l.en(d - 12), b = l.en(d + 12); return Math.atan2((b[0] - a[0]) * Math.cos((a[1] * Math.PI) / 180), b[1] - a[1]); };
  const courbe = (d) => Math.max(...[-24, -12, 12, 24].map((x) => Math.abs(photosAngle(((cap(d + x) - cap(d)) * 180) / Math.PI))));
  let reperes = [0];
  while (l.long - reperes.at(-1) > GLISSE.pas * 1.5) {
    let mieux = null;
    for (let d = reperes.at(-1) + GLISSE.pas * 0.6; d <= Math.min(l.long - 60, reperes.at(-1) + GLISSE.pas * 1.4); d += 6) { const c = courbe(d); if (!mieux || c < mieux.c) mieux = { d, c }; }
    reperes.push(mieux.d);
  }
  reperes.push(l.long);
  // de repère en repère par les vraies routes. Un repère tombé sur une route d'à côté fait un aller-retour ou un détour :
  // il est retiré, et le tronçon va plus loin
  const demander = async () => {
    const pts = reperes.map((d) => l.en(d).map((v) => +v.toFixed(7)));
    let r = await ignApi("draw_through", pts, null, true).catch(() => null);
    if (!r || !r.legs) r = await IGN_FAIRE.draw_through(pts, null, true).catch(() => null);
    return r && r.legs && r.legs.length === pts.length - 1 ? r.legs : null;
  };
  const sens = (a, b) => (Math.atan2((b[0] - a[0]) * Math.cos((a[1] * Math.PI) / 180), b[1] - a[1]) * 180) / Math.PI;
  // revenir sur ses pas, et non tourner dans une épingle : le bout le plus court est couché sur l'autre
  const couche = (a, b, c) => { const [p, q] = ignLoin(a, b) < ignLoin(b, c) ? [a, c] : [c, a], k = ignLoin(b, p) / (ignLoin(b, q) || 1); return ignLoin(p, [b[0] + k * (q[0] - b[0]), b[1] + k * (q[1] - b[1])]) < Math.min(3, ignLoin(b, p) * 0.35); };
  const demiTour = (t) => t.some((p, i) => i > 1 && Math.abs(photosAngle(sens(t[i - 1], p) - sens(t[i - 2], t[i - 1]))) > 140 && couche(t[i - 2], t[i - 1], p));
  const net = (t) => t.filter((p, i) => !i || ignLoin(t[i - 1], p) > 0.3);
  let morceaux = [];
  for (let tour = 0; tour < 12; tour++) {
    if (rapide.stop) throw new RapideArret();
    const legs = await demander();
    if (!legs) throw new Error("les routes ne répondent pas");
    // les repères eux-mêmes ont glissé : seuls les points de la route restent (et les deux bouts de la spéciale)
    morceaux = legs.map((c, i) => {
      const vieux = l.part(reperes[i], reperes[i + 1]), vrai = net(c);
      const ecart = coupureEcart(vieux, vrai), bon = ecart <= (c.length < 3 ? 3 : GLISSE.max) && // deux points : l'appli n'a trouvé aucune route
        coupureMesure(vrai).long < (reperes[i + 1] - reperes[i]) * 1.15 + 25;
      return { vieux, bon, points: vrai.slice(i ? 1 : 0, i < legs.length - 1 ? -1 : undefined) };
    });
    const enTrop = new Set();
    morceaux.forEach((m, i) => {
      const autour = net([...(i ? morceaux[i - 1].points.slice(-3) : []), ...m.points.slice(0, 3)]);
      if (i && demiTour(autour)) enTrop.add(i);
      if (!m.bon) enTrop.add(i && (i === morceaux.length - 1 || tour % 2) ? i : i + 1);
    });
    const reste = reperes.filter((_, i) => !enTrop.has(i) || i === 0 || i === reperes.length - 1);
    if (reste.length === reperes.length) break;
    if (tour < 11 && reste.length > 1) reperes = reste;
  }
  const neuf = net(morceaux.flatMap((m) => (m.bon ? m.points : m.vieux)));
  const bons = morceaux.map((m, i) => (m.bon ? reperes[i + 1] - reperes[i] : 0)).reduce((a, b) => a + b, 0);
  if (demiTour(neuf) && !demiTour(l.part(0, l.long))) throw new Error("un aller-retour dans les routes trouvées");
  return { trace: neuf, pire: bons ? coupureEcart(l.part(0, l.long), neuf) : 0, part: bons / l.long };
}
// les bords choisis à la main, reposés le long du nouveau tracé : la même largeur, au même endroit
function routeBords(trace, bords) {
  const g = bords.find((b) => b.side === "left"), d = bords.find((b) => b.side === "right");
  if (!g || !d || g.coords.length !== d.coords.length) return [];
  const [lon0, lat0] = trace[0], ky = 111195, kx = ky * Math.cos((lat0 * Math.PI) / 180), xy = ([lat, lon]) => [(lon - lon0) * kx, (lat - lat0) * ky];
  const large = g.coords.map((p, i) => { const a = xy(p), b = xy(d.coords[i]); return [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2, Math.hypot(a[0] - b[0], a[1] - b[1])]; });
  const m = [0];
  for (let i = 1; i < trace.length; i++) m.push(m[i - 1] + ignLoin(trace[i - 1], trace[i]));
  const ligne = { lat: trace.map((p) => p[1]), lon: trace.map((p) => p[0]), m }, r = photosRoute(ligne), n = [];
  let i = 0;
  for (let k = 0; k < m.length; k++) { // le plus proche, sans sauter à l'autre bras d'une épingle
    const loin = (j) => Math.hypot(large[j][0] - r.x[k], large[j][1] - r.y[k]);
    let j = i;
    for (let q = Math.max(0, i - 5); q < Math.min(large.length, i + 45); q++) if (loin(q) < loin(j)) j = q;
    i = j;
    n.push(large[j][2]);
  }
  const doux = n.map((_, k) => { const v = n.slice(Math.max(0, k - 1), k + 2); return Math.max(3, v.reduce((a, b) => a + b, 0) / v.length); });
  return routeFinir({ ligne: { ...ligne, left_m: doux.map((w) => w / 2), right_m: doux.map((w) => w / 2) } }).bords;
}
async function routeRemettre(o) {
  const dire = (t) => { rapide.infos.push(t); routeJournal(t); };
  if (rapide.glisseNon === o.stage_id) return routeJournal("laissée où elle est, comme demandé");
  rapide.detail = "je compare la route avec la vraie…";
  rapideDetail();
  const connu = routeDejaAdoucie(o.trace), v = await routeVraie(o.trace);
  routeJournal(`${o.trace.length} points, ${connu ? "adoucie" : "autre tracé"}, ${Math.round(v.part * 100)} % reconnus, écart ${v.pire.toFixed(1)} m`);
  if (v.part < 0.5) throw new Error("les vraies routes n'ont pas été reconnues ici");
  const adouci = routeAdoucie(v.trace) || v.trace, ecart = v.pire < GLISSE.min ? v.pire : coupureEcart(o.trace, adouci);
  if (ecart < (connu ? GLISSE.min : 4)) return dire("La route est à sa vraie place."); // un tracé dessiné ou importé n'est pas au mètre près
  if (!confirm(`La route de cette spéciale n'est pas à sa place : jusqu'à ${Math.round(ecart)} m d'écart avec la vraie dans les virages.\n\nLa remettre à sa place ? (conseillé)\nLes largeurs choisies sont gardées. Une portion « Sinueuse » ou « Toute droite » serait à refaire.`)) {
    rapide.glisseNon = o.stage_id;
    return dire(`La route reste où elle est, à ${Math.round(ecart)} m de la vraie dans certains virages.`);
  }
  const bords = ((await api("road_edges", o.label)).drawn) || [], neufs = bords.length ? routeBords(adouci, bords) : [];
  await api("set_line", o.label, adouci);
  if (bords.length) await api("set_road_edges", o.label, neufs);
  Object.assign(o, await api("outline", o.label));
  updateSave();
  rapide.chrono = rapide.decor = o.stage_id; // arbres, maisons et panneaux se cherchent de nouveau
  dire(`La route est revenue à sa vraie place (jusqu'à ${Math.round(ecart)} m de décalage dans les virages).${v.part < 0.995 ? ` ${Math.round((1 - v.part) * 100)} % n'a pas pu être vérifié.` : ""}`);
}
async function routeSoigner(o) {
  const regle = ((await api("road_edges", o.label).catch(() => null)) || {}).drawn || []; // une largeur choisie tient au tracé
  const trace = regle.length || routeDejaAdoucie(o.trace) ? null : routeAdoucie(o.trace);
  if (trace) {
    await api("set_line", o.label, trace);
    Object.assign(o, await api("outline", o.label));
  }
  const x = (await api("looks")).stages[o.label], bords = x && x.advanced && x.advanced.roadside;
  if (bords && bords.ditch_finish === "concrete") await api("set_look", o.label, { advanced: { roadside: { ditch_finish: "earth" } } }); // le béton de l'appli
}

// ---------- les maisons : celles de la région, de vraies façades, les matériaux relevés par l'IGN ----------
// noté dans une version des notes que l'appli ne lit pas ; maisons.ps1 s'en sert à l'installation :
// [région, toit], [asphalte + 10 si bord habité, choix du toit], puis par bâtiment [lon, lat], [toit x 10 + genre, murs], puis des repères sur la route
const MAISONS_NOM = "Bâtiments (mode simple)";
const MAISONS_TOITS = [["auto", "D'après les vrais bâtiments"], ["1", "Tuiles rouges"], ["2", "Tuiles canal claires"], ["3", "Ardoises"], ["non", "Comme dans l'appli (sans nos façades)"]];
const MAISONS_PLUS = 2500; // points au plus
const maisonsVersion = (notes) => ((notes.versions || {}).others || []).find((x) => x.name === MAISONS_NOM);
function maisonsDepuis(notes) { // le choix noté : le toit en dizaines dit s'il a été choisi à la main
  const v = maisonsVersion(notes);
  if (!v) return "auto";
  const [region, toit] = v.edits[0].at, choisi = v.edits[1].at[1];
  return choisi === 9 ? "non" : choisi ? String(toit) : "auto";
}
const maisonsHabite = (notes) => { const v = maisonsVersion(notes); return !v || v.edits[1].at[0] >= 10 || v.edits[1].at[0] === 2; }; // 2 : notée avant que ça existe
function maisonsArdoise(o) { // là où l'ardoise domine, quand l'IGN ne dit rien
  const [lon, lat] = o.trace[Math.floor(o.trace.length / 2)];
  return (lat > 47 && lon < 0.5) || (lat > 49.6 && lon > 3.8 && lon < 5.5) || (lat > 44.4 && lat < 45.5 && lon > 2.1 && lon < 3.1) || (lat < 43.2 && lon > -1 && lon < 1.2);
}
const maisonsChiffre = (code) => +(String(code || "").match(/[1-9]/) || [0])[0];
function maisonsFiche(p, aire) {
  let murs = maisonsChiffre(p.materiaux_des_murs), genre = 0;
  const toit = maisonsChiffre(p.materiaux_de_la_toiture), nature = p.nature || "", usage = p.usage_1 || "";
  if (murs === 2) murs = 1;
  if (/glise|hapelle|donjon|hâteau/i.test(nature)) [murs, genre] = [1, 4];
  else if (/serre/i.test(nature)) genre = 3;
  else if (usage === "Agricole" || /agricole/i.test(nature)) genre = p.construction_legere || aire > 260 ? 3 : 2;
  else if (usage === "Industriel" || /^Commercial/.test(usage)) genre = aire > 250 ? 3 : 1;
  else if (p.construction_legere) genre = aire > 120 ? 3 : 4;
  else if (usage === "Annexe") genre = aire < 60 ? 4 : 0;
  else if (usage === "Résidentiel") genre = murs === 6 ? 4 : 1;
  return murs * 100 + (toit === 9 ? 0 : toit) * 10 + genre;
}
async function maisonsDemander(route, loin) {
  const vus = new Map();
  for (const bbox of routeMorceaux(route, loin)) {
    const q = new URLSearchParams({ SERVICE: "WFS", VERSION: "2.0.0", REQUEST: "GetFeature", TYPENAMES: "BDTOPO_V3:batiment", OUTPUTFORMAT: "application/json", SRSNAME: "CRS:84", COUNT: 1000, BBOX: `${bbox},CRS:84` });
    const r = await fetch(`${REEL_IGN}?${q}`, { signal: AbortSignal.timeout(60000) });
    if (!r.ok) throw new Error(`l'IGN ne répond pas (${r.status})`);
    for (const f of (await r.json()).features || []) {
      const g = f.geometry || {}, tour = g.type === "Polygon" ? g.coordinates[0] : g.type === "MultiPolygon" ? g.coordinates[0][0] : null;
      if (!tour || tour.length < 4 || vus.has(f.id)) continue;
      const pts = tour.map(([lon, lat]) => route.xy(lon, lat));
      let a = 0, x = 0, y = 0;
      const [x0, y0] = pts[0];
      for (let i = 1; i < pts.length; i++) {
        const c = (pts[i - 1][0] - x0) * (pts[i][1] - y0) - (pts[i][0] - x0) * (pts[i - 1][1] - y0);
        a += c / 2;
        x += (c * (pts[i - 1][0] + pts[i][0] - 2 * x0)) / 6;
        y += (c * (pts[i - 1][1] + pts[i][1] - 2 * y0)) / 6;
      }
      if (Math.abs(a) < 8) continue;
      const milieu = [x0 + x / a, y0 + y / a], code = maisonsFiche(f.properties || {}, Math.abs(a));
      const { d } = route.presXY(...milieu);
      if (!code || d > loin) continue;
      // un grand bâtiment est coupé en morceaux par l'appli : quelques points dedans, pas seulement son milieu
      const points = [milieu, ...(Math.abs(a) > 130 ? pts.slice(1, 9).map((p) => [(p[0] + milieu[0]) / 2, (p[1] + milieu[1]) / 2]) : [])];
      vus.set(f.id, { d, code, points: points.map((p) => route.ll(...p).map((v) => +v.toFixed(6)).reverse()) });
    }
  }
  return [...vus.values()].sort((p, q) => p.d - q.d).map(({ code, points }) => ({ code, points }));
}
async function maisonsPoser(o, choix, habite) { // habite : murets, poteaux, fils et herbes hautes
  const notes = await api("pacenote_view", o.label, null), { config } = await api("scenery", o.label);
  if (choix == null) choix = maisonsDepuis(notes);
  if (habite == null) habite = maisonsHabite(notes);
  const pays = (state.file.location && state.file.location.country) || "", midi = config.palette === "mediterranean" || (config.palette === "auto" && rapideMidi(o));
  let region = config.palette === "boreal" ? 0 : pays === "FR" ? (midi ? 2 : 1) : ["BE", "CH", "LU", "DE"].includes(pays) && !midi ? 1 : 0;
  const vue = await api("roadside_view", o.label);
  if (!region || !vue.built) return maisonsVersion(notes) && vue.built ? versionPoser(o, MAISONS_NOM, null) : null;
  const route = photosRoute(vue.line); // l'asphalte reste celui de Monte-Carlo, gris et usé : celui d'Alsace tire sur le marron
  let batis = [];
  if (choix !== "non" && pays === "FR" && config.enabled && config.buildings) {
    const loin = Math.min(260, config.max_distance_m + 25);
    try {
      batis = await reelGarder("batiments", JSON.stringify(routeMorceaux(route, loin)), () => maisonsDemander(route, loin));
    } catch (e) {
      rapide.notes.push(`Vrais matériaux des maisons : l'IGN n'a pas répondu (${e.message}). Les façades sont choisies selon la région.`);
    }
  }
  const toits = batis.map((b) => Math.floor(b.code / 10) % 10).filter((t) => t === 1 || t === 2), ardoises = toits.filter((t) => t === 2).length;
  const [, lat] = o.trace[Math.floor(o.trace.length / 2)];
  const auto = (toits.length > 7 ? ardoises > toits.length / 2 : pays === "FR" && maisonsArdoise(o)) ? 3 : pays === "FR" && lat < 46.4 ? 2 : 1;
  const n = Math.min(60, Math.max(8, Math.round(route.long / 100)));
  const reperes = Array.from({ length: n }, (_, i) => {
    const p = route.en((route.long * (i + 0.5)) / n), [y, x] = route.ll(p.x, p.y);
    return { at: [x, y], delete: true };
  });
  const points = batis.flatMap((b) => b.points.map((p) => [{ at: p }, { at: [b.code % 100, Math.floor(b.code / 100)] }])).slice(0, MAISONS_PLUS).flat();
  const r = await versionPoser(o, MAISONS_NOM, [
    { at: [choix === "non" ? 0 : region, choix === "auto" || choix === "non" ? auto : +choix] },
    { at: [habite ? 10 : 0, choix === "non" ? 9 : choix === "auto" ? 0 : 1] },
    ...points, ...reperes,
  ]);
  if (batis.length) rapide.infos.push(`Matériaux et types de ${batis.length} vrais bâtiments relevés auprès de l'IGN.`);
  return r;
}

// des voitures garées devant les vraies maisons, dans les lignes droites ; elles se reconnaissent, comme les arbres
// ajoutés, au 3 qui finit leur position
const VOITURES = [["hatchback", ["white", "black", "blue", "red"]], ["sedan", ["white", "gray", "black", "blue"]], ["estate", ["white", "gray", "black", "blue"]], ["mpv", ["white", "black", "blue", "beige"]], ["suv", ["white", "gray", "blue", "red"]]];
const VOITURES_PLUS = 40;
const voitureAjoutee = (x) => x.kind === "parked_car" && x.at.every((v) => Math.round(Math.abs(v) * 1e7) % 10 === 3);
async function voituresPoser(o) {
  const [vue, rally, notes] = await Promise.all([api("roadside_view", o.label), api("rally_view", o.label), api("pacenote_view", o.label, null)]);
  const autres = (rally.objects || []).filter((x) => !voitureAjoutee(x)), ajout = [], v = maisonsVersion(notes);
  if (vue.built && v && maisonsHabite(notes)) {
    const decor = await api("scenery_view", o.label).catch(() => ({})), route = photosRoute(vue.line);
    const murs = (decor.buildings || []).map((a) => a.map(([lon, lat]) => route.xy(lon, lat))).filter((a) => a.length > 2);
    const dedans = (x, y) => murs.some((a) => {
      let dans = false;
      for (let i = 0, j = a.length - 1; i < a.length; j = i++) {
        const [x1, y1] = a[j], dx = a[i][0] - x1, dy = a[i][1] - y1, u = Math.max(0, Math.min(1, ((x - x1) * dx + (y - y1) * dy) / (dx * dx + dy * dy || 1)));
        if (Math.hypot(x - x1 - u * dx, y - y1 - u * dy) < 1.6) return true; // contre le mur, ou dans l'épaisseur du nôtre
        if (a[i][1] > y !== y1 > y && x < (dx * (y - a[i][1])) / dy + a[i][0]) dans = !dans;
      }
      return dans;
    });
    const pris = autres.flatMap((x) => (x.at ? [x.at] : x.line || [])).map((p) => route.xy(...p));
    const large = (cote, m) => vue.line[cote][route.en(m).i];
    for (let i = 2; i + 1 < v.edits.length && !v.edits[i].delete && ajout.length < VOITURES_PLUS; i += 2) {
      const genre = v.edits[i + 1].at[0] % 10, [bx, by] = route.xy(...v.edits[i].at), { m, d } = route.presXY(bx, by);
      const hasard = (k) => { const h = Math.sin(m * 12.9898 + k * 78.233) * 43758.5453; return h - Math.floor(h); };
      if (genre > 1 || d > 30 || m < 180 || m > route.long - 120 || hasard(1) > 0.4) continue;
      const cap = route.cap(m), tourne = Math.abs(((route.cap(m + 14) - route.cap(m - 14) + 540) % 360) - 180);
      if (tourne > 9) continue;
      const p = route.en(m), r = (cap * Math.PI) / 180, droite = (bx - p.x) * Math.cos(r) - (by - p.y) * Math.sin(r) > 0, cote = droite ? "right" : "left";
      if ((vue.runs || []).some((x) => x.side === cote && x.from_m < m + 6 && x.to_m > m - 6)) continue;
      const loin = large(`${cote}_m`, m) + 1.4, q = [p.x + (droite ? 1 : -1) * Math.cos(r) * loin, p.y - (droite ? 1 : -1) * Math.sin(r) * loin];
      if (pris.some((a) => Math.hypot(a[0] - q[0], a[1] - q[1]) < 14)) continue;
      if ([-2.4, -1.2, 0, 1.2, 2.4].some((k) => dedans(q[0] + k * Math.sin(r), q[1] + k * Math.cos(r)))) continue;
      pris.push(q);
      const [lat, lon] = route.ll(...q), fin = (c) => +(Math.round(Math.abs(c) * 1e6) / 1e6 + 3e-7).toFixed(7) * (c < 0 ? -1 : 1), [model, couleurs] = VOITURES[Math.floor(hasard(2) * VOITURES.length)];
      ajout.push({ kind: "parked_car", at: [fin(lon), fin(lat)], heading: rallyeRond(cap + (droite ? 0 : 180)), model, color: couleurs[Math.floor(hasard(3) * couleurs.length)] });
    }
  }
  if (ajout.length || autres.length !== (rally.objects || []).length) await api("set_rally", o.label, { enabled: true, objects: [...autres, ...ajout] });
  if (ajout.length) rapide.infos.push(`${ajout.length} voitures garées près des maisons.`);
}

// ---------- les vraies essences d'arbres : la carte des forêts de l'IGN (BD Forêt V2) ----------
// noté comme les bâtiments ; foret.ps1 s'en sert à l'installation : [1, région], puis par contour
// [essence, trou], [points % 100, centaines] et ses points [lon, lat], puis des repères sur la route
const FORET_NOM = "Forêts (mode simple)";
const FORET_PLUS = 9000; // points au plus
const foretVersion = (notes) => ((notes.versions || {}).others || []).find((x) => x.name === FORET_NOM);
const foretDepuis = (notes) => { const v = foretVersion(notes); return v && !v.edits[0].at[0] ? "non" : "auto"; };
function foretEssence(p) { // 1 feuillus, 2 sapins et douglas, 3 pins, 4 mélèzes, 5 mélangé, 6 pins du Midi
  const e = p.essence || "", t = `${e} ${p.tfv || ""}`;
  if (/alep|maritime|parasol|pignon|laricio/i.test(t)) return 6;
  if (/mélèze/i.test(t) && !/feuillus/i.test(t)) return 4;
  if (/mixte/i.test(e) || /mixte/i.test(p.tfv_g11 || "")) return 5;
  if (/\bpins?\b/i.test(t)) return 3;
  if (/sapin|épicéa|douglas|conifère/i.test(t)) return 2;
  return /feuillu|chêne|hêtre|châtaignier|robinier|peupl/i.test(t) ? 1 : 0;
}
// un contour allégé : 5 m près de la route, 40 m au loin, sans jamais rentrer dans la bande utile
function foretAlleger(pts, axe, loin) {
  const serre = pts.map(([x, y]) => (axe.some((q) => Math.hypot(q.x - x, q.y - y) < loin + 80) ? 5 : 40));
  const garde = new Uint8Array(pts.length), pile = [[0, pts.length - 1]];
  garde[0] = garde[pts.length - 1] = 1;
  while (pile.length) {
    const [a, b] = pile.pop(), [ax, ay] = pts[a], dx = pts[b][0] - ax, dy = pts[b][1] - ay, l2 = dx * dx + dy * dy;
    let pire = 1, ou = -1;
    for (let i = a + 1; i < b; i++) {
      const u = l2 ? Math.max(0, Math.min(1, ((pts[i][0] - ax) * dx + (pts[i][1] - ay) * dy) / l2)) : 0;
      const d = Math.hypot(pts[i][0] - ax - u * dx, pts[i][1] - ay - u * dy) / serre[i];
      if (d > pire) [pire, ou] = [d, i];
    }
    if (ou > 0) {
      garde[ou] = 1;
      pile.push([a, ou], [ou, b]);
    }
  }
  return pts.filter((_, i) => garde[i]);
}
async function foretDemander(route, loin) {
  const vus = new Map(), axe = [];
  for (let m = 0; m < route.long; m += 30) axe.push(route.en(m));
  axe.push(route.en(route.long));
  const petits = routeMorceaux(route, loin).map((b) => b.split(",").map(Number));
  for (let k = 0; k < petits.length; k += 4) { // par 1,6 km : les grands bois reviendraient à chaque morceau
    const g = petits.slice(k, k + 4), bbox = [Math.min(...g.map((b) => b[0])), Math.min(...g.map((b) => b[1])), Math.max(...g.map((b) => b[2])), Math.max(...g.map((b) => b[3]))];
    const q = new URLSearchParams({ SERVICE: "WFS", VERSION: "2.0.0", REQUEST: "GetFeature", TYPENAMES: "LANDCOVER.FORESTINVENTORY.V2:formation_vegetale", OUTPUTFORMAT: "application/json", SRSNAME: "CRS:84", COUNT: 1000, BBOX: `${bbox},CRS:84` });
    const r = await fetch(`${REEL_IGN}?${q}`, { signal: AbortSignal.timeout(90000) });
    if (!r.ok) throw new Error(`l'IGN ne répond pas (${r.status})`);
    for (const f of (await r.json()).features || []) {
      const essence = foretEssence(f.properties || {}), geo = f.geometry || {};
      if (!essence || vus.has(f.id)) continue;
      const polys = geo.type === "Polygon" ? [geo.coordinates] : geo.type === "MultiPolygon" ? geo.coordinates : [];
      vus.set(f.id, polys.map((p) => ({ essence, tours: p.map((t) => foretAlleger(t.map(([lon, lat]) => route.xy(lon, lat)), axe, loin)).filter((t, i) => !i || t.length > 3) }))
        .filter((p) => p.tours[0].length > 3)
        .map((p) => ({ essence: p.essence, tours: p.tours.map((t) => t.map((q) => route.ll(...q).map((v) => +v.toFixed(5)).reverse())) })));
    }
  }
  return [...vus.values()].flat();
}
async function foretPoser(o, choix) {
  const notes = await api("pacenote_view", o.label, null), { config } = await api("scenery", o.label);
  if (choix == null) choix = foretDepuis(notes);
  const pays = (state.file.location && state.file.location.country) || "", vue = await api("roadside_view", o.label);
  if (!vue.built) return null;
  if (pays !== "FR" || config.palette === "boreal" || !config.enabled || !config.trees) return foretVersion(notes) ? versionPoser(o, FORET_NOM, null) : null;
  if (choix === "non") return versionPoser(o, FORET_NOM, [{ at: [0, 0] }]);
  const route = photosRoute(vue.line), loin = Math.max(config.max_distance_m, config.far_trees_m) + 20;
  const bois = await reelGarder("forets", JSON.stringify(routeMorceaux(route, loin)), () => foretDemander(route, loin));
  const midi = config.palette === "mediterranean" || (config.palette === "auto" && rapideMidi(o));
  const edits = [{ at: [1, midi ? 2 : 1] }];
  for (const b of bois) {
    const n = b.tours.reduce((s, t) => s + t.length + 2, 0);
    if (edits.length + n > FORET_PLUS) continue;
    b.tours.forEach((t, i) => edits.push({ at: [b.essence, i ? 1 : 0] }, { at: [t.length % 100, Math.floor(t.length / 100)] }, ...t.map((at) => ({ at }))));
  }
  const n = Math.min(60, Math.max(8, Math.round(route.long / 100)));
  for (let i = 0; i < n; i++) {
    const p = route.en((route.long * (i + 0.5)) / n), [y, x] = route.ll(p.x, p.y);
    edits.push({ at: [x, y], delete: true });
  }
  if (bois.length) rapide.infos.push(`Essences des arbres relevées dans ${bois.length} bois de la carte de l'IGN.`);
  return versionPoser(o, FORET_NOM, edits);
}

// ---------- le paysage au loin ----------
// les bâtiments et les routes de l'IGN au-delà de ceux de l'appli : ajoutés à l'installation par paysage.ps1, jamais solides
const PAYSAGE_NOM = "Paysage (mode simple)", PAYSAGE = 500;
const PAYSAGE_LOIN = [[0, "Aucun"], [300, "300 m"], [500, "500 m"], [1000, "1 km"], [1500, "1,5 km (ville : lourd)"]].map(([m, t]) => [String(m), t]);
const paysageVersion = (notes) => ((notes.versions && notes.versions.others) || []).find((x) => x.name === PAYSAGE_NOM);
const paysageFrance = () => ((state.file.location && state.file.location.country) || "") === "FR";
function paysageDepuis(notes) {
  const v = paysageVersion(notes);
  return v ? Math.round(v.edits[0].at[0] * 100) : paysageFrance() ? PAYSAGE : 0;
}
// ce que details.ps1 ajoute en dernier : vrai sol et bois sur les collines, rochers, plantes, volets et gouttières
const DETAILS = [["0", "Aucun"], ["1", "Normal"], ["2", "Beaucoup (plus lourd)"]];
const detailsDepuis = (notes) => { const v = paysageVersion(notes); return v && v.edits[1] ? v.edits[1].at[0] : 1; };
async function paysagePoser(o, loin, details) {
  const notes = await api("pacenote_view", o.label, null), { config } = await api("scenery", o.label);
  if (loin == null || !paysageFrance()) loin = paysageFrance() ? paysageDepuis(notes) : 0;
  if (details == null) details = detailsDepuis(notes);
  const pres = Math.max(25, config.enabled && config.buildings ? config.max_distance_m - 10 : 0);
  const ats = [[loin / 100, pres / 100], [details, 0]], v = paysageVersion(notes);
  return v && String(v.edits.map((e) => e.at)) === String(ats) ? notes : versionPoser(o, PAYSAGE_NOM, ats.map((at) => ({ at })));
}

// ---------- les vrais bords de route ----------
// murs, clôtures et glissières d'OpenStreetMap, haies de l'IGN (BD TOPO) en France et d'OpenStreetMap ailleurs
const REEL_OSM = ["https://overpass-api.de/api/interpreter", "https://overpass.openstreetmap.fr/api/interpreter", "https://overpass.private.coffee/api/interpreter"];
const REEL_IGN = "https://data.geopf.fr/wfs/ows";
// m au plus entre le bord de la route et l'objet réel : le jeu pose murs et glissières juste au bord
const REEL_LOIN = { guardrail: 3, parapet: 2.5, wall: 4, wooden_fence: 8, wire_fence: 8, barbed_wire: 8 };
const REEL_CLOTURES = ["wooden_fence", "wire_fence", "barbed_wire"]; // celles qui ont leur propre distance à la route
const REEL_HAIE = { loin: 30, pres: 1.8, pas: 2, plus: 4000 }; // m du bord de la route, m entre deux arbustes, nombre au plus
function reelType(t) {
  switch (t.barrier) {
    case "guard_rail": return "guardrail";
    case "retaining_wall": return "wall";
    case "wall": return parseFloat(t.height) > 1.6 ? "wall" : "parapet";
    case "fence":
      if (/wood|split_rail|pole|log|plank/.test(`${t.fence_type || ""} ${t.material || ""}`)) return "wooden_fence";
      return /barbed|electric/.test(t.fence_type || "") ? "barbed_wire" : "wire_fence";
    default: return null;
  }
}
// les réponses des cartes (murs, haies) restent 30 jours sur ce PC : regénérer ne les redemande pas
const REEL_GARDE = 30 * 86400000, REEL_GARDE_NB = 12;
async function reelGarder(genre, question, demander) {
  let h = 5381;
  for (let i = 0; i < question.length; i++) h = ((h * 33) ^ question.charCodeAt(i)) >>> 0;
  const cle = `rapide-carte:${genre}:${question.length}:${h}`;
  const lire = (k) => {
    try { return JSON.parse(localStorage.getItem(k)); } catch { return null; }
  };
  const garde = lire(cle);
  if (garde && Date.now() - garde.t < REEL_GARDE) return garde.v;
  const v = await demander();
  try {
    const autres = Object.keys(localStorage).filter((k) => k.startsWith("rapide-carte:") && k !== cle).sort((a, b) => (lire(a)?.t || 0) - (lire(b)?.t || 0));
    autres.slice(0, Math.max(0, autres.length + 1 - REEL_GARDE_NB)).forEach((k) => localStorage.removeItem(k));
    localStorage.setItem(cle, JSON.stringify({ t: Date.now(), v }));
  } catch {} // plus de place : ce sera redemandé
  return v;
}
async function reelOsm(route) {
  const points = [];
  for (let m = 0; m < route.long + 60; m += 60) {
    const p = route.en(Math.min(m, route.long));
    points.push(route.ll(p.x, p.y).map((v) => v.toFixed(5)).join(","));
  }
  const q = `[out:json][timeout:90];way(around:35,${points.join(",")})["barrier"~"^(guard_rail|wall|retaining_wall|fence|hedge)$"];out geom tags;`;
  return reelGarder("osm", q, () => reelOsmDemander(q));
}
async function reelOsmDemander(q) {
  let erreur;
  for (const url of REEL_OSM) {
    try {
      const r = await fetch(url, { method: "POST", body: new URLSearchParams({ data: q }), signal: AbortSignal.timeout(100000) });
      if (!r.ok) throw new Error(`réponse ${r.status}`);
      const j = await r.json();
      if (/error|timed out/i.test(j.remark || "")) throw new Error("réponse incomplète");
      return (j.elements || []).filter((e) => e.geometry && e.geometry.length > 1).map((e) => ({ tags: e.tags || {}, ligne: e.geometry.map((p) => [p.lon, p.lat]) }));
    } catch (e) {
      erreur = e;
    }
  }
  throw new Error(`OpenStreetMap ne répond pas (${erreur.message})`);
}
const reelHaiesIgn = (route) => reelGarder("haies", JSON.stringify(routeMorceaux(route, REEL_HAIE.loin + 8)), () => reelHaiesDemander(route));
async function reelHaiesDemander(route) {
  const vues = new Map();
  for (const bbox of routeMorceaux(route, REEL_HAIE.loin + 8)) {
    const q = new URLSearchParams({ SERVICE: "WFS", VERSION: "2.0.0", REQUEST: "GetFeature", TYPENAMES: "BDTOPO_V3:haie", OUTPUTFORMAT: "application/json", SRSNAME: "CRS:84", COUNT: 1000, BBOX: `${bbox},CRS:84` });
    const r = await fetch(`${REEL_IGN}?${q}`, { signal: AbortSignal.timeout(60000) });
    if (!r.ok) throw new Error(`l'IGN ne répond pas (${r.status})`);
    for (const f of (await r.json()).features || []) {
      const g = f.geometry || {};
      const lignes = g.type === "LineString" ? [g.coordinates] : g.type === "MultiLineString" ? g.coordinates : [];
      lignes.forEach((l, i) => vues.set(`${f.id}/${i}`, l.map(([lon, lat]) => [lon, lat])));
    }
  }
  return [...vues.values()];
}
// les points d'une ligne [lon, lat], tous les `pas` mètres, en mètres dans le repère de la route
function reelSemer(route, ligne, pas) {
  const pts = ligne.map(([lon, lat]) => route.xy(lon, lat));
  const out = [];
  let reste = 0;
  for (let i = 1; i < pts.length; i++) {
    const [ax, ay] = pts[i - 1], dx = pts[i][0] - ax, dy = pts[i][1] - ay, l = Math.hypot(dx, dy);
    if (!l) continue;
    let k = reste;
    for (; k <= l; k += pas) out.push({ x: ax + (dx * k) / l, y: ay + (dy * k) / l, dx: dx / l, dy: dy / l });
    reste = k - l;
  }
  return out;
}
// un point contre la route : { m, cote, bord (m au-delà du bord), biais (0 parallèle, 1 perpendiculaire) }
function reelPlace(route, ligne, p) {
  const { m, d } = route.presXY(p.x, p.y);
  const q = route.en(m), c = (route.cap(m) * Math.PI) / 180;
  const cote = (p.x - q.x) * Math.cos(c) - (p.y - q.y) * Math.sin(c) > 0 ? "right" : "left";
  const demi = (cote === "left" ? ligne.left_m : ligne.right_m)[q.i];
  return { m, cote, bord: d - demi, biais: Math.abs(p.dx * Math.cos(c) - p.dy * Math.sin(c)), sens: p.dx * Math.sin(c) + p.dy * Math.cos(c) };
}
function reelTroncons(route, ligne, objets) {
  const out = [];
  for (const { tags, ligne: l } of objets) {
    const kind = reelType(tags);
    if (!kind) continue;
    let cours = null;
    const fermer = () => {
      if (cours && cours.b - cours.a >= 8) out.push({ kind, side: cours.cote, a: cours.a, b: cours.b, bord: cours.bords.sort((x, y) => x - y)[cours.bords.length >> 1] });
      cours = null;
    };
    for (const p of reelSemer(route, l, 3)) {
      const v = reelPlace(route, ligne, p);
      // un mur de soutènement a son pied à droite de sa ligne : la route doit être de ce côté, sinon il est sous elle
      const dessous = tags.barrier === "retaining_wall" && (v.cote === "left") !== (v.sens > 0);
      const bon = v.bord > -1 && v.bord <= REEL_LOIN[kind] && v.biais < 0.6 && !dessous && v.m > 1 && v.m < route.long - 1;
      if (!bon) {
        if (cours && ++cours.trous > 3) fermer();
        continue;
      }
      if (cours && (cours.cote !== v.cote || Math.abs(v.m - cours.m) > 20)) fermer();
      if (!cours) cours = { cote: v.cote, a: v.m, b: v.m, bords: [], trous: 0 };
      Object.assign(cours, { a: Math.min(cours.a, v.m), b: Math.max(cours.b, v.m), m: v.m, trous: 0 });
      cours.bords.push(v.bord);
    }
    fermer();
  }
  return out;
}
// ce qui ne peut pas tenir au même endroit : le vrai objet prend la place de celui que les règles y ont mis
const REEL_CONFLITS = {
  crowd_barrier_line: ["crowd_barrier_line", "tape_line"], ditch: ["ditch", "wall", "rockface"], rockface: ["rockface", "wall", "ditch", "guardrail"],
  guardrail: ["guardrail", "parapet", ...REEL_CLOTURES], parapet: ["guardrail", "parapet", ...REEL_CLOTURES],
  wall: ["wall", "rockface", "ditch", "guardrail"], wooden_fence: REEL_CLOTURES, wire_fence: REEL_CLOTURES, barbed_wire: REEL_CLOTURES,
};
function reelFondre(route, runs, vrais) {
  const point = (m) => {
    const p = route.en(m), [lat, lon] = route.ll(p.x, p.y);
    return [+lon.toFixed(7), +lat.toFixed(7)];
  };
  let tous = runs.map((r) => ({ r, a: r.from_m, b: r.to_m }));
  for (const v of vrais) {
    tous = tous.flatMap((t) => {
      if (t.r.side !== v.side || (v.kind && !(REEL_CONFLITS[v.kind] || [v.kind]).includes(t.r.kind)) || t.b <= v.a || t.a >= v.b) return [t];
      return [{ ...t, b: v.a, coupe: true }, { ...t, a: v.b, coupe: true }].filter((x) => x.b - x.a >= 6);
    });
    if (!v.kind) continue; // une portion effacée : rien à la place
    const run = v.run || { kind: v.kind, side: v.side };
    if (!v.run && REEL_CLOTURES.includes(v.kind)) run.offset_m = Math.round(Math.max(0.6, Math.min(8, v.bord)) * 10) / 10;
    if (v.fond) run.depth_m = v.fond;
    tous.push({ r: run, a: v.a, b: v.b, coupe: true });
  }
  return tous.map(({ r, a, b, coupe }) => ({
    ...Object.fromEntries(["kind", "side", "start", "end", "depth_m", "finish", "offset_m", "color", "poles"].filter((k) => r[k] != null).map((k) => [k, r[k]])),
    ...(coupe ? { start: point(a), end: point(b) } : {}),
  }));
}
// les haies en rangées d'arbustes, là où le LiDAR n'a trouvé ni arbre ni maison
async function reelPlanter(o, route, ligne, haies) {
  const [deja, decor] = await Promise.all([api("planting", o.label), api("scenery_view", o.label)]);
  const case_ = (x, y) => `${Math.floor(x / 3)},${Math.floor(y / 3)}`;
  const pris = new Set();
  const prendre = (lon, lat) => pris.add(case_(...route.xy(lon, lat)));
  deja.trees.forEach((t) => prendre(t.at[0], t.at[1]));
  (decor.trees || []).forEach((t) => prendre(t[0], t[1]));
  const occupe = (x, y) => [-1, 0, 1].some((i) => [-1, 0, 1].some((j) => pris.has(case_(x + 3 * i, y + 3 * j))));
  const maisons = (decor.buildings || []).map((a) => a.map(([lon, lat]) => route.xy(lon, lat)));
  const dedans = (x, y, a) => {
    let oui = false;
    for (let i = 0, j = a.length - 1; i < a.length; j = i++)
      if (a[i][1] > y !== a[j][1] > y && x < ((a[j][0] - a[i][0]) * (y - a[i][1])) / (a[j][1] - a[i][1]) + a[i][0]) oui = !oui;
    return oui;
  };
  const plants = [];
  for (const h of haies)
    for (const p of reelSemer(route, h, REEL_HAIE.pas)) {
      const v = reelPlace(route, ligne, p);
      if (v.bord < REEL_HAIE.pres || v.bord > REEL_HAIE.loin || v.m < 1 || v.m > route.long - 1) continue;
      if (occupe(p.x, p.y) || maisons.some((a) => dedans(p.x, p.y, a))) continue;
      const [lat, lon] = route.ll(p.x, p.y);
      const hasard = Math.abs(Math.sin(p.x * 12.9898 + p.y * 78.233) * 43758.5453) % 1; // le même arbuste à chaque fois
      plants.push({ bord: v.bord, at: [+lon.toFixed(7), +lat.toFixed(7)], kind: "broadleaf", height: Math.round((2 + hasard * 0.7) * 10) / 10 });
    }
  const place = Math.max(0, Math.min(REEL_HAIE.plus, deja.most) - deja.trees.length);
  const garde = plants.sort((a, b) => a.bord - b.bord).slice(0, place).map(({ bord, ...t }) => t);
  if (garde.length) await api("set_planting", o.label, [...deja.trees, ...garde]);
  return garde.length;
}
async function reelAjouter(o) {
  let vue = await api("roadside_view", o.label);
  if (!vue.built) return;
  const route = photosRoute(vue.line);
  rapide.detail = "recherche des vrais murs, clôtures et haies…";
  rapideDetail();
  const france = ((state.file.location && state.file.location.country) || "") === "FR";
  const [osm, ign] = await Promise.allSettled([reelOsm(route), france ? reelHaiesIgn(route) : Promise.resolve([])]);
  if (osm.status === "rejected") rapide.notes.push(`Vrais murs et clôtures : non ajoutés. ${osm.reason.message}.`);
  if (ign.status === "rejected") rapide.notes.push(`Vraies haies : non ajoutées. ${ign.reason.message}.`);
  const objets = osm.value || [];
  const vrais = reelTroncons(route, vue.line, objets);
  if (vrais.length) {
    if (!vue.runs && rapide.options.bords) vue = await api("roadside_generate", o.label, RAPIDE_BORDS);
    await api("set_roadside_runs", o.label, reelFondre(route, vue.runs || [], vrais));
  }
  // les haies de l'IGN ; celles d'OpenStreetMap seulement là où l'IGN n'en a pas
  const haies = (ign.value || []).length ? ign.value : objets.filter((x) => x.tags.barrier === "hedge").map((x) => x.ligne);
  const arbustes = haies.length ? await reelPlanter(o, route, vue.line, haies) : 0;
  const metres = {};
  for (const v of vrais) metres[v.kind] = (metres[v.kind] || 0) + v.b - v.a;
  const liste = Object.entries(metres).map(([k, m]) => `${photosNom(k).toLowerCase()} ${Math.round(m)} m`);
  if (arbustes) liste.push(`haies ${arbustes * REEL_HAIE.pas} m`);
  if (liste.length) rapide.infos.push(`Ajouté d'après les cartes : ${liste.join(", ")}.`);
  else if (osm.status === "fulfilled" && ign.status === "fulfilled") rapide.infos.push("Aucun mur, clôture ni haie n'est connu des cartes au bord de cette route.");
}

// ---------- les vraies photos (Panoramax, photos de rue libres) ----------
// le long de la route générée : on avance photo par photo, et on ajoute ou retire ce qui la borde
const PHOTOS_API = "https://api.panoramax.xyz/api/search";
const PHOTOS_LARGE = 15; // m : une photo plus loin de l'axe est celle d'une autre route
const PHOTOS_PAS = 20; // m : une seule photo, la meilleure, par tranche de route
const photos = { vue: null, liste: [], i: 0, yaw: 0, etat: "", couche: L.layerGroup().addTo(map), passe: [], change: false, tour: 0, partiel: 0 };
const PHOTOS_TYPES = [
  ["guardrail", "Glissière"], ["parapet", "Parapet en pierre"], ["wall", "Mur"], ["ditch", "Fossé"], ["rockface", "Paroi rocheuse"],
  ["wooden_fence", "Clôture en bois"], ["wire_fence", "Grillage"], ["barbed_wire", "Clôture barbelée"],
];
const photosNom = (kind) => (PHOTOS_TYPES.find(([k]) => k === kind) || [0, t(`terrain.kind.${kind}`)])[1];
const photosAngle = (a) => ((((a + 180) % 360) + 360) % 360) - 180; // -180 à 180
map.createPane("photos").style.zIndex = 630; // au-dessus du tracé et de ses repères
const photosBoite = el("div", { id: "photos", hidden: true });
map.getContainer().append(photosBoite);
L.DomEvent.disableClickPropagation(photosBoite);
L.DomEvent.disableScrollPropagation(photosBoite);

// la route en mètres : { m, x, y } autour de son début, et son cap en un point
function photosRoute(ligne) {
  const lat0 = ligne.lat[0], lon0 = ligne.lon[0], ky = 111195, kx = ky * Math.cos((lat0 * Math.PI) / 180);
  const x = ligne.lon.map((v) => (v - lon0) * kx), y = ligne.lat.map((v) => (v - lat0) * ky);
  const n = x.length;
  return {
    m: ligne.m, x, y, n, long: ligne.m[n - 1],
    xy: (lon, lat) => [(lon - lon0) * kx, (lat - lat0) * ky],
    ll: (px, py) => [lat0 + py / ky, lon0 + px / kx],
    en(m) { // la position à m mètres du début
      let a = 0, b = n - 1;
      while (b - a > 1) {
        const c = (a + b) >> 1;
        if (ligne.m[c] <= m) a = c;
        else b = c;
      }
      const u = Math.max(0, Math.min(1, (m - ligne.m[a]) / (ligne.m[b] - ligne.m[a] || 1)));
      return { i: a, x: x[a] + u * (x[b] - x[a]), y: y[a] + u * (y[b] - y[a]) };
    },
    cap(m) { // le sens de la marche, en degrés depuis le nord
      const p = this.en(Math.max(0, m - 6)), q = this.en(Math.min(this.long, m + 6));
      return (Math.atan2(q.x - p.x, q.y - p.y) * 180) / Math.PI;
    },
    pres(lon, lat) {
      return this.presXY(...this.xy(lon, lat));
    },
    presXY(px, py) { // le point de la route le plus proche : { m, d }
      let mieux = { d: Infinity, m: 0 };
      for (let i = 1; i < n; i++) {
        const dx = x[i] - x[i - 1], dy = y[i] - y[i - 1];
        const u = Math.max(0, Math.min(1, ((px - x[i - 1]) * dx + (py - y[i - 1]) * dy) / (dx * dx + dy * dy || 1)));
        const d = Math.hypot(px - x[i - 1] - u * dx, py - y[i - 1] - u * dy);
        if (d < mieux.d) mieux = { d, m: ligne.m[i - 1] + u * (ligne.m[i] - ligne.m[i - 1]) };
      }
      return mieux;
    },
  };
}

// la route en rectangles de 400 m : "ouest,sud,est,nord", avec `bord` mètres autour
function routeMorceaux(route, bord) {
  const morceaux = [];
  for (let m = 0; m < route.long; m += 400) {
    const pts = [];
    for (let k = m; k <= Math.min(m + 400, route.long); k += 20) pts.push(route.en(k));
    const [s, o] = route.ll(Math.min(...pts.map((p) => p.x)) - bord, Math.min(...pts.map((p) => p.y)) - bord);
    const [n, e] = route.ll(Math.max(...pts.map((p) => p.x)) + bord, Math.max(...pts.map((p) => p.y)) + bord);
    morceaux.push([o, s, e, n].map((v) => v.toFixed(6)).join(","));
  }
  return morceaux;
}
async function photosChercher(route, tour) {
  const morceaux = routeMorceaux(route, PHOTOS_LARGE);
  const vues = new Map();
  let faits = 0, rates = 0;
  const file = [...morceaux];
  const ouvrier = async () => {
    while (file.length && photos.tour === tour) {
      const bbox = file.shift();
      try {
        const r = await fetch(`${PHOTOS_API}?bbox=${bbox}&limit=300`, { signal: AbortSignal.timeout(30000) });
        if (!r.ok) throw new Error(r.status);
        for (const f of (await r.json()).features || []) vues.set(f.id, f);
      } catch {
        rates++;
      }
      faits++;
      if (photos.tour !== tour) return;
      photos.etat = `Recherche des photos… ${Math.round((faits / morceaux.length) * 100)} %`;
      photosEtat();
    }
  };
  await Promise.all([ouvrier(), ouvrier(), ouvrier()]); // un service public et gratuit : trois demandes à la fois
  if (rates === morceaux.length) throw new Error("Panoramax ne répond pas. Vérifiez la connexion, puis réessayez.");
  photos.partiel = rates;
  return [...vues.values()];
}
function photosTrier(brutes, route) {
  const tranches = new Map();
  for (const f of brutes) {
    const p = f.properties || {}, a = f.assets || {};
    const image = (a.sd || a.hd || {}).href;
    if (!image || !/^https:/.test(image) || !f.geometry || f.geometry.type !== "Point") continue;
    const [lon, lat] = f.geometry.coordinates;
    const { m, d } = route.pres(lon, lat);
    if (d > PHOTOS_LARGE) continue;
    const tout = ((p["pers:interior_orientation"] || {}).field_of_view || 0) >= 350;
    const azimut = p["view:azimuth"];
    const ecart = azimut == null ? 0 : photosAngle(azimut - route.cap(m));
    const auteur = ((f.providers || []).findLast((x) => (x.roles || []).includes("producer")) || {}).name || p["geovisio:producer"] || "auteur inconnu";
    const date = p.datetime ? new Date(p.datetime) : null;
    // la meilleure de la tranche : à 360°, sinon vers l'avant, puis la plus récente
    const note = (tout ? 200 : Math.abs(ecart) < 60 ? 100 : 0) + (date ? date.getFullYear() - 2000 : 0) - d / 10;
    const k = Math.floor(m / PHOTOS_PAS);
    if (!tranches.has(k) || tranches.get(k).note < note) tranches.set(k, { m, lon, lat, image, tout, azimut, ecart, auteur, date, licence: p.license || "", note });
  }
  return [...tranches.values()].sort((a, b) => a.m - b.m);
}

// ---------- les objets : un outil, puis des clics sur la carte ----------
// ligne : début puis fin, du côté de la route où l'on clique ; point : un clic ; gommes à part
const OBJETS = [ // [outil, nom, couleur, façon de le poser, famille, { kind, model } de l'objet de rallye]
  ["parapet", "Muret", "#8e44ad", "ligne", "bord"], ["wall", "Mur", "#a1662f", "ligne", "bord"],
  ["guardrail", "Glissière", "#1a73e8", "ligne", "bord"], ["ditch", "Fossé", "#00a08a", "ligne", "bord"],
  ["wooden_fence", "Clôture en bois", "#c77700", "ligne", "bord"], ["wire_fence", "Grillage", "#5f7d8c", "ligne", "bord"],
  ["rockface", "Rochers", "#8d8d8d", "ligne", "bord"],
  ["broadleaf", "Arbre", "#2e9e4f", "point", "nature"], ["conifer", "Sapin", "#14663a", "point", "nature"],
  ["straw_bale", "Botte de paille", "#e0b000", "point", "nature", { kind: "straw_bale" }], ["straw_bale_standing", "Botte debout", "#c99a00", "point", "nature", { kind: "straw_bale_standing" }],
  ["hay_bale", "Botte enrubannée", "#616161", "point", "nature", { kind: "hay_bale" }], ["hay_bale_standing", "Enrubannée debout", "#424242", "point", "nature", { kind: "hay_bale_standing" }],
  ["spectateurs", "Spectateurs", "#ff4081", "point", "public"], ["tape", "Rubalise", "#e53935", "ligne", "public"],
  ["crowd_barrier_line", "Barrières de foule", "#d81b60", "ligne", "public"], ["plastic_barrier", "Barrière plastique", "#ff8a65", "point", "public", { kind: "plastic_barrier" }],
  ["no_public", "Interdit au public", "#b71c1c", "point", "public", { kind: "no_public" }], ["canopy_tent", "Barnum", "#eceff1", "point", "public", { kind: "canopy_tent" }],
  ["chevron_left", "Chevrons ◄", "#f44336", "point", "virage", { kind: "chevron_left" }], ["chevron_right", "Chevrons ►", "#f44336", "point", "virage", { kind: "chevron_right" }],
  ["bale_left", "Chicane ◄", "#ef5350", "point", "virage", { kind: "bale_left" }], ["bale_right", "Chicane ►", "#ef5350", "point", "virage", { kind: "bale_right" }],
  ["fleche_left", "Flèche ◄", "#fb8c00", "point", "virage", { kind: "junction_arrow", model: "left" }], ["fleche_right", "Flèche ►", "#fb8c00", "point", "virage", { kind: "junction_arrow", model: "right" }],
  ["fleche_straight", "Flèche ▲", "#fb8c00", "point", "virage", { kind: "junction_arrow", model: "straight" }], ["cone", "Cône", "#ff6d00", "point", "virage", { kind: "cone" }],
  ...["50", "100", "150", "200"].map((m) => [`distance_${m}`, `Panneau ${m} m`, "#fafafa", "point", "virage", { kind: "distance_sign", model: m }]),
  ["corner_cut", "Piquet anti-coupe", "#fdd835", "point", "virage", { kind: "corner_cut" }],
  ...[["hatchback", "Compacte"], ["sedan", "Berline"], ["estate", "Break"], ["mpv", "Monospace"], ["suv", "SUV"], ["motorhome", "Camping-car"]].map(([m, nom]) => [`auto_${m}`, nom, "#3f51b5", "point", "vehicules", { kind: "parked_car", model: m }]),
  ["fourgon_cargo", "Fourgon tôlé", "#5c6bc0", "point", "vehicules", { kind: "crew_van", model: "cargo" }], ["fourgon_passenger", "Fourgon vitré", "#5c6bc0", "point", "vehicules", { kind: "crew_van", model: "passenger" }],
  ["tracteur", "Tracteur", "#388e3c", "point", "vehicules", { kind: "recovery_tractor", model: "tractor" }],
  ["ambulance", "Ambulance", "#ff5252", "point", "vehicules", { kind: "ambulance" }], ["intervention_car", "Intervention", "#d32f2f", "point", "vehicules", { kind: "intervention_car" }],
  ["radio_point", "Point radio", "#ffee58", "point", "public", { kind: "radio_point" }], ["medical_point", "Point médical", "#ef9a9a", "point", "public", { kind: "medical_point" }],
  ["dos", "Dos d'âne", "#ffab00", "bosse"], ["bosse", "Grosse bosse", "#ff6f00", "bosse"], ["saut", "Saut", "#d50000", "bosse"],
];
const FAMILLES = [["ensembles", "Ensembles tout prêts"], ["bord", "Murs, clôtures, fossés"], ["nature", "Arbres et bottes"], ["public", "Public et organisation"], ["virage", "Virages et panneaux"], ["vehicules", "Véhicules"]];
// plusieurs objets d'un clic
const ENSEMBLES = [
  ["e-public", "Virage spectateurs", "#ff4081", "ensemble"], ["e-epingle", "Épingle", "#f44336", "ensemble"],
  ["e-chicane", "Chicane", "#ef5350", "ensemble"], ["e-annonce", "Panneaux 150-100-50", "#fafafa", "ensemble"],
  ["e-parking", "Parking", "#3f51b5", "ensemble"],
];
const ENSEMBLES_DIT = {
  "e-public": "cliquez près d'un virage. Public et rubalise à l'extérieur, voitures garées plus loin.",
  "e-epingle": "cliquez près d'un virage. Chevrons à l'extérieur, bottes de paille à l'intérieur.",
  "e-chicane": "cliquez sur une ligne droite, sur la route.",
  "e-annonce": "cliquez près du virage à annoncer.",
  "e-parking": "cliquez à côté de la route, là où garer les véhicules.",
};
// les teintes du jeu, par modèle
const TEINTES = {
  hatchback: ["white", "black", "blue", "red"], sedan: ["white", "gray", "black", "blue", "beige"], estate: ["white", "gray", "black", "blue", "red"],
  mpv: ["white", "black", "blue", "beige", "red"], suv: ["white", "gray", "blue", "red", "beige", "brown", "yellow"], motorhome: ["white", "beige", "gray", "blue"],
  cargo: ["white", "gray", "black", "blue", "red"], passenger: ["white", "gray", "black", "blue", "red"], tractor: ["green", "red", "blue"], tape: ["red", "green"],
};
const TEINTES_NOMS = { white: "Blanc", black: "Noir", blue: "Bleu", red: "Rouge", gray: "Gris", beige: "Beige", brown: "Marron", yellow: "Jaune", green: "Vert" };
const SUR_ROUTE = ["bale_left", "bale_right", "chevron_left", "chevron_right", "cone", "hay_bale", "hay_bale_standing", "straw_bale", "straw_bale_standing"]; // le reste, posé sur la route, serait laissé de côté
const PAR_CONDUITE = ["canopy_tent", "radio_point", "medical_point", "ambulance", "intervention_car", "junction_arrow", "distance_sign", "corner_cut", ...SUR_ROUTE]; // une variante a les siens
// le type de route, sur une portion : largeur en mètres, ou forme du tracé
const ROUTES = [
  ["etroite", "Étroite (3,5 m)", "#00bcd4", 3.5], ["deuxvoies", "Deux voies (6 m)", "#0097a7", 6],
  ["large", "Double voie large (8 m)", "#006064", 8], ["origine", "Largeur d'origine", "#78909c", 0],
  ["sinueuse", "Sinueuse", "#7cb342", "forme"], ["droite", "Toute droite", "#558b2f", "forme"],
];
// le départ et l'arrivée. Il faut 80 m de route avant le départ (10 de marge). Après l'arrivée, l'appli met la zone d'arrêt
// du jeu à 130 m ; plus près du bout, on la pose nous-mêmes, à 25 m du bout (il en faut 15 derrière elle, et 20 avant)
const CHRONO = [["start", "Départ", "#2e7d32", "chrono"], ["finish", "Arrivée", "#c62828", "chrono"]];
const CHRONO_AVANT = 90, CHRONO_APRES = 50, CHRONO_ARRET = 150, CHRONO_BOUT = 25, CHRONO_MIN = 210, CHRONO_LARGE = 4.5; // m
const ROUTES_FONDU = 20; // m pour passer d'une largeur à l'autre
// les bosses voyagent dans les notes du copilote : ces mots, dans cet ordre, disent à bosses.ps1 de soulever la route là
const BOSSES = { dos: ["Bump", "Caution"], bosse: ["OverBump", "Caution"], saut: ["Jump", "Caution"] };
const BOSSES_TAILLE = { dos: "10 cm sur 4 m", bosse: "30 cm sur 10 m", saut: "70 cm sur 20 m" };
const bosseType = (e) => (e.add && !e.severity && !e.delete ? Object.keys(BOSSES).find((k) => BOSSES[k].join() === (e.extras || []).join()) : undefined);
const bossesNettes = (edits) => edits.map(({ index, ...e }) => e);
// les autres notes restent ; les variantes en sens inverse, qui ont leurs propres notes, annoncent les mêmes bosses
async function bossesEcrire(o, liste) {
  const poser = async (variante) => {
    const v = await api("pacenote_view", o.label, variante);
    if (!v.edits) return v;
    const edits = [...bossesNettes(v.edits).filter((e) => !bosseType(e)), ...liste];
    return api("set_pacenote_edits", o.label, edits, v.versions || null, !!v.crests, null, variante);
  };
  const v = await poser(null);
  for (const x of v.variants || []) if (x.reverse) await poser(x.name);
  const ids = new Set(state.file.pacenotes_unsaved || []);
  state.file.pacenotes_unsaved = [...ids.add(o.stage_id)];
  updateSave();
  return v;
}
async function bossesSuivre(o) { // après l'ajout d'un sens inverse
  const v = await api("pacenote_view", o.label, null);
  const liste = bossesNettes(v.edits || []).filter(bosseType);
  if (liste.length && (v.variants || []).some((x) => x.reverse)) await bossesEcrire(o, liste);
}
const OBJETS_GOMMES = [["gomme", "Effacer un objet"], ["portion", "Effacer une portion"]];
const OBJETS_PRES = 40; // m de la route au plus pour une ligne
const objets = { famille: null, teintes: {}, section: null, tailles: {}, touche: null, onglet: "objets", outil: null, debut: null, rally: null, arbres: [], passe: [], fond: null, apercu: L.layerGroup().addTo(map), rendu: null, bas: null, occupe: false };
const objetsFiche = (id) => OBJETS.find((x) => x[0] === id) || ROUTES.find((x) => x[0] === id) || PEINDRE.find((x) => x[0] === id) || CHRONO.find((x) => x[0] === id) || SOLS.find((x) => x[0] === id) || PROLONGER.find((x) => x[0] === id) || ENSEMBLES.find((x) => x[0] === id) || PLATS.find((x) => x[0] === id);
const objetsPeindre = (id) => PEINDRE.some((x) => x[0] === id);
const objetsPlat = (id) => PLATS.some((x) => x[0] === id);
const objetsRoute = (id) => ROUTES.some((x) => x[0] === id) || objetsPeindre(id) || objetsPlat(id) || objetsSol(id); // toute la chaussée, pas un côté
const objetsCaches = () => [layers.overview, layers.route, layers.marks, layers.side, layers.variant, fetchLayer];

async function objetsOuvrir() {
  const o = rapideSpeciale();
  if (state.route3d) setRouteView("");
  if (state.stage !== o) await selectStage(o);
  let vue = await api("roadside_view", o.label);
  if (!vue.built) throw new Error("Générez d'abord cette spéciale.");
  const garder = photos.change && photos.pour === o.stage_id && objets.ligne; // une route changée, pas encore regénérée
  if (!vue.runs) vue = await api("roadside_generate", o.label, RAPIDE_BORDS); // sinon le premier objet effacerait les autres
  const [rallye, plantes, notes_] = await Promise.all([api("rally_view", o.label), api("planting", o.label), api("pacenote_view", o.label, null)]);
  photos.tour++;
  if (!garder) await routeLire(o, vue);
  routeVue(vue);
  Object.assign(photos, { liste: [], i: 0, m: 0, etat: "", partiel: 0, change: photos.change && photos.pour === o.stage_id, pour: o.stage_id, ouvertes: false });
  Object.assign(objets, { outil: null, debut: null, rally: rallye, arbres: plantes.trees, notes: notes_, passe: [], decor: await decorLire(o, notes_) });
  if (!objets.rendu) objets.rendu = L.canvas({ pane: "photos", padding: 0.3 });
  objets.caches = objetsCaches().filter((l) => map.hasLayer(l)); // le tracé épais cache la route
  objets.caches.forEach((l) => map.removeLayer(l));
  if (baseName === "OpenStreetMap") {
    objets.fond = baseName;
    nextBase(); // la photo aérienne : on y voit où sont les murs
  }
  rapide.vue = "photos";
  rapideDessiner();
  photosMontrer();
  // près de la route : la vue reste ; sinon, au départ
  const c = map.getCenter();
  if (map.getZoom() < 17 || photos.route.pres(c.lng, c.lat).d > 300) {
    const p = photos.route.en(Math.min(150, photos.route.long / 2));
    map.setView(photos.route.ll(p.x, p.y), 18, { animate: false });
  }
}
function photosFermer() {
  photos.tour++;
  photosBoite.hidden = true;
  photos.couche.clearLayers();
  objets.apercu.clearLayers();
  poignees.clearLayers();
  objetsChoisir(null, false);
  if (rapide.vue !== "photos") return;
  (objets.caches || []).forEach((l) => l.addTo(map));
  if (objets.fond && baseName !== objets.fond) setBase(objets.fond);
  objets.fond = null;
}
async function photosCharger() {
  const { route } = photos;
  const tour = ++photos.tour;
  Object.assign(photos, { ouvertes: true, etat: "Recherche des photos…" });
  rapideDessiner();
  try {
    const brutes = await photosChercher(route, tour);
    if (photos.tour !== tour) return;
    photos.liste = photosTrier(brutes, route);
    photos.etat = photos.liste.length ? "" : "Pas encore de photo libre sur cette route.";
  } catch (e) {
    if (photos.tour !== tour) return;
    photos.etat = e.message;
  }
  const c = map.getCenter(), { m } = route.pres(c.lng, c.lat); // la photo la plus proche de ce qu'on regarde
  photosAller(photos.liste.reduce((a, p, i) => (Math.abs(p.m - m) < Math.abs(photos.liste[a].m - m) ? i : a), 0));
}
const photosBruts = () =>
  photos.vue.runs.map((r) => Object.fromEntries(["kind", "side", "start", "end", "depth_m", "finish", "offset_m", "color", "poles"].filter((k) => r[k] != null).map((k) => [k, r[k]])));

// une modification : `quoi` runs, rally ou arbres, avec sa liste entière ; l'ancienne est gardée pour Annuler
async function objetsEcrire(quoi, liste, garder = true) {
  if (objets.occupe) return;
  objets.occupe = true;
  const o = rapideSpeciale();
  const avant = quoi === "runs" ? photosBruts() : quoi === "rally" ? objets.rally.objects : quoi === "bosses" ? objetsBosses() : quoi === "route" ? routeCopie() : quoi === "lignes" ? lignesDepuis(objets.notes).portions : quoi === "plat" ? platDepuis(objets.notes) : quoi === "chrono" ? o.marks.map(chronoRepere) : quoi === "sols" ? { marks: o.marks.map(chronoRepere), choix: rapide.options.revetement } : quoi === "prolonge" ? { ligne: routeCopie(), marks: o.marks.map(chronoRepere) } : quoi === "bords" ? { runs: photosBruts(), tailles: taillesDepuis(objets.notes) } : quoi === "decor" ? { config: objets.decor.config, sol: objets.decor.sol, densite: objets.decor.densite } : objets.arbres;
  try {
    if (quoi === "runs") routeVue(await api("set_roadside_runs", o.label, liste));
    else if (quoi === "bords") {
      if (liste.runs) routeVue(await api("set_roadside_runs", o.label, liste.runs));
      if (liste.tailles && JSON.stringify(liste.tailles) !== JSON.stringify(avant.tailles)) objets.notes = await taillesPoser(o, liste.tailles);
    } else if (quoi === "decor") await decorPoser(o, liste);
    else if (quoi === "route") await routeEcrire(o, liste);
    else if (quoi === "rally") objets.rally = await api("set_rally", o.label, { enabled: true, objects: liste });
    else if (quoi === "lignes") objets.notes = await lignesPoser(o, rapide.options.lignes, liste, lignesReperes());
    else if (quoi === "plat") objets.notes = await platPoser(o, liste);
    else if (quoi === "chrono") {
      await api("set_marks", o.label, liste);
      Object.assign(o, await api("outline", o.label));
      rapide.chrono = o.stage_id;
      updateSave();
    } else if (quoi === "sols") {
      await api("set_marks", o.label, liste.marks);
      Object.assign(o, await api("outline", o.label));
      rapide.options.revetement = liste.choix || rapideLireRevetement(o); // sinon « Modifier » remettrait l'ancien partout
      updateSave();
    } else if (quoi === "prolonge") {
      await api("set_line", o.label, liste.ligne.trace);
      await api("set_marks", o.label, liste.marks);
      objets.ligne = liste.ligne;
      Object.assign(o, await api("outline", o.label));
      const { start = [], end = [] } = liste.ligne.ajouts || {}, l = photos.vue.line, n = l.lon.length - 1;
      rapide.chrono = o.stage_id;
      rapide.prolonge = start.length || end.length ? { id: o.stage_id, de: [l.lon[0], l.lat[0]], vers: [l.lon[n], l.lat[n]], start: !!start.length, end: !!end.length, ajouts: liste.ligne.ajouts } : null;
      updateSave();
    } else if (quoi === "bosses") objets.notes = await bossesEcrire(o, liste);
    else objets.arbres = (await api("set_planting", o.label, liste)).trees;
    if (garder) objets.passe.push([quoi, avant]);
    photos.change = true;
    terrain.markUnsaved(o);
  } finally {
    objets.occupe = false;
    objetsAide();
    photosMontrer();
  }
}
// ---------- les objets du rallye ----------
const VEHICULES = ["parked_car", "crew_van", "recovery_tractor", "ambulance", "intervention_car"];
const rallyeRond = (a) => (Math.round((((a % 360) + 360) % 360) * 10) / 10) % 360;
// la fiche d'un objet déjà posé
const rallyeFiche = (x) => (x.kind === "spectator" ? objetsFiche("spectateurs") : x.kind === "tape" ? objetsFiche("tape") : OBJETS.find((o) => o[5] && o[5].kind === x.kind && (!o[5].model || !x.model || o[5].model === x.model)));
// comme l'appli : un véhicule dans le sens de la route, un panneau face au pilote, l'interdiction vers le public
function rallyeCap(kind, cap, cote) {
  const dehors = cap + (cote === "left" ? -90 : 90);
  if (VEHICULES.includes(kind) || kind === "canopy_tent") return rallyeRond(cap);
  return rallyeRond(kind === "no_public" || kind === "plastic_barrier" ? dehors : cap + 180);
}
// déplacer le départ replace les panneaux de l'appli ; ceux posés à la main se reconnaissent à leurs derniers chiffres
// (un 7 au bout de la position, à 5 cm près, et du cap), et restent
const RALLYE_REPLACES = ["canopy_tent", "radio_point", "medical_point", "ambulance", "intervention_car"];
function rallyeMarquer(x) {
  if (!RALLYE_REPLACES.includes(x.kind)) return x.at ? { ...x, at: x.at.map((v) => +v.toFixed(7)) } : { ...x, line: x.line.map((p) => p.map((v) => +v.toFixed(7))) };
  return { ...x, at: x.at.map((v) => +(Math.round(v * 1e6) / 1e6 + 7e-7).toFixed(7)), heading: rallyeRond(Math.floor(x.heading) + 0.7) };
}
const rallyeAMoi = (x) => RALLYE_REPLACES.includes(x.kind) && [x.at[0] * 1e7, x.at[1] * 1e7, x.heading * 10].every((v) => ((Math.round(v) % 10) + 10) % 10 === 7);
function rallyePoser(kind, model, lat, lon, heading, teinte) {
  const choix = TEINTES[model];
  // sans teinte choisie, une au hasard : un parking n'est pas d'une seule couleur
  const color = choix ? (choix.includes(teinte) ? teinte : choix[Math.floor(Math.random() * choix.length)]) : null;
  return rallyeMarquer({ kind, at: [lon, lat], heading: rallyeRond(heading), ...(model ? { model } : {}), ...(color ? { color } : {}) });
}
// le virage le plus serré autour d'un point : { m, droite, tourne (degrés sur 30 m) }
function ensembleVirage(m) {
  const r = photos.route;
  let mieux = { m, tourne: 0, droite: true };
  for (let x = Math.max(15, m - 50); x <= Math.min(r.long - 15, m + 50); x += 2) {
    let a = 0; // par petits pas : une épingle tourne de plus de 180 degrés
    for (let d = -15; d < 15; d += 3) a += photosAngle(r.cap(x + d + 3) - r.cap(x + d));
    if (Math.abs(a) > mieux.tourne + 0.5) mieux = { m: x, tourne: Math.abs(a), droite: a > 0 };
  }
  return mieux;
}
async function ensemblePoser(id, v, at) {
  const r = photos.route, l = photos.vue.line, out = [], liste = objets.rally.objects;
  const dans = (m) => Math.max(1, Math.min(r.long - 1, m));
  const bord = (kind, model, m, cote, ecart, cap = null) => {
    const [la, lo] = objetsBord(cote, dans(m), dans(m), ecart)[0];
    // dans des lacets, l'accotement d'un virage peut être la route du suivant ; et rien l'un dans l'autre
    const roule = VEHICULES.includes(kind), pres = roule ? 5.8 : 0.9;
    if (ecart > 0 && id !== "e-chicane" && objetsOu(L.latLng(la, lo)).bord < Math.min(ecart, roule ? 2 : 1) - 0.4) return false;
    if ([...liste, ...out].some((x) => x.at && ignLoin(x.at, [lo, la]) < (VEHICULES.includes(x.kind) ? (roule ? 5.8 : 3) : roule ? 3 : pres))) return false;
    return out.push(rallyePoser(kind, model, la, lo, cap ?? rallyeCap(kind, r.cap(dans(m)), cote)));
  };
  if (id === "e-parking") {
    if (v.bord < 3) return objetsAide("Trop près de la route : cliquez à 3 m du bord au moins.");
    if (v.m < 20 || v.m > r.long - 20) return objetsAide("Trop près du bout de la route.");
    ["motorhome", "suv", "estate", "hatchback", "sedan"].forEach((m, k) => bord("parked_car", m, v.m + (k - 2) * 7.5, v.cote, v.bord));
    if (!out.length) return objetsAide("Pas la place ici : cliquez ailleurs.");
    return objetsEcrire("rally", [...liste, ...out]);
  }
  if (v.d > 60) return objetsAide("Trop loin : cliquez plus près de la route.");
  if (id === "e-chicane") {
    if (v.m < 40 || v.m > r.long - 40) return objetsAide("Trop près du bout de la route.");
    const { start_m, finish_m } = chronoLire();
    if ((start_m != null && v.m < start_m + 60) || (finish_m != null && v.m > finish_m - 30)) return objetsAide("Trop près du départ ou de l'arrivée.");
    if (Math.abs(photosAngle(r.cap(v.m + 30) - r.cap(v.m - 30))) > 25) return objetsAide("La route tourne trop ici : une chicane se pose en ligne droite.");
    const PASSAGE = 3.6, BOTTE = 1.6, rangs = [[-16, "right"], [0, "left"], [16, "right"]];
    const large = (m) => { const { i } = r.en(m); return l.left_m[i] + l.right_m[i]; };
    const etroit = Math.min(...rangs.map(([d]) => large(v.m + d)));
    if (etroit < PASSAGE + BOTTE - 0.3) return objetsAide(`Route trop étroite ici (${etroit.toFixed(1).replace(".", ",")} m) : il en faut 5. Élargissez-la d'abord, ou allez ailleurs.`);
    for (const [d, cote] of rangs) {
      const m = v.m + d, n = Math.max(1, Math.floor((large(m) - PASSAGE + 0.3) / BOTTE));
      // une de plus sur l'accotement, pour qu'on ne la contourne pas ; ses chevrons montrent le passage
      for (let k = -1; k < n; k++) bord(cote === "right" ? "bale_left" : "bale_right", null, m, cote, -(k + 0.5) * BOTTE);
    }
    return objetsEcrire("rally", [...liste, ...out]);
  }
  const c = ensembleVirage(v.m), dehors = c.droite ? "left" : "right", dedans = c.droite ? "right" : "left";
  if (c.tourne < (id === "e-epingle" ? 25 : 10)) return objetsAide(id === "e-epingle" ? "Pas de virage assez serré ici : cliquez plus près d'une épingle." : "Pas de virage ici : cliquez plus près d'un virage.");
  if (id === "e-epingle") {
    for (const d of [-16, -8, 0, 8, 16]) bord(c.droite ? "chevron_right" : "chevron_left", null, c.m + d, dehors, 1.2);
    for (const d of [-3, 0, 3]) bord("straw_bale", null, c.m + d, dedans, 1.2);
  } else if (id === "e-annonce") {
    const cotes = [150, 100, 50].filter((d) => c.m - d > 5);
    if (!cotes.length) return objetsAide("Trop près du début de la route.");
    for (const d of cotes) bord("distance_sign", String(d), c.m - d, "right", 1);
  } else {
    let groupe = Math.max(0, ...liste.map((x) => x.group || 0));
    for (const d of [-14, 14]) {
      const m = dans(c.m + d), [la, lo] = objetsBord(dehors, m, m, 9)[0];
      if (objetsOu(L.latLng(la, lo)).bord < 7) continue; // trop près d'une autre partie de la route
      out.push(...rally.makeGroup([+lo.toFixed(7), +la.toFixed(7)], rallyeRond(r.cap(m) + (dehors === "left" ? 90 : -90)), 10, ++groupe, rally.newSeed()));
    }
    bord("no_public", null, c.m, dehors, 4);
    // les voitures plus loin, au premier endroit à peu près droit
    const autos = ["suv", "estate", "hatchback"];
    for (let m = c.m + 35; autos.length && m < Math.min(r.long - 20, c.m + 130); m += 7.5)
      if (Math.abs(photosAngle(r.cap(m + 6) - r.cap(m - 6))) < 15 && bord("parked_car", autos[0], m, dehors, 4)) autos.shift();
    if (!out.length) return objetsAide("Pas la place autour de ce virage : essayez-en un autre.");
  }
  return objetsEcrire("rally", [...liste, ...out]);
}
// déplacer ou tourner ce qui est posé : un groupe de spectateurs suit en entier
const rallyeMembres = (x) => objets.rally.objects.filter((y) => (x.group ? y.group === x.group : y === x));
const rallyeTous = (x) => (rallyeMembres(x).length ? rallyeMembres(x) : [x]); // juste changé : l'ancien, le temps de le retrouver
function rallyeCentre(x) {
  const pts = rallyeTous(x).flatMap((y) => y.line || [y.at]);
  return [0, 1].map((k) => (Math.min(...pts.map((p) => p[k])) + Math.max(...pts.map((p) => p[k]))) / 2);
}
async function rallyeChanger(x, faire) {
  const membres = rallyeMembres(x), neufs = faire(membres).map(rallyeMarquer);
  const k = objets.rally.objects.indexOf(x);
  await objetsEcrire("rally", objets.rally.objects.map((y) => (membres.includes(y) ? neufs[membres.indexOf(y)] : y)));
  if (objets.touche) objets.touche.quoi = { rallye: objets.rally.objects[k] };
  photosMontrer();
}
const rallyeTourner = (de) => rallyeChanger(objets.touche.quoi.rallye, (l) => rally.turnedGroup(l, rallyeCentre(objets.touche.quoi.rallye), de));
// ---------- la qualité du décor et le sol ----------
const QUALITES = [ // herbe (m du bord, densité), arbres et maisons proches, arbres lointains, herbes hautes dans les champs
  ["eco", "Petite connexion (moins à télécharger)", { ground_cover: true, grass_density: "sparse", cover_band_m: 6, max_distance_m: 30, far_trees_m: 0, fill_green_fields: false, fill_ripe_fields: false }],
  ["leger", "Léger (PC modeste)", { ground_cover: true, grass_density: "sparse", cover_band_m: 6, max_distance_m: 30, far_trees_m: 100, fill_green_fields: false, fill_ripe_fields: false }],
  ["normal", "Normal", { ground_cover: true, grass_density: "normal", cover_band_m: 12, max_distance_m: 60, far_trees_m: 100, fill_green_fields: true, fill_ripe_fields: true }],
  ["beau", "Beau (plus lourd)", { ground_cover: true, grass_density: "dense", cover_band_m: 25, max_distance_m: 100, far_trees_m: 240, fill_green_fields: true, fill_ripe_fields: true }],
];
const SOLS_ASPECT = [
  ["auto", "Selon la région (herbe sèche dans la moitié sud)"], ["ete", "Herbe sèche d'été"], ["photo", "Photo aérienne réelle"], ["alsace", "Textures du jeu : Alsace"],
  ["monte_carlo", "Textures du jeu : Monte-Carlo"], ["greece", "Textures du jeu : Grèce"], ["wales", "Textures du jeu : pays de Galles"],
];
async function qualiteLire(o) {
  const { config } = await api("scenery", o.label);
  const q = QUALITES.find(([, , c]) => Object.entries(c).every(([k, v]) => config[k] === v));
  return q ? q[0] : "garder";
}
// vrai si quelque chose a changé
async function qualiteEcrire(o, id) {
  if (id === "garder" || (await qualiteLire(o)) === id) return false;
  await api("set_scenery", o.label, QUALITES.find((x) => x[0] === id)[2]);
  return true;
}
async function solEcrire(o, choix) {
  if (choix === "garder") return;
  const sol = await api("native_ground", o.label);
  if (!sol.file) return;
  if (choix === "photo") {
    if (sol.config.enabled) await api("set_native_ground", o.label, { enabled: false });
    return;
  }
  const seche = choix === "ete" || (choix === "auto" && state.file.location && state.file.location.country === "FR" && o.trace[Math.floor(o.trace.length / 2)][1] < 46.6);
  if (choix === "ete") choix = "auto";
  const style = choix === "auto" ? RAPIDE_SOLS[rapideMidi(o) ? "mediterranean" : ""] || sol.style_here : choix;
  if (!sol.config.enabled) await api("set_native_ground", o.label, { enabled: true });
  if (sol.style !== style && sol.styles.includes(style)) await api("set_native_ground", o.label, { style });
  if (seche) await api("set_native_ground", o.label, { grass: "dry" });
  await solTalus(o);
}
// les pentes : l'appli y met de la roche claire triangle par triangle, en dents de scie, sur une terre orange. Ici, de la
// terre brune, et de la roche brune seulement sur les vraies parois
async function solTalus(o) {
  const { config: c, file } = await api("native_ground", o.label);
  if (!file || !c.enabled) return;
  const x = c.rock_slope_deg === 55 ? { rock_slope_deg: 70 } : {};
  if (c.grass === "dry" && c.dirt === "mud") Object.assign(x, { dirt: "soil", rock: "lichen" });
  if (Object.keys(x).length) await api("set_native_ground", o.label, x);
}
// ---------- l'onglet Décor ----------
const DECOR_CLES = ["enabled", "trees", "buildings", "ground_cover", "grass_density", "cover_band_m", "max_distance_m", "far_trees_m", "palette", "fill_green_fields", "fill_ripe_fields"];
const ARBRES_NOM = "Arbres (mode simple)";
const DENSITES = [["0", "Aucun"], ["0.25", "Très peu (un quart)"], ["0.5", "Peu (la moitié)"], ["0.75", "Un peu moins (trois quarts)"], ["1", "Comme en vrai"], ["1.25", "Un peu plus (+25 %)"], ["1.5", "Plus (+50 %)"], ["2", "Deux fois plus"]];
const HERBES = [["aucune", "Aucune (ni buissons ni pierres)"], ["sparse", "Peu"], ["normal", "Normale"], ["dense", "Dense"]];
function densiteDepuis(notes) {
  const v = ((notes.versions || {}).others || []).find((x) => x.name === ARBRES_NOM);
  return v ? v.edits[0].at[0] : 1;
}
const SOL_CLES = ["enabled", "grass", "dirt", "rock", "verge"];
async function decorLire(o, notes) {
  const [d, sol] = await Promise.all([api("scenery", o.label), api("native_ground", o.label)]);
  const prendre = (x, cles) => Object.fromEntries(cles.filter((k) => k in x).map((k) => [k, x[k]]));
  return { config: prendre(d.config, DECOR_CLES), support: d.support, sol: prendre(sol.config, SOL_CLES), aspect: !sol.config.enabled ? "photo" : sol.style === "custom" && sol.config.grass === "dry" ? "ete" : sol.style, densite: densiteDepuis(notes), toits: maisonsDepuis(notes), habite: maisonsHabite(notes), essences: foretDepuis(notes), paysage: paysageDepuis(notes), details: detailsDepuis(notes) };
}
async function decorPoser(o, { config, sol, densite, toits, habite, essences, paysage, details }) {
  const avant = objets.decor;
  const change = Object.fromEntries(Object.entries(config || {}).filter(([k, v]) => avant.config[k] !== v));
  if (Object.keys(change).length) await api("set_scenery", o.label, change);
  if (typeof sol === "string") await solEcrire(o, sol);
  else if (sol) await api("set_native_ground", o.label, sol);
  if (densite != null && densite !== avant.densite)
    objets.notes = await versionPoser(o, ARBRES_NOM, densite === 1 ? null : [{ at: [densite, 0] }, ...lignesReperes().map((at) => ({ at, delete: true }))]);
  if (essences != null && essences !== avant.essences) {
    const n = await foretPoser(o, essences);
    if (n) objets.notes = n;
  }
  if ((toits != null && toits !== avant.toits) || (habite != null && habite !== avant.habite)) {
    const n = await maisonsPoser(o, toits, habite);
    if (n) objets.notes = n;
  }
  if ((paysage != null && paysage !== avant.paysage) || (details != null && details !== avant.details) || "max_distance_m" in change || "buildings" in change || "enabled" in change) {
    const n = await paysagePoser(o, paysage == null ? avant.paysage : paysage, details == null ? avant.details : details);
    if (n) objets.notes = n;
  }
  if (Object.keys(change).length || (densite != null && densite !== avant.densite)) rapide.decor = o.stage_id;
  objets.decor = await decorLire(o, objets.notes);
}
// les arbres en plus : à côté des vrais, un peu plus petits. Ils se reconnaissent au 3 qui finit leur position et leur hauteur
const arbreAjoute = (t) => t.height >= 3 && [t.at[0] * 1e7, t.at[1] * 1e7, t.height * 10].every((v) => ((Math.round(v) % 10) + 10) % 10 === 3);
const ARBRES_PLUS = { loin: 60, pres: 2, pas: 2.5 }; // m du bord ; m entre deux troncs
async function arbresDenses(o) {
  const densite = densiteDepuis(await api("pacenote_view", o.label, null).catch(() => ({})));
  const deja = await api("planting", o.label), miens = deja.trees.filter((t) => !arbreAjoute(t));
  const plants = [];
  let voulus = 0;
  if (densite > 1) {
    const [vue, decor] = await Promise.all([api("roadside_view", o.label), api("scenery_view", o.label)]);
    if (!vue.built) return;
    const route = photosRoute(vue.line), pas = ARBRES_PLUS.pas;
    const case_ = (x, y) => `${Math.floor(x / pas)},${Math.floor(y / pas)}`;
    const pris = new Map();
    const prendre = (x, y) => pris.set(case_(x, y), [...(pris.get(case_(x, y)) || []), [x, y]]);
    const libre = (x, y) => [-1, 0, 1].every((i) => [-1, 0, 1].every((j) => (pris.get(case_(x + i * pas, y + j * pas)) || []).every((p) => Math.hypot(p[0] - x, p[1] - y) >= pas)));
    miens.forEach((t) => prendre(...route.xy(...t.at)));
    const vrais = decor.trees.map(([lon, lat, h, kind]) => ({ p: route.xy(lon, lat), h, kind }));
    vrais.forEach((t) => prendre(...t.p));
    const maisons = decor.buildings.map((a) => a.map(([lon, lat]) => route.xy(lon, lat)));
    const boites = maisons.map((a) => [0, 1].flatMap((k) => [Math.min(...a.map((p) => p[k])) - 2, Math.max(...a.map((p) => p[k])) + 2]));
    let graine = 7;
    const hasard = () => ((graine = (graine * 16807) % 2147483647) - 1) / 2147483646;
    for (const t of vrais) {
      const bord = reelPlace(route, vue.line, { x: t.p[0], y: t.p[1] }).bord;
      if (bord > ARBRES_PLUS.loin || hasard() >= densite - 1) continue;
      voulus++;
      for (let essai = 0; essai < 8; essai++) {
        const a = hasard() * 2 * Math.PI, d = pas + hasard() * 3.5, x = t.p[0] + d * Math.cos(a), y = t.p[1] + d * Math.sin(a);
        const h = Math.max(3.3, Math.min(39.3, Math.floor(t.h * (0.7 + 0.3 * hasard())) + 0.3));
        const v = reelPlace(route, vue.line, { x, y });
        if (v.bord < ARBRES_PLUS.pres + 0.12 * h || !libre(x, y) || boites.some((b) => x > b[0] && x < b[1] && y > b[2] && y < b[3])) continue;
        prendre(x, y);
        const [lat, lon] = route.ll(x, y), fin = (c) => +(Math.round(c * 1e6) / 1e6 + 3e-7).toFixed(7);
        plants.push({ bord: v.bord, at: [lon, lat].map((c) => (c < 0 ? -fin(-c) : fin(c))), kind: t.kind === "conifer" ? "conifer" : "broadleaf", height: h });
        break;
      }
    }
  }
  const garde = plants.sort((a, b) => a.bord - b.bord).slice(0, Math.max(0, deja.most - 100 - miens.length)).map(({ bord, ...t }) => t);
  if (garde.length || miens.length !== deja.trees.length) await api("set_planting", o.label, [...miens, ...garde]);
  if (garde.length) rapide.infos.push(`${garde.length} arbres ajoutés à côté des vrais${garde.length < plants.length ? `, les plus proches de la route : l'appli en accepte ${deja.most} au plus` : ""}.`);
  else if (densite > 1) rapide.infos.push("Aucun arbre ajouté : l'appli n'en a pas trouvé de vrais près de cette route.");
}
function decorVue() {
  const { config: c, support, aspect, densite, toits, habite, essences, paysage, details } = objets.decor, box = [];
  const poser = (x) => rapideOser(async () => {
    await objetsEcrire("decor", x);
    rapideDessiner();
  })();
  const choisir = (nom, liste, valeur, faire) => {
    const s = el("select", {}, ...liste.map(([value, textContent]) => el("option", { value, textContent })));
    if (!liste.some((x) => x[0] === valeur)) s.prepend(el("option", { value: valeur, textContent: "Mes réglages" }));
    s.value = valeur;
    s.onchange = () => faire(s.value);
    return el("label", { className: "rapide-champ" }, nom, s);
  };
  const cocher = (nom, oui, faire) => {
    const i = el("input", { type: "checkbox", checked: oui });
    i.onchange = () => faire(i.checked);
    return el("label", { className: "rapide-case" }, i, ` ${nom}`);
  };
  const metres = (l, v) => [...new Set([...l, v])].sort((a, b) => a - b).map((m) => [String(m), m ? `${m} m de la route` : "Aucun"]);
  if (support && !support.trees) box.push(rtexte("Pas de relevé précis du terrain ici : l'appli ne peut pas trouver les vrais arbres. Vous pouvez en planter dans Objets.", "muted small"));
  const q = QUALITES.find(([, , k]) => Object.entries(k).every(([x, v]) => c[x] === v));
  box.push(cocher("Arbres, maisons et herbe", c.enabled, (enabled) => poser({ config: { enabled } })));
  if (c.enabled)
    box.push(
      choisir("Qualité (règle tout d'un coup)", QUALITES, q ? q[0] : "perso", (id) => poser({ config: QUALITES.find((x) => x[0] === id)[2] })),
      el("h4", { textContent: "Arbres" }),
      choisir("Quantité", DENSITES, c.trees ? String(densite) : "0", (v) => poser(v === "0" ? { config: { trees: false } } : { config: { trees: true }, densite: +v })),
      choisir("Arbres lointains jusqu'à", metres([0, 100, 150, 200, 240], c.far_trees_m), String(c.far_trees_m), (v) => poser({ config: { far_trees_m: +v } })),
      ...(c.trees ? [choisir("Essences", [["auto", "Vraies essences (carte des forêts, France)"], ["non", "Comme dans l'appli"]], essences, (v) => poser({ essences: v }))] : []),
      el("h4", { textContent: "Herbe, buissons et pierres" }),
      choisir("Quantité", HERBES, c.ground_cover ? c.grass_density : "aucune", (v) => poser({ config: v === "aucune" ? { ground_cover: false } : { ground_cover: true, grass_density: v } })),
      ...(c.ground_cover ? [choisir("Jusqu'à", metres([6, 12, 25, 50], c.cover_band_m), String(c.cover_band_m), (v) => poser({ config: { cover_band_m: +v } })),
        cocher("Herbes hautes dans les champs et les prés", c.fill_green_fields && c.fill_ripe_fields, (v) => poser({ config: { fill_green_fields: v, fill_ripe_fields: v } }))] : []),
      el("h4", { textContent: "Maisons" }),
      cocher("Placer les vraies maisons", c.buildings, (buildings) => poser({ config: { buildings } })),
      ...(c.buildings ? [choisir("Façades et toits", MAISONS_TOITS, toits, (v) => poser({ toits: v }))] : []),
      cocher("Bord de route habité, inventé près des vraies maisons : murets, poteaux, voitures garées, bornes, herbes sèches", habite, (v) => poser({ habite: v })),
      choisir("Arbres proches et maisons jusqu'à", metres([15, 30, 60, 100, 150, 250], c.max_distance_m), String(c.max_distance_m), (v) => poser({ config: { max_distance_m: +v } })),
      choisir("Style des maisons et des arbres", [["auto", "Selon le pays"], ...RAPIDE_REGIONS.slice(1)], c.palette, (palette) => poser({ config: { palette } })));
  box.push(
    el("h4", { textContent: "Détails en plus" }),
    choisir("Quantité", DETAILS, String(details), (v) => poser({ details: +v })),
    rtexte(`${paysageFrance() ? "Vrais bois et vrais champs sur les collines, " : ""}rochers et buissons dans les talus, feuilles et pierres au bord de la route, volets et gouttières. Dans le jeu seulement, pas dans la vue 3D.`, "muted small"));
  if (paysageFrance())
    box.push(
      el("h4", { textContent: "Paysage au loin" }),
      choisir("Routes et bâtiments jusqu'à", PAYSAGE_LOIN, String(paysage), (v) => poser({ paysage: +v })),
      rtexte("Les vrais bâtiments et les vraies routes de l'IGN, plus loin que ceux du bord de route. Ils apparaissent dans le jeu, pas dans la vue 3D.", "muted small"));
  box.push(el("h4", { textContent: "Sol" }), choisir("Aspect", SOLS_ASPECT.slice(1), aspect, (v) => poser({ sol: v })));
  const lourd = c.enabled && (c.grass_density === "dense" || c.cover_band_m > 25 || c.max_distance_m > 100 || densite > 1.25 || paysage > 1000 || details > 1);
  box.push(rtexte(`${lourd ? "Réglages lourds : le jeu peut ralentir. " : ""}Le décor change après « Appliquer et regénérer ».${densite < 1 && c.trees ? " La vue 3D montre encore tous les arbres : ils sont enlevés à l'installation." : ""}`, "muted small"));
  return box;
}
// ---------- prolonger la route ----------
// un clic plus loin que la route : elle y va par les vraies routes, depuis son bout le plus proche. La partie ajoutée n'a
// ni bords ni objets tant que la spéciale n'est pas regénérée ; `ajouts` la garde à part de la route mesurée.
const PROLONGER = [["prolonger", "Prolonger la route", "#00897b", "prolonge"]];
const PROLONGER_MAX = 3000; // m par clic
const PROLONGER_BOUTS = { start: 100, finish: 160 }; // m entre le bout du tracé et le départ, l'arrivée
const prolongeLong = (pts) => pts.slice(1).reduce((t, p, i) => t + ignLoin(pts[i], p), 0);
const prolongeAjouts = () => (objets.ligne && objets.ligne.ajouts) || { start: [], end: [] };
// les m ajoutés à un bout
function prolongePlus(bout) {
  const t = objets.ligne.trace, n = prolongeAjouts()[bout].length;
  return n ? prolongeLong(bout === "end" ? t.slice(-n - 1) : t.slice(0, n + 1)) : 0;
}
function prolongeBout(at) {
  const t = objets.ligne.trace, p = [at.lng, at.lat];
  return ignLoin(p, t[0]) < ignLoin(p, t.at(-1)) ? "start" : "end";
}
// le point à `m` mètres d'un bout du tracé
function prolongeA(trace, bout, m) {
  const pts = bout === "end" ? [...trace].reverse() : trace;
  for (let i = 1; i < pts.length; i++) {
    const d = ignLoin(pts[i - 1], pts[i]);
    if (m <= d) return pts[i - 1].map((v, k) => +(v + (m / (d || 1)) * (pts[i][k] - v)).toFixed(7));
    m -= d;
  }
  return pts.at(-1);
}
async function prolonger(at) {
  const o = rapideSpeciale(), ligne = objets.ligne, trace = ligne.trace, p = [+at.lng.toFixed(7), +at.lat.toFixed(7)];
  if (trace.some((q) => ignLoin(p, q) < 20) || objetsOu(at).d < 20) return objetsAide("Cliquez plus loin que le bout de la route, là où elle doit aller.");
  const bout = prolongeBout(at), fin = bout === "end", tip = fin ? trace.at(-1) : trace[0];
  const trop = `Trop loin en une fois : cliquez à moins de ${PROLONGER_MAX / 1000} km du bout, puis recommencez.`;
  if (ignLoin(p, tip) > PROLONGER_MAX) return objetsAide(trop);
  if (objets.occupe) return;
  objets.occupe = true;
  objetsAide("Recherche de la route…");
  let t;
  try {
    t = fin ? await api("draw_leg", tip, p, true) : await api("draw_leg", p, tip, true);
  } finally {
    objets.occupe = false;
    objetsAide();
  }
  if (!t.on_roads) return objetsAide("Aucune route trouvée jusque-là : cliquez sur une route ou un chemin.");
  // du bout vers le clic, sans les points collés au bout (ils feraient un aller-retour)
  let neuf = (fin ? t.coords : [...t.coords].reverse()).map((c) => [c[0], c[1]]);
  while (neuf.length > 1 && ignLoin(neuf[0], tip) < 8) neuf.shift();
  if (prolongeLong([tip, ...neuf]) > PROLONGER_MAX * 1.5) return objetsAide(trop);
  // une route qui revient sur la spéciale ne se roule pas ; la croiser, si
  const vieux = photosRoute({ lon: trace.map((q) => q[0]), lat: trace.map((q) => q[1]), m: trace.reduce((l, q, i) => (l.push(i ? l[i - 1] + ignLoin(trace[i - 1], q) : 0), l), []) });
  const total = prolongeLong([tip, ...neuf]);
  let dessus = 0;
  for (let m = 15; m < total; m += 5) {
    const q = prolongeA([tip, ...neuf], "start", m);
    if (vieux.pres(...q).d < 6) dessus += 5;
  }
  if (dessus > 60) return objetsAide("Par là, la route revient sur la spéciale. Cliquez dans une autre direction, ou plus près du bout.");
  if (!fin) neuf = neuf.reverse();
  const a = prolongeAjouts();
  const long = fin ? [...trace, ...neuf] : [...neuf, ...trace];
  await objetsEcrire("prolonge", {
    ligne: { ...ligne, trace: long, ajouts: fin ? { ...a, end: [...a.end, ...neuf] } : { ...a, start: [...neuf, ...a.start] } },
    marks: prolongeReperes(o, fin ? "finish" : "start", trace, long),
  });
  objetsAide(`${Math.round(total)} m ajoutés ${fin ? "à la fin : l'arrivée" : "au début : le départ"} suit. Cliquez encore pour continuer, ou « Appliquer et regénérer ».`);
}
// l'arrivée (ou le départ) posée suit le nouveau bout ; sans repère, l'appli la place elle-même. Les temps
// intermédiaires se refont au tiers et aux deux tiers.
function prolongeReperes(o, quoi, avant, trace) {
  const out = [];
  for (const m of o.marks) {
    const part = m.timing === quoi || m.timing === "split" || (quoi === "finish" && m.timing === "stop");
    if (!part) {
      // le revêtement du début commence avec le nouveau début
      const debut = quoi === "start" && m.surface && !m.timing && ignLoin([m.lon, m.lat], avant[0]) < 25;
      out.push(debut ? { name: m.name, lon: trace[0][0], lat: trace[0][1] } : chronoRepere(m));
    } else if (m.surface) out.push({ name: rapideMot(o, [m.surface, m.look].filter(Boolean).join(" ")), lat: m.lat, lon: m.lon });
    if (m.timing === quoi) {
      const [lon, lat] = prolongeA(trace, quoi === "finish" ? "end" : "start", PROLONGER_BOUTS[quoi]);
      out.push({ name: rapideMot(o, quoi), lat, lon });
    }
  }
  return out;
}
// après la récupération : les fossés, murs et glissières de la partie ajoutée, d'après le terrain ; le reste ne bouge pas
async function prolongeBords(o, { de, vers, start, end }) {
  const avant = await api("roadside_view", o.label);
  if (!avant.built || !avant.runs || !rapide.options.bords) return;
  const bruts = avant.runs.map((r) => ({ ...r }));
  const neufs = (await api("roadside_generate", o.label, RAPIDE_BORDS)).runs || [];
  const route = photosRoute(avant.line), a = start ? route.pres(...de).m : 0, b = end ? route.pres(...vers).m : route.long;
  const ajouter = neufs.filter((r) => RAPIDE_BORDS.includes(r.kind)).flatMap((r) => [[r.from_m, Math.min(r.to_m, a)], [Math.max(r.from_m, b), r.to_m]].filter(([x, y]) => y - x >= 4).map(([x, y]) => {
    const run = Object.fromEntries(["kind", "side", "depth_m", "finish", "offset_m"].filter((k) => r[k] != null).map((k) => [k, r[k]]));
    return { kind: r.kind, side: r.side, a: x, b: y, run };
  }));
  await api("set_roadside_runs", o.label, ajouter.length ? reelFondre(route, bruts, ajouter) : bruts);
}
// ---------- le revêtement, par portion ----------
// un repère de revêtement vaut jusqu'au suivant ; le premier est au début du tracé
const SOLS = [
  ["s-asphalte", "Asphalte", "#546e7a", "sol", "TarmacSmooth"],
  ["s-asphalte-use", "Asphalte usé", "#78909c", "sol", "TarmacSmooth montecarlo"],
  ["s-asphalte-sombre", "Asphalte sombre", "#37474f", "sol", "TarmacSmooth alsace_dark"],
  ["s-asphalte-vieux", "Asphalte vieilli", "#a1887f", "sol", "TarmacSmooth greece"],
  ["s-ferme", "Gravier ferme", "#d7b56d", "sol", "GravelHard"],
  ["s-meuble", "Gravier meuble", "#fbc02d", "sol", "GravelFine"],
  ["s-terre", "Terre claire", "#8d5a34", "sol", "GravelHard dirt"],
  ["s-terre-cailloux", "Terre caillouteuse", "#a47c52", "sol", "GravelHard dirt_stony"],
  ["s-terre-brune", "Terre brune", "#5d4037", "sol", "GravelHard dirt_dark"],
  ["s-terre-rouge", "Terre rouge", "#b0452c", "sol", "GravelHard dirt_red"],
];
const objetsSol = (id) => SOLS.some((x) => x[0] === id);
const solsMot = (x) => [x.surface, x.look].filter(Boolean).join(" ");
const SOLS_DEBUT = 25; // m : en deçà, un repère vaut dès le début (l'appli)
function solsPoses(o) {
  const l = o.marks.filter((m) => m.surface).map((m) => ({ m: photos.route.pres(m.lon, m.lat).m, mot: solsMot(m) })).sort((a, b) => a.m - b.m);
  if (l.length && l[0].m > SOLS_DEBUT) l.unshift({ m: 0, mot: "GravelHard" }); // ce que l'appli met avant le premier
  if (l.length) l[0].m = 0;
  return l;
}
async function solsLire(o) {
  const choix = rapide.options.revetement, attend = choix !== "garder" && choix !== rapideLireRevetement(o); // choisi, pas encore appliqué
  if (attend && choix !== "auto") return [{ m: 0, mot: choix }];
  if (!attend && solsPoses(o).length) return solsPoses(o);
  // « comme en vrai » : ce que l'appli a lu dans OpenStreetMap
  if (attend) throw new Error("Le revêtement « Comme en vrai » vient d'être choisi : appliquez-le et regénérez d'abord.");
  if (objets.ligne.ajouts) throw new Error("La route vient d'être prolongée : appliquez et regénérez d'abord, puis changez le revêtement.");
  const p = (await api("preview", o.label, state.opts)).surfaces;
  return [{ m: 0, mot: solsMot({ surface: p.start, look: p.start_look }) }, ...p.changes.map((c) => ({ m: photos.route.pres(c.lon, c.lat).m, mot: solsMot(c) })).sort((a, b) => a.m - b.m)];
}
function solsPeindre(l, a, b, mot) {
  const long = photos.route.long, en = (m) => l.findLast((x) => x.m <= m).mot;
  if (a < SOLS_DEBUT) a = 0;
  const apres = b > long - SOLS_DEBUT ? [] : [{ m: b, mot: en(b) }];
  return [...l.filter((x) => x.m < a), { m: a, mot }, ...apres, ...l.filter((x) => x.m > b && apres.length)].filter((x, i, t) => !i || x.mot !== t[i - 1].mot);
}
async function solsPoser(a, b, mot) {
  const o = rapideSpeciale();
  if (b - a < 20) return objetsAide("Trop court : prenez au moins 20 m.");
  objetsAide("Lecture du revêtement actuel…");
  const l = solsPeindre(await solsLire(o), a, b, mot);
  const marks = o.marks.filter((m) => m.timing).map((m) => ({ name: m.surface ? rapideMot(o, m.timing) : m.name, lat: m.lat, lon: m.lon }));
  for (const x of l) {
    const [lon, lat] = x.m ? objetsPoint(x.m) : o.trace[0];
    marks.push({ name: rapideMot(o, x.mot), lat, lon });
  }
  await objetsEcrire("sols", { marks });
}
// ---------- la taille des objets ----------
// Fossés et arbres : l'appli sait faire. Murs et clôtures : lignes.ps1 les met à l'échelle à l'installation ; les tailles
// vont dans une version des notes qui ne sert pas au copilote. Un champ vide (0) : la taille de l'appli.
const TAILLES_NOM = "Tailles (mode simple)";
const TAILLES = { // [clé, nom, min, max, pas, en l'absence de choix]
  parapet: [["h", "Hauteur", 0.3, 6, 0.1, "0,8"], ["e", "Épaisseur", 0.2, 3, 0.05, "0,45"]],
  wall: [["h", "Hauteur", 0.3, 8, 0.1, "auto"], ["e", "Épaisseur", 0.2, 3, 0.05, "0,6"]],
  wooden_fence: [["h", "Hauteur", 0.4, 4, 0.1, "1,2"]],
  wire_fence: [["h", "Hauteur", 0.4, 5, 0.1, "1,7"]],
  ditch: [["h", "Profondeur", 0.05, 1, 0.05, "auto"]],
  broadleaf: [["h", "Hauteur", 2, 40, 0.5, "8"]],
  conifer: [["h", "Hauteur", 2, 40, 0.5, "12"]],
};
const TAILLES_GENRES = ["parapet", "wall", "wooden_fence", "wire_fence"]; // l'ordre de lignes.ps1
const TAILLES_ARBRE = { broadleaf: 8, conifer: 12 };
function taillesDepuis(notes) {
  const v = ((notes.versions || {}).others || []).find((x) => x.name === TAILLES_NOM);
  const e = v ? v.edits : [];
  return e.flatMap((x, i) => (x.link_next === "into" ? [{ kind: TAILLES_GENRES[+x.severity - 1], side: x.direction, a: x.at, b: e[i + 1].at, h: e[i + 2].at[0], e: e[i + 2].at[1] }] : []));
}
// une version des notes qui porte un réglage pour lignes.ps1 ; edits null : elle s'en va
async function versionPoser(o, nom, edits) {
  const v = await api("pacenote_view", o.label, null);
  const versions = v.versions || {}, others = (versions.others || []).filter((x) => x.name !== nom);
  if (edits) others.push({ name: nom, crests: true, edits });
  const n = await api("set_pacenote_edits", o.label, bossesNettes(v.edits || []), { name: versions.name || "", at: versions.at || 0, others }, !!v.crests, null, null);
  state.file.pacenotes_unsaved = [...new Set(state.file.pacenotes_unsaved || []).add(o.stage_id)];
  updateSave();
  return n;
}
const taillesPoser = (o, liste) => versionPoser(o, TAILLES_NOM, !liste.length ? null : [
  ...liste.flatMap((t) => {
    const note = (at, link_next) => ({ at, severity: String(TAILLES_GENRES.indexOf(t.kind) + 1), direction: t.side, ...(link_next ? { link_next } : {}) });
    return [note(t.a, "into"), note(t.b, "none"), note([t.h, t.e])];
  }),
  ...lignesReperes().map((at) => ({ at, delete: true })),
]);
const taillesMetres = () => taillesDepuis(objets.notes).map((t) => {
  const a = photos.route.pres(...t.a).m, b = photos.route.pres(...t.b).m;
  return { ...t, de: Math.min(a, b), vers: Math.max(a, b) };
});
// la taille { h, e } sur une portion d'un côté, à la place de ce qu'il y avait ; vide : celle de l'appli
function taillesSur(liste, { kind, side, de, vers }, { h = 0, e = 0 }) {
  const reste = liste.flatMap((t) => (t.kind !== kind || t.side !== side ? [t] : [
    ...(t.de < de - 1 ? [{ ...t, vers: Math.min(t.vers, de) }] : []),
    ...(t.vers > vers + 1 ? [{ ...t, de: Math.max(t.de, vers) }] : []),
  ]));
  return h || e ? [...reste, { kind, side, de, vers, h: h || 0, e: e || 0 }] : reste;
}
const taillesEcrites = (liste) => liste.map(({ kind, side, de, vers, h, e }) => ({ kind, side, a: objetsPoint(de), b: objetsPoint(vers), h, e }));
// celle d'un bord posé (null : celle de l'appli)
function tailleDe(r) {
  if (r.kind === "ditch") return { h: r.depth_m || 0, e: 0 };
  const m = (r.from_m + r.to_m) / 2;
  return taillesMetres().findLast((t) => t.kind === r.kind && t.side === r.side && m >= t.de && m <= t.vers) || { h: 0, e: 0 };
}
const tailleTexte = (kind, t) => (TAILLES[kind] || []).filter(([k]) => t[k]).map(([k, nom]) => `${nom.toLowerCase()} ${String(t[k]).replace(".", ",")} m`).join(", ");
// les champs d'un objet ; `t` : l'objet { h, e } à remplir
function taillesChamps(kind, t) {
  return el("div", { className: "rapide-rang tailles" }, ...TAILLES[kind].map(([cle, nom, min, max, pas, sinon]) => {
    const virgule = (v) => String(v).replace(".", ","), ecrit = () => (t[cle] ? virgule(t[cle]) : "");
    const c = el("input", { type: "text", inputMode: "decimal", autocomplete: "off", placeholder: sinon, value: ecrit(), ariaLabel: `${nom} en mètres`, title: `De ${virgule(min)} à ${virgule(max)} m. Vide : la taille normale.` });
    c.oninput = () => {
      const v = parseFloat(c.value.replace(",", ".")); // 1,5 comme 1.5
      t[cle] = v > 0 ? +(Math.round(Math.max(min, Math.min(max, v)) / pas) * pas).toFixed(2) : 0;
    };
    c.onchange = () => (c.value = ecrit());
    return el("label", { className: "rapide-champ" }, `${nom} (m)`, c);
  }));
}
// ---------- modifier un objet posé : ses poignées ----------
// deux aux bouts pour l'allonger ou le raccourcir, une au milieu pour le déplacer ; un arbre n'en a qu'une
map.createPane("poignees").style.zIndex = 660;
const poignees = L.layerGroup().addTo(map);
function poigneesMontrer() {
  poignees.clearLayers();
  if (!objets.touche || rapide.vue !== "photos") return;
  const { run, arbre, rallye } = objets.touche.quoi;
  const poser = (at, classe, titre, bouge, fini) => {
    const m = L.marker(at, { draggable: true, pane: "poignees", keyboard: false, title: titre, icon: L.divIcon({ className: `poignee ${classe}`, iconSize: [18, 18] }) }).addTo(poignees);
    let ou = null;
    m.on("drag", (e) => {
      ou = bouge(map.mouseEventToLatLng(e.originalEvent)) || ou;
      if (ou) m.setLatLng(ou.at);
    });
    m.on("dragend", () => rapideOser(async () => {
      objets.apercu.clearLayers();
      if (ou && !objets.occupe) await fini(ou);
      else poigneesMontrer();
    })());
  };
  if (rallye) {
    const c = rallyeCentre(rallye);
    return poser([c[1], c[0]], "milieu", "Glissez pour déplacer", (at) => ({ at }), async ({ at }) => {
      const f = rallyeFiche(rallye);
      if (!rallye.line && !SUR_ROUTE.includes(rallye.kind) && objetsOu(at).bord < 0.5) {
        poigneesMontrer();
        return objetsAide(`${f ? f[1] : "Cet objet"} : pas sur la route.`);
      }
      await rallyeChanger(rallye, (l) => rally.movedGroup(l, at.lng - c[0], at.lat - c[1]));
    });
  }
  if (arbre)
    return poser([arbre.at[1], arbre.at[0]], "milieu", "Glissez pour déplacer", (at) => ({ at }), async ({ at }) => {
      if (objetsOu(at).bord < 0.5) {
        poigneesMontrer();
        return objetsAide("Pas d'arbre sur la route : posez-le à côté.");
      }
      const neuf = { ...arbre, at: [+at.lng.toFixed(7), +at.lat.toFixed(7)] };
      await objetsEcrire("arbres", objets.arbres.map((x) => (x === arbre ? neuf : x)));
      objets.touche.quoi = { arbre: objets.arbres.find((x) => ignLoin(x.at, neuf.at) < 0.1) || neuf };
      photosMontrer();
    });
  const { from_m: a, to_m: b, side } = run, long = photos.route.long, couleur = (objetsFiche(run.kind) || [0, 0, "#c77700"])[2];
  const ecart = objetsEcart(run), libre = REEL_CLOTURES.includes(run.kind); // une clôture choisit sa distance à la route
  const montrer = (n) => {
    objets.apercu.clearLayers();
    L.polyline(objetsBord(n.side, n.de, n.vers, n.ecart), { color: couleur, weight: 8, opacity: 0.8, interactive: false, pane: "photos" })
      .bindTooltip(`${Math.round(n.vers - n.de)} m`, { permanent: true, direction: "top", className: "rapide-nom" }).addTo(objets.apercu);
    return n;
  };
  const au = (cote, m, e) => objetsBord(cote, m, m, e)[0];
  const fini = (n) => bordDeplacer(run, n);
  const bouger = {
    debut: (at) => {
      const de = Math.max(0, Math.min(objetsOu(at).m, b - 4));
      return montrer({ de, vers: b, side, ecart, at: au(side, de, ecart) });
    },
    fin: (at) => {
      const vers = Math.min(long, Math.max(objetsOu(at).m, a + 4));
      return montrer({ de: a, vers, side, ecart, at: au(side, vers, ecart) });
    },
    milieu: (at) => {
      const v = objetsOu(at), demi = (b - a) / 2, m = Math.max(demi, Math.min(long - demi, v.m));
      const e = libre ? Math.round(Math.max(0.6, Math.min(8, v.bord)) * 10) / 10 : ecart;
      return montrer({ de: m - demi, vers: m + demi, side: v.cote, ecart: e, at: au(v.cote, m, e) });
    },
  };
  poser(au(side, a, ecart), "bout", "Glissez pour allonger ou raccourcir", bouger.debut, fini);
  poser(au(side, b, ecart), "bout", "Glissez pour allonger ou raccourcir", bouger.fin, fini);
  poser(au(side, (a + b) / 2, ecart), "milieu", "Glissez pour déplacer, aussi de l'autre côté de la route", bouger.milieu, fini);
}
async function bordDeplacer(run, { de, vers, side, ecart }) {
  const t = tailleDe(run), garde = photosBruts()[photos.vue.runs.indexOf(run)];
  const { start, end, ...reste } = garde;
  if (REEL_CLOTURES.includes(run.kind)) reste.offset_m = ecart;
  const change = { runs: reelFondre(photos.route, photos.vue.runs.filter((x) => x !== run), [{ kind: run.kind, side, a: de, b: vers, run: { ...reste, side } }]) };
  if (TAILLES_GENRES.includes(run.kind)) {
    const avant = taillesMetres();
    if (avant.length) change.tailles = taillesEcrites(taillesSur(taillesSur(avant, { kind: run.kind, side: run.side, de: run.from_m, vers: run.to_m }, {}), { kind: run.kind, side, de, vers }, t));
  }
  await objetsEcrire("bords", change);
  const milieu = (de + vers) / 2, neuf = photos.vue.runs.find((x) => x.kind === run.kind && x.side === side && x.from_m <= milieu && x.to_m >= milieu);
  if (neuf && objets.touche) objets.touche.quoi = { kind: run.kind, run: neuf };
  else objets.touche = null;
  rapideDessiner();
  photosMontrer();
}
// ce que l'outil Modifier a sous la main
function tailleToucher(at) {
  const x = objetsSous(at, (o) => o.run || o.arbre || o.rallye);
  if (!x) return objetsAide("Rien à modifier ici : zoomez, puis cliquez juste sur ce qui est posé.");
  objets.touche = { kind: x.kind, quoi: x, t: x.rallye ? { h: 0, e: 0 } : x.arbre ? { h: x.arbre.height, e: 0 } : { ...tailleDe(x.run) } };
  rapideDessiner();
  photosMontrer();
}
async function tailleAppliquer(partout) {
  const { kind, quoi, t } = objets.touche;
  if (quoi.arbre) {
    const h = t.h || TAILLES_ARBRE[kind];
    await objetsEcrire("arbres", objets.arbres.map((x) => ((partout ? x.kind === kind : x === quoi.arbre) ? { ...x, height: h } : x)));
  } else {
    const vise = (r) => (partout ? r.kind === kind : r.kind === kind && r.side === quoi.run.side && Math.abs(r.from_m - quoi.run.from_m) < 1);
    if (kind === "ditch")
      await objetsEcrire("bords", { runs: photosBruts().map((x, i) => {
        if (!vise(photos.vue.runs[i])) return x;
        const { depth_m, ...reste } = x;
        return t.h ? { ...reste, depth_m: t.h } : reste;
      }) });
    else await objetsEcrire("bords", { tailles: taillesEcrites(photos.vue.runs.filter(vise).reduce((l, r) => taillesSur(l, { kind, side: r.side, de: r.from_m, vers: r.to_m }, t), taillesMetres())) });
  }
  objets.touche = null;
  rapideDessiner();
  photosMontrer();
  objetsAide("C'est changé. Cliquez un autre objet, ou « Appliquer et regénérer ».");
}
// ---------- le départ et l'arrivée ----------
const chronoRepere = (m) => ({ name: m.name, lat: m.lat, lon: m.lon });
// en m le long de la route : ce qui est posé, sinon ce que la génération a choisi (null : pas encore connu)
function chronoLire() {
  const { start_m = null, finish_m = null } = objets.notes, o = rapideSpeciale();
  const pose = (quoi, sinon) => {
    const m = o.marks.find((x) => x.timing === quoi);
    return m ? photos.route.pres(m.lon, m.lat).m : sinon;
  };
  return { start_m: pose("start", start_m), finish_m: pose("finish", finish_m) };
}
function chronoRefus(quoi, m) {
  const long = photos.route.long, { start_m, finish_m } = chronoLire();
  const ailleurs = " Pour aller plus loin, utilisez « Prolonger la route ».";
  if (quoi === "start") {
    if (m + prolongePlus("start") < CHRONO_AVANT) return `Trop près du début du tracé : le jeu demande ${CHRONO_AVANT} m de route avant le départ.${ailleurs}`;
    if (finish_m != null && finish_m - m < CHRONO_MIN) return `Trop près de l'arrivée : gardez au moins ${CHRONO_MIN} m entre les deux.`;
  } else {
    if (long - m + prolongePlus("end") < CHRONO_APRES) return `Trop près de la fin du tracé : il faut ${CHRONO_APRES} m de route après l'arrivée, pour s'arrêter.${ailleurs}`;
    if (start_m != null && m - start_m < CHRONO_MIN) return `Trop près du départ : gardez au moins ${CHRONO_MIN} m entre les deux.`;
  }
  return "";
}
async function chronoPoser(quoi, m) {
  const refus = chronoRefus(quoi, m);
  if (refus) return objetsAide(refus);
  const o = rapideSpeciale(), autre = { ...chronoLire(), [`${quoi}_m`]: m };
  const reste = [];
  // les temps intermédiaires : tous gardés, ou tous laissés à l'appli, qui en met au tiers et aux deux tiers
  const temps = o.marks.filter((x) => x.timing === "split").map((x) => photos.route.pres(x.lon, x.lat).m);
  const garderTemps = temps.every((t) => t > autre.start_m + 10 && t < autre.finish_m - 10);
  for (const x of o.marks) {
    const la = photos.route.pres(x.lon, x.lat).m;
    // un point d'arrêt qui n'est plus après l'arrivée s'en va
    const garde = x.timing === quoi ? false : x.timing === "split" ? garderTemps : x.timing === "stop" ? la > autre.finish_m + 10 && quoi !== "finish" : true;
    if (garde) reste.push(chronoRepere(x));
    else if (x.surface) reste.push({ name: rapideMot(o, [x.surface, x.look].filter(Boolean).join(" ")), lat: x.lat, lon: x.lon });
  }
  const [lon, lat] = objetsPoint(m);
  const apres = photos.route.long - m + prolongePlus("end"), court = quoi === "finish" && apres < CHRONO_ARRET;
  if (court) {
    const [x, y] = objetsPoint(photos.route.long - CHRONO_BOUT);
    reste.push({ name: rapideMot(o, "stop"), lat: y, lon: x });
  }
  await objetsEcrire("chrono", [...reste, { name: rapideMot(o, quoi), lat, lon }]);
  if (court) objetsAide(`Arrivée placée. La zone d'arrêt est ${Math.round(apres - CHRONO_BOUT)} m plus loin : le freinage sera court.`);
  if (quoi !== "start") return;
  const l = objets.ligne.ligne, [i, j] = routeIndices(l, m - 30, m + 30);
  let large = Infinity;
  for (let k = i; k <= j; k++) large = Math.min(large, l.left_m[k] + l.right_m[k]);
  if (large < CHRONO_LARGE - 0.05)
    objetsAide(`Départ placé, mais la route y est étroite (${large.toFixed(1).replace(".", ",")} m) : le jeu peut refuser de lancer. Élargissez-la avec « Deux voies », ou déplacez le départ.`);
}
// ---------- la route elle-même : sa largeur et son tracé ----------
// objets.ligne : l'axe en points (lat, lon, m), la largeur de chaque côté, et celle mesurée ; `trace` et `bords` : ce qui
// est écrit dans le projet, ceux d'origine tant que la route n'est pas changée
async function routeLire(o, vue) {
  const l = vue.line, bords = await api("road_edges", o.label);
  const route = photosRoute(l);
  const mesure = (pts, sinon) => {
    if (!pts || !pts.length) return [...sinon];
    const d = pts.map(([lat, lon]) => route.pres(lon, lat)).sort((a, b) => a.m - b.m);
    let k = 0;
    return l.m.map((m) => {
      while (k < d.length - 1 && Math.abs(d[k + 1].m - m) <= Math.abs(d[k].m - m)) k++;
      return d[k].d;
    });
  };
  // un prolongement dont la génération a échoué attend toujours
  const plus = rapide.prolonge && rapide.prolonge.id === o.stage_id ? { ajouts: rapide.prolonge.ajouts } : {};
  objets.ligne = { ...plus, ligne: { ...l }, base: [mesure(bords.left, l.left_m), mesure(bords.right, l.right_m)], trace: o.trace, bords: bords.drawn || [] };
}
// la vue du bord de route, sur la route telle qu'on vient de la changer
function routeVue(vue) {
  const l = objets.ligne.ligne;
  const route = photosRoute(l);
  photos.vue = { ...vue, line: l, runs: vue.runs.map((x) => {
    const brut = x.brut || [x.from_m, x.to_m]; // comme l'appli les a mesurés, sur la route d'avant
    if (!objets.ligne.forme) return { ...x, brut, from_m: brut[0], to_m: brut[1] };
    const a = route.pres(...x.start).m, b = route.pres(...x.end).m;
    return { ...x, brut, from_m: Math.min(a, b), to_m: Math.max(a, b) };
  }) };
  photos.route = route;
}
const routeCopie = () => ({ ...objets.ligne });
function routeIndices(l, a, b) {
  let i = l.m.findIndex((m) => m >= a), j = l.m.findLastIndex((m) => m <= b);
  if (i < 0) i = 0;
  if (j < 0) j = l.m.length - 1;
  return [Math.min(i, j), Math.max(i, j)];
}
const routeDoux = (u) => (u <= 0 ? 0 : u >= 1 ? 1 : u * u * (3 - 2 * u));
function routeRefus(id, a, b) {
  const { start_m, finish_m } = chronoLire(), long = b - a;
  if (id === "etroite" && start_m != null && a < start_m + 40 && b > start_m - 40) return "Pas de route étroite au départ : le jeu risque de ne pas lancer la spéciale.";
  if (objetsFiche(id)[3] !== "forme") return long < 20 ? "Trop court : prenez au moins 20 m." : "";
  if (start_m != null && ((a < start_m + 60 && b > start_m - 60) || (a < finish_m + 60 && b > finish_m - 60))) return "Trop près du départ ou de l'arrivée : gardez 60 m de distance.";
  if (id === "sinueuse") return long < 80 ? "Trop court : une portion sinueuse demande au moins 80 m." : "";
  if (long < 40) return "Trop court : prenez au moins 40 m.";
  const [i, j] = routeIndices(photos.vue.line, a, b), { x, y } = photos.route, l = Math.hypot(x[j] - x[i], y[j] - y[i]);
  let ecart = 0;
  for (let k = i; k <= j; k++) ecart = Math.max(ecart, Math.abs((x[k] - x[i]) * (y[j] - y[i]) - (y[k] - y[i]) * (x[j] - x[i])) / (l || 1));
  return ecart > 25 ? `Trop courbe ici : la route se déplacerait de ${Math.round(ecart)} m. Prenez une portion plus courte.` : "";
}
function routeModifier(id, a, b) {
  const avant = objets.ligne, l = avant.ligne, f = objetsFiche(id);
  if (f[3] !== "forme") {
    const cotes = [l.left_m, l.right_m].map((w, c) =>
      w.map((v, k) => {
        const m = l.m[k], u = Math.min(routeDoux((m - a) / ROUTES_FONDU + 1), routeDoux((b - m) / ROUTES_FONDU + 1));
        return u ? v + u * ((f[3] ? f[3] / 2 : avant.base[c][k]) - v) : v;
      }));
    return routeFinir({ ...avant, ligne: { ...l, left_m: cotes[0], right_m: cotes[1] } });
  }
  const r = photos.route, [i, j] = routeIndices(l, a, b);
  const x = [...r.x], y = [...r.y], long = l.m[j] - l.m[i];
  if (id === "sinueuse") {
    const ondes = Math.max(1, Math.round(long / 90)), onde = long / ondes;
    const ample = Math.min(5, (onde * onde) / (4 * Math.PI * Math.PI * 30)); // aucun virage ajouté sous 30 m de rayon
    for (let k = i; k <= j; k++) {
      const m = l.m[k], c = (r.cap(m) * Math.PI) / 180;
      const tourne = Math.abs(photosAngle(r.cap(Math.min(r.long, m + 15)) - r.cap(Math.max(0, m - 15)))); // déjà un virage : presque rien
      const o = ample * Math.sin((2 * Math.PI * (m - l.m[i])) / onde) * routeDoux(((m - l.m[i]) * 4) / onde) * routeDoux(((l.m[j] - m) * 4) / onde) * (1 - routeDoux((tourne - 10) / 25));
      x[k] += o * Math.cos(c);
      y[k] -= o * Math.sin(c);
    }
  } else {
    const bout = Math.min(25, long / 3);
    for (let k = i; k <= j; k++) {
      const m = l.m[k] - l.m[i], u = m / long, e = routeDoux(m / bout) * routeDoux((long - m) / bout);
      x[k] += e * (r.x[i] + u * (r.x[j] - r.x[i]) - x[k]);
      y[k] += e * (r.y[i] + u * (r.y[j] - r.y[i]) - y[k]);
    }
  }
  const m = [0], lat = [], lon = [];
  for (let k = 0; k < x.length; k++) {
    if (k) m.push(m[k - 1] + Math.hypot(x[k] - x[k - 1], y[k] - y[k - 1]));
    const [la, lo] = r.ll(x[k], y[k]);
    lat.push(la);
    lon.push(lo);
  }
  return routeFinir({ ...avant, forme: true, ligne: { ...l, lat, lon, m } });
}
// ce qui s'écrit : le tracé s'il a changé de forme, et les deux bords de bout en bout
function routeFinir(n) {
  const l = n.ligne, r = photosRoute(l);
  const tous = (pas, faire) => {
    const out = [];
    for (let m = 0; m < r.long; m += pas) out.push(faire(m));
    out.push(faire(r.long));
    return out;
  };
  const bord = (cote) => (m) => {
    const p = r.en(m), c = (r.cap(m) * Math.PI) / 180, w = l[`${cote}_m`][p.i] * (cote === "left" ? -1 : 1);
    return r.ll(p.x + w * Math.cos(c), p.y - w * Math.sin(c)).map((v) => +v.toFixed(7));
  };
  n.bords = ["left", "right"].map((side) => ({ side, coords: tous(2, bord(side)), vertices: tous(12, bord(side)) }));
  if (n.forme)
    n.trace = tous(5, (m) => {
      const p = r.en(m), [lat, lon] = r.ll(p.x, p.y);
      return [+lon.toFixed(7), +lat.toFixed(7)];
    });
  if (n.forme && n.ajouts) n.trace = [...n.ajouts.start, ...n.trace, ...n.ajouts.end];
  return n;
}
async function routeEcrire(o, n) {
  if (n.trace !== objets.ligne.trace) await api("set_line", o.label, n.trace);
  await api("set_road_edges", o.label, n.bords);
  objets.ligne = n;
  routeVue(photos.vue);
  Object.assign(o, await api("outline", o.label));
  updateSave();
}
// ---------- aplanir ----------
// Le relevé du terrain garde parfois une voiture, un buisson ou un pont comme une bosse. lignes.ps1 lisse le sol à
// l'installation ; ce qu'il doit lisser voyage comme les lignes peintes, dans une version des notes : la force partout
// (0 à 2), chaque portion, des repères.
const PLAT_NOM = "Aplanir (mode simple)";
const PLATS = [["aplanir", "Aplanir une portion", "#00e676", "plat"], ["bosse-origine", "Comme généré", "#78909c", "plat"]];
const PLATS_FORCE = [["0", "Comme généré"], ["1", "Un peu lissée"], ["2", "Très lissée"]];
const PLAT_COURT = 80; // m : jusque-là, lignes.ps1 tend une courbe d'un bout à l'autre ; au-delà, il lisse
function platDepuis(notes) {
  const v = ((notes.versions || {}).others || []).find((x) => x.name === PLAT_NOM), e = v ? v.edits : [];
  const f = e.find((x) => !x.link_next && !x.delete);
  return { force: f ? f.at[0] : 0, portions: e.flatMap((x, i) => (x.link_next === "into" ? [{ a: x.at, b: e[i + 1].at }] : [])) };
}
const platPoser = (o, { force, portions }) => versionPoser(o, PLAT_NOM, !force && !portions.length ? null : [
  ...(force ? [{ at: [force, 0] }] : []),
  ...portions.flatMap((p) => [["a", "into"], ["b", "none"]].map(([k, link_next]) => ({ at: p[k], severity: "1", direction: "left", link_next }))),
  ...lignesReperes().map((at) => ({ at, delete: true })),
]);
const platPortions = () => platDepuis(objets.notes).portions.map((p) => {
  const a = photos.route.pres(...p.a).m, b = photos.route.pres(...p.b).m;
  return { ...p, de: Math.min(a, b), vers: Math.max(a, b) };
});
function platChanger(id, a, b) {
  const { force } = platDepuis(objets.notes), fait = platPortions();
  const ecrire = (l) => objetsEcrire("plat", { force, portions: l.map((p) => ({ a: p.a || objetsPoint(p.de), b: p.b || objetsPoint(p.vers) })) });
  if (id === "aplanir") {
    // à cheval sur une autre : une seule, plus longue ; dedans : une passe de plus, à cet endroit
    const touche = fait.filter((p) => p.de < b && p.vers > a && !(p.de <= a && p.vers >= b));
    return ecrire([...fait.filter((p) => !touche.includes(p)), { de: Math.min(a, ...touche.map((p) => p.de)), vers: Math.max(b, ...touche.map((p) => p.vers)) }]);
  }
  const reste = fait.flatMap((p) => (p.vers <= a || p.de >= b ? [p] : [
    ...(a - p.de >= 10 ? [{ de: p.de, vers: a }] : []),
    ...(p.vers - b >= 10 ? [{ de: b, vers: p.vers }] : []),
  ]));
  if (JSON.stringify(reste) === JSON.stringify(fait)) return objetsAide(force ? "Rien d'aplani à la main ici. Le lissage de toute la route se change dans le menu ci-dessous." : "Rien n'est aplani ici.");
  return ecrire(reste);
}
function platVue() {
  const s = el("select", { id: "plat-partout" }, ...PLATS_FORCE.map(([value, textContent]) => el("option", { value, textContent })));
  s.value = String(platDepuis(objets.notes).force);
  s.onchange = rapideOser(async () => {
    await objetsEcrire("plat", { ...platDepuis(objets.notes), force: +s.value });
    rapideDessiner();
  });
  return [
    el("div", { className: "outils" }, ...PLATS.map(([id, nom, couleur]) =>
      el("button", { type: "button", className: `outil${objets.outil === id ? " choisi" : ""}`, ariaPressed: objets.outil === id, onclick: () => objetsChoisir(id) }, el("span", { className: "pastille", style: `background:${couleur}` }), nom))),
    el("label", { className: "rapide-champ" }, "Toute la route", s),
    rtexte("Cliquez juste avant, puis juste après la bosse : jusqu'à 80 m, tout creux ou bosse entre les deux disparaît. Au-delà, les grandes montées et descentes restent. La vue 3D ne montre le résultat qu'après l'installation.", "muted small"),
  ];
}
// ---------- les lignes peintes ----------
const LIGNES = [
  ["auto", "Automatiques", { road_lines: true, edges: true, centre: "auto", centre_min_width_m: 5 }],
  ["pointilles", "Centrale en pointillés", { road_lines: true, edges: true, centre: "dashed", centre_min_width_m: 4 }],
  ["continue", "Centrale continue", { road_lines: true, edges: true, centre: "solid", centre_min_width_m: 4 }],
  ["bords", "Sans ligne centrale", { road_lines: true, edges: true, centre: "none", centre_min_width_m: 5 }],
  ["centre", "Centrale seule, sans les bords", { road_lines: true, edges: false, centre: "auto", centre_min_width_m: 4 }],
  ["aucune", "Aucune ligne", { road_lines: false }],
];
// Par portion : l'appli peint alors tout, en plein, et lignes.ps1 efface à l'installation. Les choix vont dans une version
// des notes qui ne sert pas au copilote : le style partout, chaque portion (début, fin), des repères le long de la route.
// Un style y est une note, de "1" à "6", dans l'ordre de LIGNES.
const PEINTES = "Lignes peintes (mode simple)";
const PEINTES_TOUT = { road_lines: true, advanced: { road_lines: { edges: true, centre: "solid", centre_min_width_m: 3 } } };
const PEINDRE = [
  ["p-aucune", "Sans lignes", "#ff7043", "peindre", "aucune"],
  ["p-pointilles", "Pointillés", "#ffee58", "peindre", "pointilles"],
  ["p-continue", "Continue", "#ffb300", "peindre", "continue"],
  ["p-bords", "Bords seuls", "#4dd0e1", "peindre", "bords"],
  ["p-centre", "Centrale seule", "#ba68c8", "peindre", "centre"],
  ["p-reste", "Comme le reste", "#b0bec5", "peindre", null],
];
function lignesDepuis(notes) {
  const v = ((notes.versions || {}).others || []).find((x) => x.name === PEINTES);
  if (!v) return { base: null, portions: [], reperes: [] };
  const id = (e) => LIGNES[+e.severity - 1][0], e = v.edits;
  return {
    base: id(e[0]),
    portions: e.flatMap((x, i) => (x.link_next === "into" ? [{ a: x.at, b: e[i + 1].at, id: id(x) }] : [])),
    reperes: e.filter((x) => x.delete).map((x) => x.at),
  };
}
async function lignesPoser(o, base, portions, reperes) {
  const v = await api("pacenote_view", o.label, null);
  const versions = v.versions || {}, others = (versions.others || []).filter((x) => x.name !== PEINTES);
  if (portions.length) {
    const note = (at, id, link_next) => ({ at, severity: String(LIGNES.findIndex((x) => x[0] === id) + 1), direction: "left", ...(link_next ? { link_next } : {}) });
    others.push({ name: PEINTES, crests: true, edits: [
      note(reperes[0], base === "garder" ? "auto" : base),
      ...portions.flatMap((p) => [note(p.a, p.id, "into"), note(p.b, p.id, "none")]),
      ...reperes.map((at) => ({ at, delete: true })),
    ] });
  }
  if (portions.length) await api("set_look", o.label, PEINTES_TOUT);
  else await lignesLook(o, base === "garder" ? "auto" : base);
  const n = await api("set_pacenote_edits", o.label, bossesNettes(v.edits || []), { name: versions.name || "", at: versions.at || 0, others }, !!v.crests, null, null);
  const ids = new Set(state.file.pacenotes_unsaved || []);
  state.file.pacenotes_unsaved = [...ids.add(o.stage_id)];
  updateSave();
  return n;
}
// les portions en mètres le long de la route, telle qu'elle est maintenant
const lignesPortions = () => lignesDepuis(objets.notes).portions.map((p) => {
  const a = photos.route.pres(...p.a).m, b = photos.route.pres(...p.b).m;
  return { ...p, de: Math.min(a, b), vers: Math.max(a, b) };
});
// une portion posée prend la place de ce qu'il y avait dessous
function lignesPeindre(a, b, id) {
  const reste = lignesPortions().flatMap((p) => [
    ...(p.de < a - 1 ? [{ ...p, vers: Math.min(p.vers, a) }] : []),
    ...(p.vers > b + 1 ? [{ ...p, de: Math.max(p.de, b) }] : []),
  ]);
  return [...reste, ...(id ? [{ de: a, vers: b, id }] : [])].sort((x, y) => x.de - y.de).map((p) => ({ a: objetsPoint(p.de), b: objetsPoint(p.vers), id: p.id }));
}
const lignesReperes = () => {
  const n = Math.min(60, Math.max(8, Math.round(photos.route.long / 100)));
  return Array.from({ length: n }, (_, i) => objetsPoint((photos.route.long * (i + 0.5)) / n));
};
async function lignesLire(o) {
  const { base } = lignesDepuis(await api("pacenote_view", o.label, null));
  if (base) return base;
  const x = (await api("looks")).stages[o.label], l = x.advanced.road_lines;
  if (!x.road_lines) return "aucune";
  const connu = LIGNES.find(([id, , v]) => id !== "aucune" && v.edges === l.edges && v.centre === l.centre && v.centre_min_width_m === l.centre_min_width_m);
  return connu ? connu[0] : "garder";
}
async function lignesEcrire(o, id) {
  if (id === "garder") return;
  const d = lignesDepuis(await api("pacenote_view", o.label, null).catch(() => ({})));
  if (!d.portions.length) return lignesLook(o, id);
  const n = await lignesPoser(o, id, d.portions, d.reperes);
  if (rapide.vue === "photos") objets.notes = n;
}
async function lignesLook(o, id) {
  const { road_lines, ...road } = LIGNES.find((x) => x[0] === id)[2];
  await api("set_look", o.label, { road_lines, ...(road_lines ? { advanced: { road_lines: road } } : {}) });
}
function lignesChoix(apres, titre = "Lignes peintes (sur l'asphalte)") {
  const o = rapide.options;
  const s = el("select", {}, ...LIGNES.map(([value, textContent]) => el("option", { value, textContent })));
  if (o.lignes === "garder") s.prepend(el("option", { value: "garder", textContent: "Garder les lignes actuelles" }));
  s.value = o.lignes;
  s.onchange = () => {
    o.lignes = s.value;
    if (apres) apres();
  };
  return el("label", { className: "rapide-champ" }, titre, s);
}

const objetsBosses = () => bossesNettes(objets.notes.edits || []).filter(bosseType);
const objetsPoint = (m) => {
  const p = photos.route.en(m), [lat, lon] = photos.route.ll(p.x, p.y);
  return [+lon.toFixed(7), +lat.toFixed(7)];
};
// un endroit de la carte contre la route : { m, cote, bord, d }
function objetsOu(at) {
  const { route, vue } = photos;
  const [x, y] = route.xy(at.lng, at.lat);
  const v = reelPlace(route, vue.line, { x, y, dx: 0, dy: 0 });
  return { ...v, d: route.presXY(x, y).d };
}
// les points d'un bord de route, de a à b mètres, à `bord` mètres au-delà
function objetsBord(cote, a, b, bord) {
  const { route, vue } = photos;
  const pts = [];
  for (let m = a; ; m = Math.min(m + 6, b)) {
    const p = route.en(m), c = (route.cap(m) * Math.PI) / 180;
    const k = ((cote === "left" ? vue.line.left_m : vue.line.right_m)[p.i] + bord) * (cote === "left" ? -1 : 1);
    pts.push(route.ll(p.x + k * Math.cos(c), p.y - k * Math.sin(c)));
    if (m >= b) break;
  }
  return pts;
}

function objetsChoisir(id, dessiner = true) {
  objets.outil = objets.outil === id ? null : id;
  objets.debut = null;
  if (objets.touche) {
    objets.touche = null;
    if (dessiner) setTimeout(photosMontrer); // l'objet choisi n'est plus entouré
  }
  objets.apercu.clearLayers();
  map.getContainer().classList.toggle("objets-outil", !!objets.outil);
  if (dessiner) rapideDessiner();
}
function objetsAide(texte) {
  const a = $("objets-aide");
  if (!a) return;
  const id = objets.outil, f = objetsFiche(id);
  a.textContent = texte ||
    (!id ? objets.onglet === "decor" ? "Réglez le décor de toute la spéciale." : objets.onglet === "route" ? "Choisissez, puis cliquez sur la route." : "Choisissez, puis cliquez sur la carte. Molette : zoom. Glisser : se déplacer."
      : id === "gomme" ? "Cliquez sur ce que vous voulez effacer."
        : id === "taille" ? (objets.touche ? (objets.touche.quoi.rallye ? "Glissez-le pour le déplacer, ou tournez-le ci-dessous." : objets.touche.quoi.arbre ? "Glissez l'arbre pour le déplacer." : "Glissez un bout pour l'allonger ou le raccourcir, le milieu pour le déplacer.") : "Cliquez sur l'objet à modifier : mur, clôture, arbre, panneau, véhicule, spectateurs…")
        : id === "portion" ? (objets.debut ? "Cliquez maintenant la fin de la portion à effacer." : "Cliquez le début de la portion à effacer, du bon côté de la route.")
          : objetsRoute(id) ? (objets.debut ? `${f[1]} : cliquez la fin de la portion.` : `${f[1]} : cliquez le début de la portion, sur la route.`)
          : f[3] === "ligne" ? (objets.debut ? `${f[1]} : cliquez maintenant la fin.` : `${f[1]} : cliquez le début, du côté de la route que vous voulez.`)
            : f[3] === "ensemble" ? `${f[1]} : ${ENSEMBLES_DIT[id]}`
            : f[3] === "prolonge" ? "Cliquez là où la route doit aller, plus loin que son début ou sa fin."
            : f[3] === "chrono" ? `${f[1]} : cliquez son nouvel endroit, sur la route.`
            : f[3] === "bosse" ? `${f[1]} (${BOSSES_TAILLE[id]}) : cliquez sur la route.`
              : `${f[1]} : cliquez à l'endroit voulu.`);
  const n = $("objets-annuler");
  if (n) n.disabled = !objets.passe.length;
  const g = $("objets-appliquer");
  if (g) g.disabled = !photos.change;
}
const objetsLigne = () => objets.outil === "portion" || objetsRoute(objets.outil) || (objetsFiche(objets.outil) || [])[3] === "ligne";

async function objetsClic(at) {
  const id = objets.outil;
  if (objets.occupe) return;
  if (id === "gomme") return objetsGommer(at);
  if (id === "taille") return tailleToucher(at);
  if (id === "prolonger") return prolonger(at);
  const v = objetsOu(at);
  if ((objetsFiche(id) || [])[3] !== "sol" && Object.values(prolongeAjouts()).some((l) => l.some((p) => map.distance(at, ll(p)) < v.d)) && v.d > 15)
    return objetsAide("Cette partie vient d'être ajoutée : appliquez et regénérez d'abord, puis modifiez-la.");
  if (objetsLigne()) {
    if (v.d > OBJETS_PRES) return objetsAide("Trop loin : cliquez plus près de la route.");
    if (!objets.debut) {
      objets.debut = v;
      objetsApercevoir(at);
      return objetsAide();
    }
    const { cote, m, bord } = objets.debut;
    const a = Math.max(0, Math.min(m, v.m)), b = Math.min(photos.route.long, Math.max(m, v.m));
    if (b - a < 4) return objetsAide("Trop court : cliquez la fin plus loin le long de la route.");
    if (objetsRoute(id)) {
      const refus = objetsSol(id) ? "" : objetsPeindre(id) || objetsPlat(id) ? (b - a < 10 ? "Trop court : prenez au moins 10 m." : "") : routeRefus(id, a, b);
      if (refus) return objetsAide(refus);
    }
    objets.debut = null;
    objets.apercu.clearLayers();
    if (objetsSol(id)) return solsPoser(a, b, objetsFiche(id)[4]);
    if (objetsPeindre(id)) return objetsEcrire("lignes", lignesPeindre(a, b, objetsFiche(id)[4]));
    if (objetsPlat(id)) return platChanger(id, a, b);
    if (objetsRoute(id)) return objetsEcrire("route", routeModifier(id, a, b));
    if (id === "portion") return objetsEcrire("runs", reelFondre(photos.route, photos.vue.runs, [{ kind: null, side: cote, a, b }]));
    if (id === "tape") {
      const pts = [], n = Math.min(400, Math.max(1, Math.ceil((b - a) / 5))), ecart = Math.max(1, Math.min(20, bord));
      for (let k = 0; k <= n; k++) pts.push(objetsBord(cote, a + ((b - a) * k) / n, a + ((b - a) * k) / n, ecart)[0]);
      const line = pts.map(([la, lo]) => [+lo.toFixed(7), +la.toFixed(7)]);
      return objetsEcrire("rally", [...objets.rally.objects, { kind: "tape", line, ...(objets.teintes.tape ? { color: objets.teintes.tape } : {}) }]);
    }
    const t = objets.tailles[id] || {};
    const nouveaux = reelFondre(photos.route, photos.vue.runs, [{ kind: id, side: cote, a, b, bord, fond: id === "ditch" ? t.h : 0 }]);
    if (!TAILLES_GENRES.includes(id)) return objetsEcrire("runs", nouveaux);
    const avant = taillesMetres(), apres = taillesSur(avant, { kind: id, side: cote, de: a, vers: b }, t);
    return objetsEcrire("bords", { runs: nouveaux, tailles: apres.length || avant.length ? taillesEcrites(apres) : [] });
  }
  if (objetsFiche(id)[3] === "chrono") {
    if (v.bord > 6) return objetsAide("Cliquez sur la route.");
    return chronoPoser(id, v.m);
  }
  if (BOSSES[id]) {
    if (v.bord > 6) return objetsAide("Cliquez sur la route.");
    const { start_m, finish_m } = chronoLire();
    if (start_m == null) return objetsAide(objets.notes.error || "Les notes de cette spéciale ne sont pas lisibles : regénérez-la d'abord.");
    if (v.m < start_m + 30 || v.m > finish_m - 20) return objetsAide("Trop près du départ ou de l'arrivée : la bosse doit être entre les deux.");
    const autres = objetsBosses();
    if (autres.some((e) => Math.abs(photos.route.pres(e.at[0], e.at[1]).m - v.m) < 25)) return objetsAide("Trop près d'une autre bosse : laissez au moins 25 m.");
    return objetsEcrire("bosses", [...autres, { at: objetsPoint(v.m), add: true, pre: [], extras: BOSSES[id] }]);
  }
  const ici = [+at.lng.toFixed(7), +at.lat.toFixed(7)];
  if (id === "broadleaf" || id === "conifer") {
    if (v.bord < 0.5) return objetsAide("Pas d'arbre sur la route : cliquez à côté.");
    return objetsEcrire("arbres", [...objets.arbres, { at: ici, kind: id, height: (objets.tailles[id] || {}).h || TAILLES_ARBRE[id] }]);
  }
  if (v.d > 190) return objetsAide("Trop loin de la route : rien n'y est généré.");
  if (objetsFiche(id)[3] === "ensemble") return ensemblePoser(id, v, at);
  const cap = photos.route.cap(v.m);
  const rond = (a) => (Math.round((((a % 360) + 360) % 360) * 10) / 10) % 360;
  const liste = objets.rally.objects;
  if (id === "spectateurs") {
    if (v.bord < 2) return objetsAide("Trop près de la route : placez les spectateurs plus loin.");
    const groupe = 1 + Math.max(0, ...liste.map((x) => x.group || 0));
    return objetsEcrire("rally", [...liste, ...rally.makeGroup(ici, rond(cap + (v.cote === "left" ? 90 : -90)), 8, groupe, rally.newSeed())]);
  }
  const { kind, model } = objetsFiche(id)[5], roule = VEHICULES.includes(kind);
  if (!SUR_ROUTE.includes(kind) && v.bord < (roule ? 1.4 : 0.5)) return objetsAide(roule ? "Trop près de la route : cliquez un peu plus loin du bord." : "Pas sur la route : cliquez à côté.");
  return objetsEcrire("rally", [...liste, rallyePoser(kind, model, at.lat, at.lng, rallyeCap(kind, cap, v.cote), objets.teintes[model])]);
}
// l'objet dessiné le plus proche du clic, à 16 pixels au plus
function objetsSous(at, garder = () => true) {
  const p = map.latLngToContainerPoint(at);
  let mieux = { d: 16 };
  const essayer = (d, x) => d < mieux.d && garder(x) && (mieux = { ...x, d });
  const point = (lat, lon) => map.latLngToContainerPoint([lat, lon]).distanceTo(p);
  const ligne = (pts) => {
    const q = pts.map((x) => map.latLngToContainerPoint(x));
    return Math.min(...q.slice(1).map((b, i) => L.LineUtil.pointToSegmentDistance(p, q[i], b)));
  };
  photos.vue.runs.forEach((r, i) => essayer(ligne(objetsBord(r.side, r.from_m, r.to_m, objetsEcart(r))), { kind: r.kind, run: r, effacer: () => objetsEcrire("runs", photosBruts().filter((_, k) => k !== i)) }));
  objets.arbres.forEach((t, i) => essayer(point(t.at[1], t.at[0]), { kind: t.kind, arbre: t, effacer: () => objetsEcrire("arbres", objets.arbres.filter((_, k) => k !== i)) }));
  objetsBosses().forEach((e, i, toutes) => essayer(ligne(objetsTravers(e)), { effacer: () => objetsEcrire("bosses", toutes.filter((_, k) => k !== i)) }));
  const liste = objets.rally.objects;
  liste.forEach((x, i) => essayer(x.at ? point(x.at[1], x.at[0]) : ligne(x.line.map(ll)), { kind: x.kind, rallye: x, effacer: () => objetsEcrire("rally", liste.filter((y, k) => (x.group ? y.group !== x.group : k !== i))) }));
  return mieux.effacer ? mieux : null;
}
function objetsGommer(at) {
  const x = objetsSous(at);
  return x ? x.effacer() : objetsAide("Rien à effacer ici : zoomez, puis cliquez juste sur l'objet.");
}
// une bosse se dessine en travers de la route
function objetsTravers(e) {
  const { m } = photos.route.pres(e.at[0], e.at[1]);
  return ["left", "right"].map((c) => objetsBord(c, m, m, 0.6)[0]);
}
const objetsEcart = (r) => (r.offset_m != null ? r.offset_m : r.kind === "wall" || r.kind === "rockface" ? 1.5 : 0.8);
function objetsApercevoir(at) {
  objets.apercu.clearLayers();
  if (objets.outil === "prolonger" && at) { // d'où elle partira
    const t = objets.ligne.trace, tip = prolongeBout(at) === "end" ? t.at(-1) : t[0];
    L.polyline([ll(tip), at], { color: PROLONGER[0][2], weight: 4, dashArray: "4 8", opacity: 0.9, interactive: false, pane: "photos" }).addTo(objets.apercu);
    return;
  }
  if (!objetsLigne() || !at) return;
  const v = objetsOu(at);
  if (v.d > OBJETS_PRES) return;
  const couleur = objets.outil === "portion" ? "#e53935" : objetsFiche(objets.outil)[2];
  const d = objets.debut || v;
  const a = Math.min(d.m, v.m), b = Math.max(d.m, v.m);
  const bord = objets.outil === "tape" ? Math.max(1, Math.min(20, d.bord)) : REEL_CLOTURES.includes(objets.outil) ? Math.max(0.6, Math.min(8, d.bord)) : 0.8;
  const pts = objetsBord(d.cote, a, b, bord);
  if (objetsRoute(objets.outil)) { // toute la chaussée, pas un côté
    if (objets.debut && b - a >= 4) {
      const l = photos.vue.line, forme = objetsFiche(objets.outil)[3] === "forme";
      const pret = forme && !routeRefus(objets.outil, a, b) ? routeModifier(objets.outil, a, b).ligne : null;
      const [i, j] = routeIndices(l, a, b), x = pret || l;
      const axe = [];
      for (let k = i; k <= j; k++) axe.push([x.lat[k], x.lon[k]]);
      L.polyline(axe, { color: couleur, weight: 10, opacity: 0.6, interactive: false, pane: "photos" })
        .bindTooltip(`${Math.round(b - a)} m`, { permanent: true, direction: "top", className: "rapide-nom" }).addTo(objets.apercu);
    }
    const p = photos.route.en(v.m);
    L.circleMarker(photos.route.ll(p.x, p.y), { radius: 7, color: "#fff", weight: 2, fillColor: couleur, fillOpacity: 1, interactive: false, pane: "photos" }).addTo(objets.apercu);
    return;
  }
  if (objets.debut)
    L.polyline(pts, { color: couleur, weight: 7, opacity: 0.75, interactive: false, pane: "photos" })
      .bindTooltip(`${Math.round(b - a)} m`, { permanent: true, direction: "top", className: "rapide-nom" }).addTo(objets.apercu);
  const bout = objets.debut && d.m > v.m ? pts[0] : pts.at(-1);
  L.circleMarker(bout, { radius: 7, color: "#fff", weight: 2, fillColor: couleur, fillOpacity: 1, interactive: false, pane: "photos" }).addTo(objets.apercu);
}
// les clics de la carte vont à l'outil, avant tout ce que l'appli y a mis ; un glissement déplace toujours la carte
{
  const carte = map.getContainer();
  const pour = (e) => rapide.on && rapide.vue === "photos" && objets.outil && !e.target.closest(".leaflet-control, #photos, .place-search");
  carte.addEventListener("pointerdown", (e) => (objets.bas = [e.clientX, e.clientY]), true);
  carte.addEventListener("click", (e) => {
    if (!pour(e)) return;
    e.stopPropagation();
    if (objets.bas && Math.hypot(e.clientX - objets.bas[0], e.clientY - objets.bas[1]) > 6) return;
    Promise.resolve(objetsClic(map.mouseEventToLatLng(e))).catch((err) => reportError(err.message));
  }, true);
  carte.addEventListener("dblclick", (e) => pour(e) && e.stopPropagation(), true); // deux objets posés vite, pas un zoom
  carte.addEventListener("contextmenu", (e) => {
    if (!pour(e)) return;
    e.stopPropagation();
    e.preventDefault();
    objetsLacher();
  }, true);
  carte.addEventListener("mousemove", (e) => pour(e) && !objets.occupe && objetsApercevoir(map.mouseEventToLatLng(e)), true);
}
function objetsLacher() {
  if (objets.touche) {
    objets.touche = null;
    rapideDessiner();
    return photosMontrer();
  }
  if (objets.debut) {
    objets.debut = null;
    objets.apercu.clearLayers();
    objetsAide();
  } else objetsChoisir(null);
}
async function objetsAnnuler() {
  const [quoi, avant] = objets.passe.pop() || [];
  if (!quoi) return;
  const choisi = objets.touche;
  objets.touche = null; // il n'est peut-être plus là, ou ailleurs
  await objetsEcrire(quoi, avant, false);
  if (choisi || quoi === "plat" || objets.onglet === "decor") rapideDessiner();
}

function photosAller(i) {
  if (photos.liste.length) {
    photos.i = Math.max(0, Math.min(photos.liste.length - 1, i));
    photos.m = photos.liste[photos.i].m;
    photos.yaw = photos.liste[photos.i].tout ? -photos.liste[photos.i].ecart : 0; // à 360° : d'abord vers l'avant
  }
  rapideDessiner();
  photosMontrer(true);
}
// le cap regardé, par rapport au sens de la marche : dit quel côté de l'image est la gauche de la route
const photosRegard = () => {
  const p = photos.liste[photos.i];
  return p ? photosAngle(p.ecart + (p.tout ? photos.yaw : 0)) : 0;
};
function photosEtat() {
  const e = $("photos-etat");
  if (e) e.textContent = photos.etat;
}
function photosMontrer(bouger = false) {
  const { route, vue, couche } = photos;
  couche.clearLayers();
  const trait = { renderer: objets.rendu, pane: "photos" };
  if (objets.ligne.bords.length) // la chaussée changée, en transparence
    L.polygon([...objetsBord("left", 0, route.long, 0), ...objetsBord("right", 0, route.long, 0).reverse()], { ...trait, stroke: false, fillColor: "#00e5ff", fillOpacity: 0.18, interactive: false }).addTo(couche);
  // les bords de la route, en guide
  for (const cote of ["left", "right"]) L.polyline(objetsBord(cote, 0, route.long, 0), { ...trait, color: "#fff", weight: 1.5, opacity: 0.8, interactive: false }).addTo(couche);
  for (const t of objets.arbres)
    L.circleMarker([t.at[1], t.at[0]], { ...trait, radius: 4, color: "#fff", weight: 1, fillColor: objetsFiche(t.kind)[2], fillOpacity: 0.9 }).bindTooltip(`${objetsFiche(t.kind)[1]} : ${String(t.height).replace(".", ",")} m`).addTo(couche);
  for (const x of objets.rally.objects) {
    const f = rallyeFiche(x), nom = f ? f[1] : t(`props.kind.${x.kind}`);
    const couleur = f ? f[2] : "#fdd835";
    if (x.line) L.polyline(x.line.map(ll), { ...trait, color: x.color === "green" ? "#43a047" : couleur, weight: 3, dashArray: "4 4" }).bindTooltip(nom).addTo(couche);
    else if (x.kind !== "spectator") { // vers où il regarde
      const a = (x.heading * Math.PI) / 180, [px, py] = route.xy(...x.at);
      L.polyline([[x.at[1], x.at[0]], route.ll(px + 3 * Math.sin(a), py + 3 * Math.cos(a))], { ...trait, color: "#111", weight: 3, interactive: false }).addTo(couche);
    }
    if (!x.line) L.circleMarker([x.at[1], x.at[0]], { ...trait, radius: 5, color: "#111", weight: 1, fillColor: couleur, fillOpacity: 1 }).bindTooltip(nom).addTo(couche);
  }
  const sols = solsPoses(rapideSpeciale());
  if (sols.length > 1)
    sols.forEach((x, k) => { // le revêtement, s'il change en route
      const f = SOLS.find((y) => y[4] === x.mot) || SOLS.find((y) => y[4] === x.mot.split(" ")[0]) || [0, x.mot, "#fff"];
      const [i, j] = routeIndices(vue.line, x.m, k + 1 < sols.length ? sols[k + 1].m : route.long), axe = [];
      for (let q = i; q <= j; q++) axe.push([vue.line.lat[q], vue.line.lon[q]]);
      L.polyline(axe, { ...trait, color: f[2], weight: 13, opacity: 0.55 }).bindTooltip(f[1], { sticky: true }).addTo(couche);
    });
  const plus = prolongeAjouts(), tr = objets.ligne.trace;
  for (const pts of [plus.start.length ? tr.slice(0, plus.start.length + 1) : [], plus.end.length ? tr.slice(-plus.end.length - 1) : []])
    if (pts.length) L.polyline(pts.map(ll), { ...trait, color: PROLONGER[0][2], weight: 7, opacity: 0.85, dashArray: "12 9" }).bindTooltip("Ajouté : à regénérer", { sticky: true }).addTo(couche);
  const chrono = chronoLire();
  for (const [quoi, nom, couleur] of CHRONO) {
    const m = chrono[`${quoi}_m`];
    if (m == null) continue;
    const p = route.en(m), pose = rapideSpeciale().marks.find((x) => x.timing === quoi);
    L.circleMarker(pose && prolongeAjouts()[quoi === "start" ? "start" : "end"].length ? [pose.lat, pose.lon] : route.ll(p.x, p.y), { ...trait, radius: 8, color: "#fff", weight: 3, fillColor: couleur, fillOpacity: 1, interactive: false })
      .bindTooltip(nom, { permanent: true, direction: "top", offset: [0, -8], className: `rapide-nom ${quoi === "start" ? "depart" : "arrivee"}` }).addTo(couche);
  }
  const arret = rapideSpeciale().marks.find((x) => x.timing === "stop");
  if (arret) L.circleMarker([arret.lat, arret.lon], { ...trait, radius: 6, color: "#fff", weight: 2, fillColor: "#111", fillOpacity: 1 }).bindTooltip("Zone d'arrêt").addTo(couche);
  for (const p of platPortions()) { // la portion aplanie, un liseré de chaque côté
    for (const cote of ["left", "right"])
      L.polyline(objetsBord(cote, p.de, p.vers, 0.5), { ...trait, color: PLATS[0][2], weight: 4, opacity: 0.95 }).bindTooltip(p.vers - p.de > PLAT_COURT ? "Aplani (lissé)" : "Aplani", { sticky: true }).addTo(couche);
  }
  for (const p of lignesPortions()) {
    const f = PEINDRE.find((x) => x[4] === p.id) || [0, "Automatiques", "#fff"], [i, j] = routeIndices(vue.line, p.de, p.vers), axe = [];
    for (let k = i; k <= j; k++) axe.push([vue.line.lat[k], vue.line.lon[k]]);
    L.polyline(axe, { ...trait, color: f[2], weight: 4, opacity: 0.95, dashArray: p.id === "pointilles" ? "10 8" : null }).bindTooltip(`Lignes : ${f[1].toLowerCase()}`, { sticky: true }).addTo(couche);
  }
  for (const e of objetsBosses()) {
    const id = bosseType(e), f = objetsFiche(id);
    L.polyline(objetsTravers(e), { ...trait, color: f[2], weight: id === "dos" ? 6 : id === "bosse" ? 10 : 14, opacity: 1, lineCap: "butt" }).bindTooltip(`${f[1]}, ${BOSSES_TAILLE[id]}`).addTo(couche);
  }
  for (const x of vue.runs)
    L.polyline(objetsBord(x.side, x.from_m, x.to_m, objetsEcart(x)), { ...trait, color: (objetsFiche(x.kind) || [0, 0, "#c77700"])[2], weight: 5, opacity: 0.95 })
      .bindTooltip([photosNom(x.kind), TAILLES[x.kind] ? tailleTexte(x.kind, tailleDe(x)) : ""].filter(Boolean).join(" : "), { sticky: true }).addTo(couche);
  poigneesMontrer();
  if (objets.touche) { // l'objet qu'on modifie
    const { arbre, run, rallye } = objets.touche.quoi, halo = { ...trait, color: "#fff", opacity: 0.6, interactive: false };
    if (rallye) L.circleMarker(ll(rallyeCentre(rallye)), { ...halo, radius: 13, weight: 4, fill: false }).addTo(couche);
    else if (arbre) L.circleMarker([arbre.at[1], arbre.at[0]], { ...halo, radius: 11, weight: 4, fill: false }).addTo(couche);
    else L.polyline(objetsBord(run.side, run.from_m, run.to_m, objetsEcart(run)), { ...halo, weight: 14 }).addTo(couche);
  }
  photos.liste.forEach((p, i) =>
    L.circleMarker([p.lat, p.lon], { ...trait, radius: i === photos.i ? 9 : 5, color: "#fff", weight: i === photos.i ? 3 : 2, fillColor: i === photos.i ? "#c62828" : "#111", fillOpacity: 1 })
      .bindTooltip("Photo").on("click", () => photosAller(i)).addTo(couche));
  if (bouger && photos.liste.length) {
    const p = photos.liste[photos.i], z = Math.max(map.getZoom(), 17);
    // la photo couvre le bas de la carte : le point reste au milieu de ce qui se voit
    map.setView(map.unproject(map.project([p.lat, p.lon], z).add([0, map.getSize().y * 0.25]), z), z, { animate: false });
  }
  photosImage();
}
function photosImage() {
  const p = photos.liste[photos.i];
  photosBoite.hidden = !p || rapide.vue !== "photos";
  if (!p) return;
  let ecran = photosBoite.querySelector(".ecran");
  if (photosBoite.dataset.image !== p.image) {
    photosBoite.dataset.image = p.image;
    ecran = p.tout ? el("div", { className: "ecran tout" }) : el("img", { className: "ecran", src: p.image, alt: "Photo de la route" });
    if (p.tout) {
      ecran.style.backgroundImage = `url("${encodeURI(decodeURI(p.image)).replace(/"/g, "%22")}")`;
      ecran.onpointerdown = (e) => {
        ecran.setPointerCapture(e.pointerId);
        let x = e.clientX;
        ecran.onpointermove = (v) => {
          photos.yaw = photosAngle(photos.yaw - ((v.clientX - x) * 360) / (ecran.clientHeight * 4));
          x = v.clientX;
          photosTourner(ecran);
        };
        ecran.onpointerup = ecran.onpointercancel = () => (ecran.onpointermove = null);
      };
    } else ecran.onerror = () => ecran.replaceWith(rtexte("Cette photo n'a pas pu être chargée.", "ecran"));
    const date = p.date ? p.date.toLocaleDateString("fr-FR", { month: "long", year: "numeric" }) : "date inconnue";
    photosBoite.replaceChildren(ecran, el("div", { className: "credit", textContent: `${p.auteur} · ${date} · Panoramax${p.licence ? ` (${p.licence})` : ""}` }));
    photosBoite.append(el("div", { className: "sens" }));
  }
  if (p.tout) photosTourner(ecran);
  photosSens();
}
// une image à 360° : 4 hauteurs de large, on en voit la tranche du milieu
function photosTourner(ecran) {
  const large = ecran.clientHeight * 4;
  ecran.style.backgroundSize = `${large}px ${ecran.clientHeight * 2}px`;
  ecran.style.backgroundPosition = `${ecran.clientWidth / 2 - (photos.yaw / 360 + 0.5) * large}px ${-ecran.clientHeight / 2}px`;
  photosSens();
}
function photosSens() {
  const a = Math.abs(photosRegard());
  const s = photosBoite.querySelector(".sens");
  if (s) s.textContent = a < 60 ? "Vue vers l'arrivée" : a > 120 ? "Vue vers le départ" : "Vue sur le côté";
}

function photosVue() {
  const n = photos.liste.length;
  const outil = ([id, nom, couleur]) =>
    el("button", { type: "button", className: `outil${objets.outil === id ? " choisi" : ""}`, ariaPressed: objets.outil === id, onclick: () => objetsChoisir(id) },
      couleur ? el("span", { className: "pastille", style: `background:${couleur}` }) : null, nom);
  const onglets = [["objets", "Objets"], ["route", "Route"], ["decor", "Décor"], ["effacer", "Effacer"]];
  const box = [
    el("div", { className: "onglets", role: "tablist" }, ...onglets.map(([id, nom]) =>
      el("button", { type: "button", role: "tab", ariaSelected: objets.onglet === id, className: objets.onglet === id ? "choisi" : "", textContent: nom, onclick: () => {
        objets.onglet = id;
        objetsChoisir(null);
        if (id === "effacer") objetsChoisir("gomme");
      } }))),
    el("p", { id: "objets-aide", className: "objets-aide" }),
  ];
  const grille = (liste) => el("div", { className: "outils" }, ...liste.map(outil));
  // des sections, une seule ouverte à la fois ; `cle` : où objets garde laquelle
  const sections = (cle, liste) => liste.map(([id, nom, contenu]) => {
    const titre = el("summary", { textContent: nom });
    titre.onclick = (e) => {
      e.preventDefault();
      objets[cle] = objets[cle] === id ? null : id;
      rapideDessiner();
    };
    return el("details", { className: "section", open: objets[cle] === id }, titre, ...contenu);
  });
  const teinte = (cle, liste, vide) => {
    const s = el("select", {}, el("option", { value: "", textContent: vide }), ...liste.map((c) => el("option", { value: c, textContent: TEINTES_NOMS[c] })));
    s.value = objets.teintes[cle] || "";
    s.onchange = () => (objets.teintes[cle] = s.value);
    return el("label", { className: "rapide-champ" }, "Couleur", s);
  };
  if (objets.onglet === "objets") {
    const modele = objets.outil && (objetsFiche(objets.outil)?.[5] || {}).model;
    const couleurs = objets.outil === "tape" ? teinte("tape", TEINTES.tape, "Rouge et blanc") : TEINTES[modele] ? teinte(modele, TEINTES[modele], "Au hasard") : null;
    box.push(...sections("famille", FAMILLES.map(([id, nom]) => {
      const liste = id === "ensembles" ? ENSEMBLES : OBJETS.filter((x) => x[4] === id);
      return [id, nom, [grille(liste), ...(couleurs && liste.some((x) => x[0] === objets.outil) ? [couleurs] : [])]];
    })), el("div", { className: "outils seul" }, outil(["taille", "Modifier un objet posé"])));
    const choisi = objets.touche, id = choisi ? choisi.kind : objets.outil;
    if (choisi) {
      const nom = (objetsFiche(id) || [0, photosNom(id)])[1];
      if (choisi.quoi.rallye)
        box.push(el("h4", { textContent: rallyeFiche(choisi.quoi.rallye)?.[1] || t(`props.kind.${id}`) }),
          el("div", { className: "rapide-rang" }, rbouton("↺ Tourner", rapideOser(() => rallyeTourner(-15)), { id: "tourner-g" }), rbouton("Tourner ↻", rapideOser(() => rallyeTourner(15)), { id: "tourner-d" })));
      else if (TAILLES[id]) box.push(el("h4", { textContent: `Taille : ${nom.toLowerCase()}` }), taillesChamps(id, choisi.t),
        el("div", { className: "rapide-rang" }, rbouton("Celui-ci", rapideOser(() => tailleAppliquer(false)), { id: "taille-un" }), rbouton("Tous les mêmes", rapideOser(() => tailleAppliquer(true)), { id: "taille-tous" })));
    } else if (TAILLES[id])
      box.push(el("h4", { textContent: "Taille des prochains" }), taillesChamps(id, objets.tailles[id] || (objets.tailles[id] = {})));
    if (TAILLES_GENRES.includes(id)) box.push(rtexte(`${["wall", "parapet"].includes(id) ? "Hauteur au-dessus de la route. " : ""}La vue 3D ne montre la taille choisie qu'après l'installation.`, "muted small"));
  }
  else if (objets.onglet === "route")
    box.push(
      grille(CHRONO), el("div", { className: "outils seul" }, ...PROLONGER.map(outil)),
      ...sections("section", [
        ["sols", "Revêtement", [grille(SOLS)]],
        ["forme", "Largeur et forme", [grille(ROUTES)]],
        ["plat", "Aplanir (fausses bosses)", platVue()],
        ["bosses", "Ajouter une bosse", [grille(OBJETS.filter((x) => x[3] === "bosse"))]],
        ["lignes", "Lignes peintes (sur l'asphalte)", [
          lignesChoix(rapideOser(async () => {
            await lignesEcrire(rapideSpeciale(), rapide.options.lignes);
            terrain.markUnsaved(rapideSpeciale());
            photos.change = true;
            objetsAide();
          }), "Partout"),
          el("h4", { textContent: "Sur une portion" }), grille(PEINDRE)]],
      ]));
  else if (objets.onglet === "decor") box.push(...decorVue());
  else box.push(el("div", { className: "outils gommes" }, ...OBJETS_GOMMES.map(outil)));
  if (objets.outil && objets.rally.drives.length && (PAR_CONDUITE.includes((objetsFiche(objets.outil)?.[5] || {}).kind) || ["e-epingle", "e-chicane", "e-annonce"].includes(objets.outil)))
    box.push(rtexte("Cet objet sera dans la spéciale complète seulement, pas dans ses variantes.", "muted small"));
  if (["sinueuse", "droite"].includes(objets.outil)) box.push(rtexte("La route quitte son vrai tracé : à flanc de montagne, elle peut monter et descendre brusquement. Mieux vaut un terrain assez plat.", "muted small"));
  if (BOSSES[objets.outil]) box.push(rtexte("Le copilote l'annonce. La route est soulevée à l'installation dans le jeu : la vue 3D ne la montre qu'après.", "muted small"));
  if (!photos.ouvertes) box.push(rbouton("Montrer les vraies photos de la route", rapideOser(photosCharger)));
  else {
    if (photos.etat) box.push(el("p", { id: "photos-etat", className: "muted small", textContent: photos.etat }));
    if (n)
      box.push(
        el("div", { className: "rapide-rang" },
          rbouton("◀ Photo", () => photosAller(photos.i - 1), { disabled: !photos.i }),
          rbouton("Photo ▶", () => photosAller(photos.i + 1), { disabled: photos.i === n - 1 })),
        rtexte(`Photo ${photos.i + 1} sur ${n}, points noirs sur la carte.${photos.partiel ? " Recherche incomplète." : ""}`, "muted small"),
        rbouton("Cacher les photos", () => {
          photos.tour++;
          Object.assign(photos, { ouvertes: false, liste: [], i: 0 });
          rapideDessiner();
          photosMontrer();
        }, { className: "rapide-lien" }));
  }
  const annuler = rbouton("Annuler", rapideOser(objetsAnnuler), { id: "objets-annuler", disabled: !objets.passe.length });
  const retour = rbouton("Retour", () => {
    photosFermer();
    rapide.vue = "modifier";
    rapideDessiner();
  });
  const appliquer = rbouton("Appliquer et regénérer", () => {
    photosFermer();
    photos.change = false;
    objets.ligne = null; // la génération mesure la nouvelle
    rapideRegenerer();
  }, { id: "objets-appliquer", className: "primary rapide-gros", disabled: !photos.change });
  box.push(el("div", { className: "rapide-bas" }, el("div", { className: "rapide-rang" }, annuler, retour), appliquer));
  return box;
}
document.addEventListener("keydown", (e) => {
  if (!rapide.on || rapide.vue !== "photos" || document.querySelector("dialog[open]")) return;
  if (e.key === "Escape" && objets.outil) {
    e.stopPropagation();
    return objetsLacher();
  }
  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "z") {
    e.preventDefault();
    e.stopPropagation();
    return objetsAnnuler().catch((err) => reportError(err.message));
  }
  if (!photos.liste.length || e.target.closest("input, select, textarea, dialog")) return;
  if (e.key !== "ArrowLeft" && e.key !== "ArrowRight") return;
  e.preventDefault();
  e.stopPropagation();
  photosAller(photos.i + (e.key === "ArrowRight" ? 1 : -1));
}, true);
map.on("resize", () => rapide.vue === "photos" && !photosBoite.hidden && photosImage());

// ---------- l'affichage ----------
const rapideBoite = el("div", { id: "rapide" });
const rapideBascule = el("button", { id: "rapide-mode", type: "button" });
const rbouton = (texte, clic, plus = {}) => {
  const b = el("button", { type: "button", textContent: texte, ...plus });
  b.onclick = clic;
  return b;
};
const rtexte = (texte, classe = "") => el("p", { className: classe, textContent: texte });
const rcase = (cle, texte) => {
  const c = el("input", { type: "checkbox", checked: rapide.options[cle] });
  c.onchange = () => (rapide.options[cle] = c.checked);
  return el("label", { className: "rapide-case" }, c, ` ${texte}`);
};

function rapideCompte() {
  const n = drawing.pts.length + drawing.queue.length;
  const compte = $("rapide-compte");
  if (!compte) return;
  const passages = Math.max(0, n - 2);
  compte.textContent = !n
    ? "Cliquez sur la carte pour placer le départ."
    : n === 1
      ? "Départ placé. Cliquez les points de passage, dans l'ordre."
      : `${drawing.lengthText()} · ${passages} point${passages > 1 ? "s" : ""} de passage. Le dernier point est l'arrivée.`;
  if (ign.trace) compte.textContent += " OpenStreetMap ne répond pas : le tracé suit les routes de l'IGN.";
  $("rapide-go").disabled = n < 2;
  $("rapide-moins").disabled = !n;
}
function rapideDetail() {
  const d = $("rapide-detail");
  if (d) d.textContent = rapide.detail;
}

// ---------- importer, exporter ----------
// Le petit zip du rallye : l'appli sait le faire. Le reste (importer un zip, exporter une seule spéciale ou avec les
// données) demande d'écrire dans les dossiers : partage.ps1, que l'installation relie à deux liens.
async function rapideSauver() {
  if (state.file && anyEdits()) await saveFile();
  return !(state.file && anyEdits());
}
async function rapideExporter() {
  if (!(await rapideSauver())) return;
  const r = await api("pack_project");
  if (!r) return;
  rapide.partage = `Zip prêt (${fmtBytes(r.bytes)}) : ${r.path}. Sur l'autre PC : « Importer un rallye ou une spéciale ».`;
  rapideDessiner();
}
async function rapideOutil(quoi) {
  if (!(await rapideSauver())) return;
  window.open(`acr-ssg-${quoi}:`, "_blank");
  rapide.partage = `Une fenêtre s'ouvre pour ${quoi} : suivez-la.${quoi === "importer" ? " Le rallye s'ouvrira ici ensuite." : ""} Rien ne s'ouvre ? Double-cliquez sur ${quoi === "importer" ? "Importer" : "Exporter"}-un-rallye.cmd, dans le dossier du zip d'installation.`;
  rapideDessiner();
}
// ---------- une nouvelle version ----------
// Lue sur GitHub à l'ouverture, puis toutes les heures. Rien ne se télécharge sans un clic : maj.ps1 s'en charge.
const MAJ_ICI = "1.3"; // comme version.txt
const MAJ_DEPOT = "CaptainGrosCHEH/ACRSimpleSpecialGenerator";
const maj = { neuve: null, tard: "", dit: "", lancee: false };
const majNumeros = (v) => (/^\d+(\.\d+){1,2}$/.test(v || "") ? v.split(".").map(Number) : null);
function majPlus(a, b) { // a plus récente que b
  const x = majNumeros(a), y = majNumeros(b);
  if (!x || !y) return false;
  const i = [0, 1, 2].find((k) => (x[k] || 0) !== (y[k] || 0));
  return i != null && (x[i] || 0) > (y[i] || 0);
}
const majMontrer = () => ["accueil", "fini"].includes(rapide.vue) && !rapideBoite.contains(document.activeElement && /INPUT|SELECT|TEXTAREA/.test(document.activeElement.tagName) ? document.activeElement : null) && rapideDessiner();
async function majChercher(bouton = false) {
  try {
    const r = await fetch(`https://raw.githubusercontent.com/${MAJ_DEPOT}/main/nouveautes.json`, { cache: "no-store", signal: AbortSignal.timeout(15000) });
    if (!r.ok) throw new Error(`${r.status}`);
    const n = await r.json();
    maj.neuve = majPlus(n.version, MAJ_ICI) ? { version: n.version, quoi: String(n.quoi || "").slice(0, 300) } : null;
    if (bouton) {
      maj.tard = "";
      maj.dit = maj.neuve ? "" : "Il n'y a pas de version plus récente.";
    }
  } catch {
    if (!bouton) return; // sans connexion, on n'en parle pas
    maj.dit = "GitHub ne répond pas : réessayez plus tard.";
  }
  if (bouton) rapideDessiner();
  else majMontrer();
}
async function majLancer() {
  if (rapide.occupe || !(await rapideSauver())) return;
  maj.lancee = true;
  window.open("acr-ssg-maj:", "_blank");
  rapideDessiner();
}
function majVue() {
  if (!maj.neuve || maj.tard === maj.neuve.version || !["accueil", "fini"].includes(rapide.vue)) return null;
  const aLaMain = rbouton("Télécharger à la main", rapideOser(() => window.pywebview.api.open_url(`https://github.com/${MAJ_DEPOT}#installer`)), { className: "rapide-lien" });
  return el("div", { id: "rapide-maj" },
    el("strong", { textContent: `Version ${maj.neuve.version} disponible` }),
    maj.neuve.quoi ? rtexte(maj.neuve.quoi, "small") : null,
    ...(maj.lancee
      ? [rtexte("Une fenêtre s'ouvre : elle télécharge, ferme l'appli, l'installe et la rouvre. Si on vous demande d'ouvrir PowerShell, acceptez.", "small"), rtexte("Rien ne s'ouvre ?", "muted small"), aLaMain]
      : [rtexte("L'appli se fermera, puis se rouvrira. ACR Map Generator est mis à jour aussi s'il le faut. Vos rallyes ne bougent pas.", "muted small"),
        el("div", { className: "rapide-rang" }, rbouton("Mettre à jour", rapideOser(majLancer), { className: "primary" }), rbouton("Plus tard", () => {
          maj.tard = maj.neuve.version;
          rapideDessiner();
        }))]));
}
const majPied = () => el("p", { className: "muted small" }, `Version ${MAJ_ICI}. `, rbouton("Chercher une mise à jour", rapideOser(() => majChercher(true)), { className: "rapide-lien", id: "rapide-chercher" }), maj.dit ? ` ${maj.dit}` : "");

function rapideEchanges(ouvert) {
  const d = el("details", { className: "section", open: !!rapide.echanges }, el("summary", { textContent: "Importer / Exporter" }),
    rbouton("Importer un rallye ou une spéciale (zip)", rapideOser(() => rapideOutil("importer")), { id: "rapide-importer" }),
    rbouton("Importer un tracé (GPX, KML)", () => $("np-file").click(), { id: "rapide-trace" }),
    ...(ouvert && state.outlines.length ? [
      rbouton("Exporter ce rallye (petit zip)", rapideOser(rapideExporter), { id: "rapide-exporter" }),
      rbouton("Exporter une spéciale, ou avec les données", rapideOser(() => rapideOutil("exporter")), { id: "rapide-exporter-plus" }),
    ] : []),
    ...(rapide.partage ? [rtexte(rapide.partage, "muted small")] : []));
  d.ontoggle = () => (rapide.echanges = d.open);
  return d;
}

function rapideListe() {
  const nom = state.file.location.name || state.file.location.id;
  return el(
    "ul",
    { className: "rapide-liste" },
    ...state.outlines.map((o) => {
      const reprendre = rbouton("Tout refaire", () => {
        if (!confirm("Tout refaire ? Les décors sont replacés automatiquement : vos corrections au bord de la route sont perdues.")) return;
        rapide.id = o.stage_id;
        rapide.nom = o.place || nom;
        rapideLancer();
      });
      const modifier = rbouton("Modifier", rapideOser(() => rapideOuvrirModifier(o)));
      const installer = rbouton("Installer dans le jeu", rapideOser(async () => {
        const { file } = await api("variants", o.label); // un tracé tout juste importé (GPX, KML) : tout reste à faire
        rapide.id = o.stage_id;
        rapide.nom = o.place || nom;
        rapide.options.installer = true;
        rapideLancer(null, file ? ["recuperer", "generer"] : null); // ce qui est déjà fait est passé
      }));
      const etat = (state.fetch || {})[o.label];
      return el("li", {}, el("span", { textContent: `${shown(o)}${o.place ? ` · ${o.place}` : ""}` }),
        etat && etat.state === "current" ? el("span", { className: "muted small", textContent: "Relief déjà téléchargé, gardé sur ce PC" }) : null,
        el("span", { className: "rapide-rang" }, installer, modifier, reprendre));
    }),
  );
}
function rapideAccueil() {
  const ouvert = state.file && state.file.location;
  const box = [];
  if (ouvert) {
    const nom = ouvert.name || ouvert.id;
    box.push(el("h2", { textContent: nom }));
    if (state.outlines.length)
      box.push(
        rapideListe(),
      );
    const champ = el("input", { type: "text", placeholder: "ex. Col de la Bonette", spellcheck: false });
    const form = el("form", {}, el("label", {}, "Nom de la spéciale", champ), el("button", { className: "primary rapide-gros", textContent: "Ajouter une spéciale" }));
    form.onsubmit = (e) => {
      e.preventDefault();
      rapideTracer(champ.value.trim() || nom).catch((err) => reportError(err.message));
    };
    box.push(form);
    if (state.outlines.length)
      box.push(rtexte("Au même endroit que ce rallye ? Ajoutez la spéciale ici plutôt que dans un nouveau rallye : le relief déjà téléchargé resservira.", "muted small"));
    box.push(el("hr"));
  }
  box.push(el("h2", { textContent: ouvert ? "Nouveau rallye" : "Créer une spéciale" }));
  if (!ouvert) box.push(rtexte("Donnez-lui un nom, posez vos points de passage sur la carte, et l'appli fait le reste.", "muted"));
  const nom = el("input", { type: "text", required: true, placeholder: "ex. Col de Turini", spellcheck: false });
  const pays = el("select", {}, ...countries().filter((c) => Intl.getCanonicalLocales(`und-${c.code}`)[0] === `und-${c.code}`).map((c) => el("option", { value: c.code, textContent: c.name })));
  pays.value = "FR";
  const erreur = el("p", { className: "rapide-erreur", hidden: true });
  const form = el("form", {}, el("label", {}, "Nom", nom), el("label", {}, "Pays", pays), erreur, el("button", { className: `${ouvert ? "" : "primary "}rapide-gros`, textContent: "Placer les points sur la carte" }));
  form.onsubmit = async (e) => {
    e.preventDefault();
    try {
      await rapideCommencer(nom.value.trim(), pays.value);
    } catch (err) {
      erreur.textContent = /already|there is a project/.test(err.message) ? "Un rallye porte déjà ce nom : choisissez-en un autre, ou ouvrez-le ci-dessous." : err.message;
      erreur.hidden = false;
    }
  };
  box.push(form, rbouton("Ouvrir un rallye existant…", () => $("open").click(), { className: "rapide-lien" }), rapideEchanges(ouvert), majPied());
  return box;
}

// les choix communs au tracé et à Modifier
function rapideChoix(decor = true) { // decor : à la création ; ensuite, c'est l'onglet Décor
  const o = rapide.options;
  const s = el("select", {}, ...RAPIDE_REVETEMENTS.map(([value, textContent]) => el("option", { value, textContent })));
  if (o.revetement === "garder") s.prepend(el("option", { value: "garder", textContent: "Garder les revêtements actuels" }));
  s.value = o.revetement;
  s.onchange = () => (o.revetement = s.value);
  const region = el("select", {}, ...RAPIDE_REGIONS.map(([value, textContent]) => el("option", { value, textContent })));
  if (o.region === "garder") region.prepend(el("option", { value: "garder", textContent: "Garder le style actuel" }));
  region.value = o.region;
  region.onchange = () => (o.region = region.value);
  const choisir = (cle, nom, liste, garder) => {
    const c = el("select", {}, ...liste.map(([value, textContent]) => el("option", { value, textContent })));
    if (o[cle] === "garder") c.prepend(el("option", { value: "garder", textContent: garder }));
    c.value = o[cle];
    c.onchange = () => (o[cle] = c.value);
    return el("label", { className: "rapide-champ" }, nom, c);
  };
  return [
    rcase("reel", "Ajouter les vrais murs, clôtures, glissières et haies"),
    rcase("inverse", "Ajouter le sens inverse"),
    rcase("courte", "Ajouter une version courte (la moitié du milieu)"),
    el("label", { className: "rapide-champ" }, "Revêtement", s),
    lignesChoix(),
    ...(decor ? [
      el("label", { className: "rapide-champ" }, "Maisons et arbres", region),
      choisir("sol", "Sol", SOLS_ASPECT, "Garder le sol actuel"),
      choisir("qualite", "Qualité du décor", QUALITES, "Garder mes réglages"),
    ] : []),
  ];
}
async function rapideOuvrirModifier(o) {
  rapide.id = o.stage_id;
  rapide.nom = o.place || (state.file.location && state.file.location.name) || shown(o);
  if (state.route3d) setRouteView("");
  if (state.stage !== o) await selectStage(o);
  const v = await api("variants", o.label);
  if (!v.file) throw new Error("Générez d'abord cette spéciale.");
  Object.assign(rapide.options, {
    revetement: rapideLireRevetement(o),
    reel: false,
    region: "garder",
    lignes: await lignesLire(o),
    qualite: "garder", // l'onglet Décor s'en charge
    sol: "garder",
    inverse: v.full_turned,
    courte: v.variants.some(rapideEstCourte),
  });
  rapide.vue = "modifier";
  rapideDessiner();
}
const rapideRegenerer = () => rapideLancer(null, ["modifier", "generer"]);
const rapideOser = (faire) => () => Promise.resolve(faire()).catch((e) => reportError(e.message));
function rapideVueModifier() {
  return [
    el("h2", { textContent: `Modifier ${rapide.nom}` }),
    ...rapideChoix(false),
    rcase("installer", "Installer dans le jeu à la fin"),
    rbouton("Changer la route, les objets et le décor", rapideOser(objetsOuvrir), { className: "rapide-gros" }),
    rbouton("Appliquer et regénérer", rapideRegenerer, { className: "primary rapide-gros" }),
    rbouton("Retour", rapideRetour, { className: "rapide-lien" }),
  ];
}

function rapideVueTrace() {
  const options = el(
    "details",
    {},
    el("summary", { textContent: "Options" }),
    rcase("arbres", "Arbres et bâtiments réels"),
    rcase("bords", "Fossés, murs et glissières selon le relief"),
    rcase("rallye", "Panneaux, rubalise et spectateurs"),
    rcase("installer", "Installer dans le jeu à la fin"),
    ...rapideChoix(),
  );
  return [
    el("h2", { textContent: rapide.nom }),
    el("p", { id: "rapide-compte" }),
    el("ul", { className: "muted rapide-aide" },
      el("li", { textContent: "Le tracé suit les routes entre deux points. S'il prend le mauvais chemin, ajoutez un point sur la bonne route." }),
      el("li", { textContent: "Glissez un point ou le tracé pour corriger." }),
      el("li", { textContent: "Clic droit : enlever le dernier point. Molette : zoom." })),
    el("p", { id: "rapide-detail", className: "muted" }),
    options,
    rbouton("Générer la spéciale", () => rapideTerminer().catch((e) => reportError(e.message)), { id: "rapide-go", className: "primary rapide-gros", disabled: true }),
    el("div", { className: "rapide-rang" },
      rbouton("Enlever le dernier point", () => drawing.undo(), { id: "rapide-moins", disabled: true }),
      rbouton("Abandonner", () => drawing.cancel())),
  ];
}

function rapideListeEtapes() {
  return el(
    "ol",
    { className: "rapide-etapes" },
    ...rapide.etapes.map((e) =>
      el("li", { className: e.etat },
        el("span", { className: "marque", textContent: e.etat === "fait" ? "✓" : e.etat === "echec" ? "✗" : "" }),
        el("div", {},
          el("div", { textContent: RAPIDE_ETAPES[e.cle] }),
          e.etat === "cours" && rapide.preparation ? el("div", { className: "muted small", textContent: rapide.preparation }) : null,
          e.etat === "cours" ? el("div", { id: "rapide-detail", className: "muted small", textContent: rapide.detail }) : null)),
    ),
  );
}
function rapideVueTravail() {
  const box = [el("h2", { textContent: rapide.nom }), rapideListeEtapes()];
  if (rapide.occupe) {
    box.push(rtexte("Vous pouvez laisser tourner. La première fois, le téléchargement peut être long.", "muted"));
    box.push(rbouton(rapide.stop ? "Arrêt après cette étape…" : "Arrêter", rapideArreter, { disabled: rapide.stop }));
  } else {
    const ratee = rapide.etapes.find((e) => e.etat === "echec");
    box.push(el("p", { className: "rapide-erreur", textContent: rapide.erreur }));
    if (rapide.coupure) box.push(...coupureVue());
    else box.push(rbouton("Reprendre", () => rapideLancer(ratee && ratee.cle), { className: "primary rapide-gros" }));
    box.push(el("div", { className: "rapide-rang" }, rbouton("Voir le journal", () => $("log-toggle").click()), rbouton("Accueil", rapideRetour)));
  }
  return box;
}

const RAPIDE_CONSIGNES = {
  game: "Assetto Corsa Rally est introuvable. Indiquez son dossier dans les Réglages.",
  pwsh: "PowerShell 7 manque (gratuit, de Microsoft). Collez cette ligne dans un terminal Windows, puis relancez l'appli :",
  work: "Choisissez dans les Réglages un dossier de travail du builder, sur le même disque que le jeu.",
  closed: "Fermez Assetto Corsa Rally.",
};
function rapideVueManque() {
  const aFaire = rapide.manque.filter((q) => !q.fix);
  const auto = rapide.manque.filter((q) => q.fix);
  const box = [el("h2", { textContent: "Votre spéciale est générée" }), rtexte("Avant de l'installer dans le jeu, il reste :")];
  box.push(
    el("ul", { className: "rapide-aide" },
      ...aFaire.map((q) => el("li", {}, RAPIDE_CONSIGNES[q.key] || `${reqTitle(q)} : ${q.detail || "manquant"}`, q.command ? el("code", { textContent: q.command }) : null)),
      auto.length ? el("li", { textContent: "Une préparation automatique, une seule fois par version du jeu. Le jeu s'ouvre puis se ferme tout seul : n'y touchez pas." }) : null),
  );
  if (aFaire.some((q) => q.settings)) box.push(rbouton("Ouvrir les Réglages", () => state.showSettings()));
  box.push(
    rbouton(aFaire.length ? "C'est fait, continuer" : "Préparer le jeu et installer", () => {
      rapide.prepare = true;
      rapideLancer("installer");
    }, { className: "primary rapide-gros" }),
  );
  box.push(rbouton("Plus tard", rapideRetour, { className: "rapide-lien" }));
  return box;
}

// une étape de l'installation qui plante laisse la spéciale telle quelle : le journal seul le disait
const RAPIDE_ETAPES_PACK = { talus: "bord de route", "contrôle": "contrôle de la chaussée", maisons: "maisons", bord: "murets et poteaux", foret: "essences des arbres", paysage: "paysage au loin", horizon: "horizon", "détails": "détails du paysage" };
function rapidePlantees(texte) {
  const lignes = (texte == null ? ($("log") || {}).textContent || "" : texte).split("\n");
  let de = -1;
  lignes.forEach((l, i) => { if (/: spec\s*$/.test(l)) de = i; });
  if (de < 0) return [];
  return [...new Set(lignes.slice(de).map((l) => /^\s*(\S+) : (laissé tel quel|non fait) \(/.exec(l)).filter(Boolean).map((m) => RAPIDE_ETAPES_PACK[m[1]] || m[1]))];
}
function rapideVueFini() {
  const o = rapideSpeciale();
  const box = [el("h2", { textContent: `${rapide.nom} est prête` })];
  box.push(rtexte(rapide.installe ? "Elle est dans le menu du jeu. Elle se joue hors ligne." : "Elle est générée, mais pas encore dans le jeu."));
  if (rapide.infos.length) box.push(el("ul", { className: "rapide-aide" }, ...rapide.infos.map((n) => el("li", { textContent: n }))));
  const plantees = rapidePlantees();
  if (plantees.length) box.push(el("p", { className: "rapide-erreur", textContent: `Des corrections n'ont pas pu se faire à cette installation : ${plantees.join(", ")}. La spéciale roule, mais avec les défauts de l'appli. Copiez le journal (en haut à droite) et envoyez-le.` }));
  if (rapide.notes.length) box.push(el("ul", { className: "rapide-aide avis" }, ...rapide.notes.map((n) => el("li", { textContent: n }))));
  if (rapide.installe) box.push(rbouton("▶ Rouler dans le jeu", () => openTestPlay(o), { className: "primary rapide-gros" }));
  else
    box.push(rbouton("Installer dans le jeu", () => {
      if (!rapide.etapes.some((e) => e.cle === "installer")) rapide.etapes.push({ cle: "installer", etat: "" });
      rapideLancer("installer");
    }, { className: "primary rapide-gros" }));
  box.push(rbouton(state.route3d ? "Revenir à la carte" : "Voir en 3D", () => {
    setRouteView(state.route3d ? "" : "3d");
    rapideDessiner();
  }));
  box.push(rbouton("Changer la route, les objets et le décor", rapideOser(async () => {
    await rapideOuvrirModifier(o);
    await objetsOuvrir();
  })));
  box.push(rbouton("Autres modifications", rapideOser(() => rapideOuvrirModifier(o))));
  box.push(rbouton("Créer une autre spéciale", rapideRetour, { className: "rapide-lien" }));
  return box;
}

function rapideRetour() {
  photosFermer();
  coupureOublier();
  if (state.route3d) setRouteView("");
  rapide.vue = "accueil";
  rapideDessiner();
}

function rapideDessiner() {
  document.body.classList.toggle("rapide", rapide.on);
  rapideBascule.textContent = rapide.on ? "Mode avancé" : "Mode simple";
  if (!rapide.on) return;
  const vues = { accueil: rapideAccueil, trace: rapideVueTrace, travail: rapideVueTravail, manque: rapideVueManque, fini: rapideVueFini, modifier: rapideVueModifier, photos: photosVue };
  rapideBoite.replaceChildren(...[majVue(), ...vues[rapide.vue]()].filter(Boolean));
  if (rapide.vue === "trace") rapideCompte();
  if (rapide.vue === "photos") objetsAide();
}
rapideBascule.onclick = () => {
  if (rapide.on && drawing.on) {
    drawing.cancel();
    if (drawing.on) return;
  }
  if (rapide.vue === "photos") {
    photosFermer();
    rapide.vue = "modifier";
  }
  rapide.on = !rapide.on;
  try {
    localStorage.setItem("rapide", rapide.on ? "1" : "0");
  } catch {}
  if (rapide.on && state.stepNo !== STEP.route) setStep(STEP.route);
  rapideDessiner();
  map.invalidateSize();
};
// un projet ouvert depuis l'accueil (Ouvrir…, double-clic sur un .acrmg) : ses spéciales s'y affichent
const rapideOuvrir = openFile;
openFile = async function (...a) {
  rapide.partage = "";
  await rapideOuvrir(...a);
  if (rapide.vue === "accueil") rapideDessiner();
};
// ce qui est déjà téléchargé, connu un peu après l'ouverture : seule la liste est redessinée, on tape peut-être un nom
const rapideRecup = refreshFetch;
refreshFetch = async function (...a) {
  await rapideRecup(...a);
  const l = rapide.vue === "accueil" && rapideBoite.querySelector(".rapide-liste");
  if (l) l.replaceWith(rapideListe());
};

document.head.append(
  el("style", {
    textContent: `
body.rapide #steps, body.rapide #topbar, body.rapide #new-project, body.rapide #open, body.rapide #save, body.rapide #export-kml,
body.rapide #project-title, body.rapide #aside > :not(#rapide), body.rapide #route-views, body.rapide .map-tools, body.rapide #legend { display: none !important; }
body:not(.rapide) #rapide { display: none; }
#rapide { display: flex; flex-direction: column; gap: 12px; padding: 12px 2px; font-size: 15px; line-height: 1.45; }
#rapide h2 { font-size: 20px; margin: 0; } #rapide p { margin: 0; } #rapide hr { width: 100%; border: 0; border-top: 1px solid var(--line); margin: 6px 0; }
#rapide form { display: flex; flex-direction: column; gap: 10px; }
#rapide form label { display: flex; flex-direction: column; gap: 4px; font-size: 13px; color: var(--muted); }
#rapide form input, #rapide form select { font-size: 15px; padding: 8px; color: var(--text); width: 100%; box-sizing: border-box; }
#rapide .rapide-gros { padding: 12px; font-size: 16px; font-weight: 600; }
#rapide .rapide-lien { background: none; border: 0; color: var(--accent); padding: 4px; text-decoration: underline; cursor: pointer; }
#rapide .rapide-rang { display: flex; gap: 8px; } #rapide .rapide-rang button { flex: 1; }
#rapide .rapide-case { display: block; padding: 4px 0; } #rapide summary { cursor: pointer; }
#rapide .rapide-aide { margin: 0; padding-left: 18px; font-size: 13px; } #rapide .rapide-aide li { margin: 4px 0; }
#rapide .avis { color: var(--warn); } #rapide code { display: block; margin-top: 6px; padding: 8px; background: var(--bg); overflow-wrap: anywhere; user-select: all; }
#rapide details.section > button { display: block; box-sizing: border-box; width: calc(100% - 16px); margin: 0 8px 8px; padding: 8px; }
#rapide-maj { border: 1px solid var(--accent, #2a6a8c); border-radius: 6px; padding: 12px; display: flex; flex-direction: column; gap: 8px; } #rapide-maj p { margin: 0; }
#rapide .rapide-erreur { color: var(--error); overflow-wrap: anywhere; }
#rapide .rapide-liste { list-style: none; margin: 0; padding: 0; } #rapide .rapide-liste li { display: flex; flex-direction: column; gap: 6px; padding: 8px 0; }
#rapide .rapide-etapes { list-style: none; margin: 0; padding: 0; } #rapide .rapide-etapes li { display: flex; gap: 10px; padding: 8px 0; color: var(--muted); }
#rapide .rapide-etapes li.cours, #rapide .rapide-etapes li.fait, #rapide .rapide-etapes li.echec { color: var(--text); }
#rapide .marque { width: 18px; height: 18px; flex: none; border-radius: 50%; border: 2px solid var(--line); box-sizing: border-box; display: grid; place-items: center; font-size: 12px; margin-top: 2px; }
#rapide li.fait .marque { background: #2e9e4f; border-color: #2e9e4f; color: #fff; } #rapide li.echec .marque { background: var(--error); border-color: var(--error); color: #fff; }
#rapide li.cours .marque { border-color: var(--accent); border-top-color: transparent; animation: rapide-tour 1s linear infinite; }
@keyframes rapide-tour { to { transform: rotate(1turn); } }
@media (prefers-reduced-motion: reduce) { #rapide li.cours .marque { animation-duration: 4s; } }
#rapide p:empty { display: none; } #rapide .outils { display: grid; grid-template-columns: 1fr 1fr; gap: 6px; } #rapide .outil { display: flex; align-items: center; gap: 8px; padding: 9px 8px; font-size: 13px; text-align: left; line-height: 1.2; }
#rapide .outil.choisi { outline: 3px solid var(--accent); outline-offset: -1px; font-weight: 700; } #rapide .pastille { width: 14px; height: 14px; border-radius: 3px; flex: none; }
#rapide .onglets { display: flex; border-bottom: 2px solid var(--line); } #rapide .onglets button { flex: 1; border: 0; border-radius: 0; background: none; padding: 10px 4px; font-size: 15px; font-weight: 600; color: var(--muted); }
#rapide .onglets .choisi { color: var(--accent); box-shadow: 0 2px 0 var(--accent); }
#rapide .rapide-bas { position: sticky; bottom: -14px; display: flex; flex-direction: column; gap: 8px; padding: 10px 0 14px; background: var(--panel); border-top: 1px solid var(--line); }
.poignee { border-radius: 50%; border: 3px solid #fff; box-shadow: 0 1px 4px rgba(0,0,0,.6); box-sizing: border-box; cursor: grab !important; } .poignee:active { cursor: grabbing !important; }
.poignee::after { content: ""; position: absolute; inset: -9px; } .poignee.bout { background: #1565c0; } .poignee.milieu { background: #ef6c00; }
#rapide .section { border: 1px solid var(--line); border-radius: 6px; } #rapide .section > :not(summary) { margin: 0 8px 8px; }
#rapide .section summary { padding: 10px 12px; font-size: 15px; font-weight: 600; cursor: pointer; } #rapide .section[open] summary { color: var(--accent); }
#rapide .outils.seul { grid-template-columns: 1fr; } #rapide .tailles .rapide-champ { flex: 1; min-width: 0; } #rapide .tailles input { width: 100%; box-sizing: border-box; font-size: 15px; padding: 8px; }
#rapide .gommes .outil { justify-content: center; color: var(--error); } #rapide .objets-aide { background: var(--sel); border-radius: 6px; padding: 10px; font-weight: 600; min-height: 42px; }
.objets-outil, .objets-outil .leaflet-interactive { cursor: crosshair !important; }
#rapide h4 { margin: 4px 0 0; } #rapide .small { font-size: 12px; } #rapide .rapide-rang select { flex: 1; min-width: 0; font-size: 14px; padding: 6px; }
#rapide .rapide-champ { display: flex; flex-direction: column; gap: 4px; font-size: 13px; color: var(--muted); } #rapide .rapide-champ select { font-size: 15px; padding: 8px; color: var(--text); }
#rapide .rapide-liste .rapide-rang button { flex: none; padding: 4px 8px; font-size: 13px; }
#photos { position: absolute; left: 10px; right: 10px; bottom: 26px; height: 50%; z-index: 1100; background: #111; border-radius: 6px; overflow: hidden; box-shadow: 0 2px 12px rgba(0,0,0,.4); cursor: default; }
#photos[hidden] { display: none; } #photos .ecran { width: 100%; height: 100%; object-fit: contain; display: block; color: #fff; } #photos .tout { background-repeat: repeat-x; cursor: grab; touch-action: none; }
#photos .credit, #photos .sens { position: absolute; background: rgba(0,0,0,.65); color: #fff; font-size: 12px; padding: 3px 8px; pointer-events: none; } #photos .credit { right: 0; bottom: 0; } #photos .sens { left: 0; top: 0; }
.leaflet-tooltip.rapide-nom { font-weight: 600; padding: 1px 6px; } .leaflet-tooltip.rapide-nom.depart { background: #2e9e4f; color: #fff; border-color: #2e9e4f; }
.leaflet-tooltip.rapide-nom.arrivee { background: #c62828; color: #fff; border-color: #c62828; }`,
  }),
);
// le nom : l'appli officielle remet le sien quand elle démarre. « À propos » dit toujours de quoi elle est faite
const NOM = "ACR Simple Special Generator";
function nommer(e) {
  const poser = () => {
    // n'écrire que si le nom y est : écrire à chaque fois relançait cette fonction sans fin
    const voulu = e.textContent.replace(/ACR ?Map ?Generator/, NOM);
    if (voulu !== e.textContent) e.textContent = voulu;
  };
  new MutationObserver(poser).observe(e, { childList: true, characterData: true, subtree: true });
  poser();
}
["app-name", "about-title", "welcome-title"].map($).filter(Boolean).forEach(nommer);
document.title = NOM;
$("about-title").after(el("p", { className: "muted small", textContent: "Version simplifiée non officielle, basée sur ACR Map Generator d'icq4ever." }));
$("aside").prepend(rapideBoite);
$("settings").before(rapideBascule);
try {
  rapide.on = localStorage.getItem("rapide") !== "0";
} catch {}
rapideDessiner();
majChercher();
setInterval(() => majChercher(), 3600000);
onLanguage(rapideDessiner); // les pays, dans la langue choisie
