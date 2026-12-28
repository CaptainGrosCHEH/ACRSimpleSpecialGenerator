# Maisons par région, façades et toits en pente, asphalte par région (mode simple, pack français). Appelé par lignes.ps1, avant
# la fabrication du mod. Les maisons d'une autre région sont échangées contre celles d'ici ; les blocs sans maison du jeu
# reçoivent nos murs et un toit en pente, d'après les matériaux relevés par l'IGN (BD TOPO) quand ils sont connus.
# Un mur ou un pan de toit est un « acr_strip » du builder : une bande texturée, ici inclinée pour les toits.
# L'état d'origine est gardé dans maisons.json : relancer sans regénérer repart toujours de lui.
# Dimensions des maisons du jeu : ACR Map Generator (icq4ever, licence MIT), export/game_assets.py.
param([Parameter(Mandatory)][string]$Ir, $Edits, [double[]]$Calage, [int]$Niveau = 0)
$ErrorActionPreference = 'Stop'
if (-not ('RapideMaisons' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

public static class RapideMaisons
{
    const string Boite = "acrmg_building", Marque = "acrssg_";
    // nom, chemin, longueur, largeur, bas, haut, centre x, centre y
    // jamais un modèle de plus de 10 000 triangles : le builder le refuse et dessine un bloc à sa place
    const string Jeu = @"FraSavBldCabinA /Game/Props/AlsaceBuildings/FraSavBldCabinA/SM_FraSavBldCabinA 5.2 3.5 -0.8 4.3 0.0 0.05
FraSavBldCabinB /Game/Props/AlsaceBuildings/FraSavBldCabinB/SM_FraSavBldCabinB 5.2 5.0 -1.3 3.8 -0.4 0.3
FraSavBldResidentialA /Game/Props/AlsaceBuildings/FraSavBldResidentialA/SM_FraSavBldResidentialA 10.8 13.0 -1.4 8.7 0.0 0.0
FraSavBldResidentialC2 /Game/Props/AlsaceBuildings/FraSavBldResidentialC/SM_FraSavBldResidentialC2 25.7 25.4 -1.7 3.7 -0.45 -0.9
FraSavBldResidentialD /Game/Props/AlsaceBuildings/FraSavBldResidentialD/SM_FraSavBldResidentialD 10.8 20.4 -0.8 12.7 0.0 0.0
FraSavBldResidentialE /Game/Props/AlsaceBuildings/FraSavBldResidentialE/SM_FraSavBldResidentialE 12.1 16.3 -1.0 12.3 -0.55 1.25
FraSavBldResidentialF /Game/Props/AlsaceBuildings/FraSavBldResidentialF/SM_FraSavBldResidentialF 11.9 12.6 -1.1 11.2 -0.05 0.5
FraSavBldWarehouseA /Game/Props/AlsaceBuildings/FraSavBldWarehouseA/SM_FraSavBldWarehouseA 16.5 10.0 -0.9 7.0 0.35 0.0
MonBolCabinA /Game/Props/MonteCarloBuildings/MonBolCabinA/SM_MonBolCabinA 4.2 3.3 -0.8 4.1 -0.1 -0.05
MonBolCabinB /Game/Props/MonteCarloBuildings/MonBolCabinB/SM_MonBolCabinB 6.0 4.4 -1.1 4.1 0.2 0.8
MonBolCabinC /Game/Props/MonteCarloBuildings/MonBolCabinC/SM_MonBolCabinC 4.2 6.2 -1.0 3.2 0.0 0.0
MonBolCottageA /Game/Props/MonteCarloBuildings/MonBolCottageA/SM_MonBolCottageA 9.0 8.4 -0.6 4.6 0.0 0.0
MonBolHouseA /Game/Props/MonteCarloBuildings/MonBolHouseA/SM_MonBolHouseA 16.0 9.4 -0.6 9.5 0.0 0.0
MonBolHouseB /Game/Props/MonteCarloBuildings/MonBolHouseB/SM_MonBolHouseB 8.3 6.0 -0.5 7.2 -0.05 0.0
MonBolHouseC /Game/Props/MonteCarloBuildings/MonBolHouseC/SM_MonBolHouseC 16.2 7.4 -0.9 5.9 0.0 0.0
MonBolHouseD /Game/Props/MonteCarloBuildings/MonBolHouseD/SM_MonBolHouseD 6.0 4.3 -1.5 5.0 -0.2 -0.45
MonBolHouseE /Game/Props/MonteCarloBuildings/MonBolHouseE/SM_MonBolHouseE 5.2 4.9 -0.8 4.5 0.0 0.05
MonBolBldResidentialB /Game/Props/MonteCarloBuildings/MonBolResidentialB/SM_MonBolBldResidentialB 28.0 10.9 -1.3 8.6 0.7 -2.55
MonBolBldResidentialC /Game/Props/MonteCarloBuildings/MonBolResidentialC/SM_MonBolBldResidentialC 16.2 10.6 -0.8 9.2 0.0 0.0
MonBolResidentialE /Game/Props/MonteCarloBuildings/MonBolResidentialE/SM_MonBolResidentialE 14.4 12.0 -1.3 11.2 0.0 0.0
MonBolResidentialG /Game/Props/MonteCarloBuildings/MonBolResidentialG/SM_MonBolResidentialG 9.8 6.6 -1.5 6.2 0.0 0.0
MonBolResidentialH /Game/Props/MonteCarloBuildings/MonBolResidentialH/SM_MonBolResidentialH 34.7 11.4 -1.5 10.9 0.35 0.1
MonBolResidentialI /Game/Props/MonteCarloBuildings/MonBolResidentialI/SM_MonBolResidentialI 16.2 18.8 -6.1 6.1 0.0 0.0
MonBolResidentialJ /Game/Props/MonteCarloBuildings/MonBolResidentialJ/SM_MonBolResidentialJ 11.0 10.4 -0.7 7.2 0.0 0.0
MonBolResidentialK /Game/Props/MonteCarloBuildings/MonBolResidentialK/SM_MonBolResidentialK 20.8 10.4 -1.1 8.3 0.0 0.0
MonBolWarehouseA /Game/Props/MonteCarloBuildings/MonBolWarehouseA/SM_MonBolWarehouseA 8.6 6.0 -1.4 5.1 0.0 0.0
MonColBldResidentialD /Game/Props/MonteCarloBuildings/MonColBldResidentialD/SM_MonColBldResidentialD 9.8 11.6 -1.3 6.7 0.0 0.0
MonColShedA /Game/Props/MonteCarloBuildings/MonColSheds/SM_MonColShedA 5.2 4.3 -0.4 3.6 0.0 0.05
MonColShedB /Game/Props/MonteCarloBuildings/MonColSheds/SM_MonColShedB 5.6 2.6 -0.4 2.0 0.0 0.0
MonSisBldCabinA /Game/Props/MonteCarloBuildings/MonSisBldCabinA/SM_MonSisBldCabinA 3.8 6.1 -0.2 3.2 0.0 -0.05
MonSisBldCabinB /Game/Props/MonteCarloBuildings/MonSisBldCabinB/SM_MonSisBldCabinB 19.0 13.2 -1.4 5.5 0.0 0.0
MonSisBldFarmhouseA /Game/Props/MonteCarloBuildings/MonSisBldFarmhouseA/SM_MonSisBldFarmhouseA 37.7 30.7 -1.2 12.6 0.25 0.85
MonSisBldFarmhouseB /Game/Props/MonteCarloBuildings/MonSisBldFarmhouseB/SM_MonSisBldFarmhouseB 13.8 23.8 -0.9 4.4 0.0 0.0
MonSisBldResidentialA /Game/Props/MonteCarloBuildings/MonSisBldResidentialA/SM_MonSisBldResidentialA 10.8 12.0 -1.2 9.3 0.0 0.0
MonSisBldResidentialJ /Game/Props/MonteCarloBuildings/MonSisBldResidentialJ/SM_MonSisBldResidentialJ 10.8 17.6 -1.3 7.1 0.0 0.0
MonSisBldResidentialK /Game/Props/MonteCarloBuildings/MonSisBldResidentialK/SM_MonSisBldResidentialK 29.6 10.2 -1.3 7.3 0.0 0.0
MonSisBldResidentialL /Game/Props/MonteCarloBuildings/MonSisBldResidentialL/SM_MonSisBldResidentialL 13.0 14.8 -1.9 7.8 0.0 0.0
MonSisBldResidentialM /Game/Props/MonteCarloBuildings/MonSisBldResidentialM/SM_MonSisBldResidentialM 14.1 20.0 -0.9 10.9 -0.15 -0.9
MonSisBldWarehouseA /Game/Props/MonteCarloBuildings/MonSisBldWarehouseA/SM_MonSisBldWarehouseA 60.6 45.2 -1.4 8.8 0.0 0.0
MonSisBldWarehouseB /Game/Props/MonteCarloBuildings/MonSisBldWarehouseB/SM_MonSisBldWarehouseB 51.4 15.8 -1.3 8.5 0.0 0.0
MonSisCabinC /Game/Props/MonteCarloBuildings/MonSisCabinC/SM_MonSisCabinC 4.6 5.3 -1.0 3.3 0.0 0.05";
    class Maison { public string Nom, Chemin; public double X, Y, Bas, Haut, Cx, Cy; }
    static readonly Maison[] Maisons = Jeu.Split('\n').Select(l => l.Trim().Split(' ')).Select(v => new Maison {
        Nom = v[0], Chemin = v[1], X = N(v[2]), Y = N(v[3]), Bas = N(v[4]), Haut = N(v[5]), Cx = N(v[6]), Cy = N(v[7]) }).ToArray();
    static double N(string s) => double.Parse(s, CultureInfo.InvariantCulture);
    static double D(JsonNode n) => n.GetValue<double>();
    static double[] P(JsonNode n) => n.AsArray().Select(D).ToArray();
    static JsonArray J(params double[] v) => new JsonArray(v.Select(x => (JsonNode)Math.Round(x, 5)).ToArray());

    // un bâtiment : son centre au sol (bas du mur), ses côtés, son angle (de l'est vers le nord), son toit
    class Bati { public string Id; public double X, Y, Z, L, W, H, A, Bas; public JsonNode Origine; public bool Facade; public int Mur, Toit, Genre; }
    class Fiche { public double X, Z; public int Mur, Toit, Genre; }

    static double Hasard(double x, double z, double k)
    {   // toujours pareil au même endroit
        double h = Math.Sin(Math.Round(x) * 12.9898 + Math.Round(z) * 78.233 + k * 37.719) * 43758.5453; return h - Math.Floor(h);
    }
    static double[] Metres(double lon, double lat, double[] c)
    {   // comme lignes.ps1 : lon, lat -> mètres est, nord depuis le départ, puis dans le repère du fichier
        const double A = 6378137, E2 = 0.00669438;
        double f = (lat + c[1]) / 2 * Math.PI / 180, w = 1 - E2 * Math.Sin(f) * Math.Sin(f);
        double e = (lon - c[0]) * Math.PI / 180 * A / Math.Sqrt(w) * Math.Cos(f), n = (lat - c[1]) * Math.PI / 180 * A * (1 - E2) / Math.Pow(w, 1.5);
        double g = c[4], k = c[5];
        return new[] { c[2] + k * (e * Math.Cos(g) - n * Math.Sin(g)), c[3] - k * (e * Math.Sin(g) + n * Math.Cos(g)) };
    }

    static (Maison M, bool Travers, double Sx, double Sy, double Sh)? Choisir(string[] region, Bati b, double haut)
    {   // la règle de l'appli (scenery.pick_house) : la plus proche en plan et en hauteur, une des trois meilleures
        var c = new List<(double Note, Maison M, bool T, double Sx, double Sy)>();
        foreach (var m in Maisons)
        {
            if (!region.Any(m.Nom.StartsWith)) continue;
            for (int t = 0; t < 2; t++)
            {
                double sx = b.L / (t == 0 ? m.X : m.Y), sy = b.W / (t == 0 ? m.Y : m.X);
                if (Math.Min(sx, sy) < 0.75) continue;
                c.Add((Math.Abs(Math.Log(sx)) + Math.Abs(Math.Log(sy)) + 0.3 * Math.Abs(Math.Log(Math.Max(haut, 2.5) / m.Haut)), m, t == 1, sx, sy));
            }
        }
        var tri = c.OrderBy(v => v.Note).ThenBy(v => v.M.Nom, StringComparer.Ordinal).Take(3).ToArray();
        if (tri.Length == 0) return null;
        var q = tri[(int)(Hasard(b.X, b.Z, 1) * tri.Length)];
        if (q.Note > 0.75) return null;   // plus strict que l'appli (1,2) : au-delà, nos murs ressemblent mieux au vrai bâtiment
        return (q.M, q.T, Math.Floor(Math.Min(q.Sx, 1.3) * 1e4) / 1e4, Math.Floor(Math.Min(q.Sy, 1.3) * 1e4) / 1e4, Math.Round(Math.Clamp(Math.Max(haut, 2.5) / q.M.Haut, 0.75, 1.3), 4));
    }
    static JsonObject Modele(string nom, double l, double h, double w, JsonNode jeu)
    {
        var o = new JsonObject();
        if (jeu != null) o["acr_render"] = jeu;
        o["source"] = "acr-map-generator scenery"; o["renderables"] = new JsonArray(nom); o["inactive_subentities"] = 0; o["constraints"] = 0;
        o["bodies"] = new JsonArray(new JsonObject { ["sub_entity"] = nom, ["static"] = true, ["renderable"] = nom, ["shapes"] = new JsonArray(new JsonObject {
            ["id"] = nom + "_col", ["kind"] = "box", ["dimensions"] = new JsonObject { ["width"] = l, ["height"] = h, ["length"] = w, ["shell"] = 0.0 },
            ["transform"] = new JsonObject { ["position"] = J(0, h / 2, 0), ["rotation"] = J(0, 0, 0, 1), ["scale"] = null, ["matrix"] = null },
            ["shape_class"] = "sConcrete", ["dr2_material"] = null, ["acr_wall"] = "PM_WallConcrete", ["breaks_on_impulse"] = null }) });
        return o;
    }
    static double[] Fois(double[] a, double[] b) => new[] {
        a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1], a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0],
        a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3], a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2] };
    static double[] Lacet(double a) => new[] { 0, Math.Sin(a / 2), 0, Math.Cos(a / 2) };

    static readonly string[] MursNoms = { "ocre", "blanc", "rose", "gris", "pierre", "brique" };
    static readonly string[] Toits = { "tuile", "canal", "ardoise", "tole" };
    static readonly double[] Pentes = { 24, 17, 40, 10 };   // degrés

    class Atelier
    {
        public JsonObject Modeles = new JsonObject(); public JsonArray Poses = new JsonArray(); public SortedSet<string> Images = new SortedSet<string>();
        // une bande : sa ligne du haut dans le repère du bâtiment tourné de q, haute de h vers le bas
        public void Bande(Bati b, string image, double h, double repete, double[] q, double[] o, params double[][] ligne)
        {
            Images.Add(image);
            string F(double v) => ((long)Math.Round(v * 100)).ToString(CultureInfo.InvariantCulture);
            string cle = Marque + image + "_" + F(h) + "_" + F(repete) + "_" + string.Join("_", ligne.Select(p => F(p[0]) + "x" + F(p[1]) + (p.Length > 2 && p[2] != 0 ? "x" + F(p[2]) : "")));
            cle = cle.Replace('-', 'm');
            if (!Modeles.ContainsKey(cle)) Modeles[cle] = new JsonObject {
                ["on_road"] = true,
                ["acr_strip"] = new JsonObject { ["texture"] = "render/" + Marque + image + ".dds", ["height_m"] = Math.Round(h, 3), ["repeat_m"] = Math.Round(repete, 3), ["line"] = new JsonArray(ligne.Select(p => (JsonNode)J(p[0], p[1], p.Length > 2 ? p[2] : 0)).ToArray()) },
                ["decor"] = true, ["source"] = "acr-simple-special-generator", ["renderables"] = new JsonArray(cle), ["inactive_subentities"] = 0, ["constraints"] = 0,
                ["bodies"] = new JsonArray(new JsonObject { ["sub_entity"] = cle, ["static"] = true, ["renderable"] = cle, ["shapes"] = new JsonArray() }) };
            // o : dans le repère du bâtiment (x le long, y en haut, z en travers)
            double c = Math.Cos(b.A), s = Math.Sin(b.A);
            Poses.Add(new JsonObject { ["id"] = Marque + b.Id + "_" + Poses.Count, ["template"] = cle, ["kind"] = "basic", ["tag"] = null,
                ["transform"] = new JsonObject { ["position"] = new JsonArray(Math.Round(b.X + o[0] * c + o[2] * s, 3), Math.Round(b.Y + o[1], 3), Math.Round(b.Z - o[0] * s + o[2] * c, 3)),
                    ["rotation"] = new JsonArray(Fois(Lacet(b.A), q).Select(v => (JsonNode)Math.Round(v, 8)).ToArray()), ["scale"] = null, ["matrix"] = null } });
        }

        // les fenêtres peintes sur chaque façade : milieu, bas, largeur, hauteur, volets fermés (photo.py baies)
        static readonly Dictionary<string, double[][]> Baies = @"ocre_1 1.6,1.22,1,1.35,0 8,1.22,1,1.35,1 11.2,1.22,1,1.35,0
ocre_1b 1.6,1.22,1,1.35,1 4.8,1.22,1,1.35,0 11.2,1.22,1,1.35,0
ocre_2 1.6,1.22,1,1.35,0 8,1.22,1,1.35,1 1.6,4.12,1,1.35,0 4.8,4.12,1,1.35,0 8,4.12,1,1.35,0 11.2,4.12,1,1.35,0
ocre_2b 4.8,1.22,1,1.35,1 11.2,1.22,1,1.35,0 1.6,4.12,1,1.35,0 4.8,4.35,0.7,0.95,0 8,4.12,1,1.35,0 11.2,4.12,1,1.35,0
ocre_3 1.6,1.22,1,1.35,0 8,1.22,1,1.35,0 1.6,4.12,1,1.35,0 4.8,4.12,1,1.35,0 8,4.12,1,1.35,1 11.2,4.12,1,1.35,0 1.6,7.02,1,1.35,0 4.8,7.02,1,1.35,0 8,7.02,1,1.35,0 11.2,7.02,1,1.35,0
blanc_1 1.6,1.22,1,1.35,0 8,1.22,1,1.35,1 11.2,1.22,1,1.35,1
blanc_1b 1.6,1.22,1,1.35,0 4.8,1.22,1,1.35,0 11.2,1.22,1,1.35,0
blanc_2 1.6,1.22,1,1.35,0 8,1.22,1,1.35,0 1.6,4.12,1,1.35,0 4.8,4.12,1,1.35,0 8,4.12,1,1.35,1 11.2,4.12,1,1.35,0
blanc_2b 4.8,1.22,1,1.35,0 11.2,1.22,1,1.35,1 1.6,4.12,1,1.35,0 4.8,4.35,0.7,0.95,0 8,4.12,1,1.35,0 11.2,4.12,1,1.35,0
blanc_3 1.6,1.22,1,1.35,0 8,1.22,1,1.35,0 1.6,4.12,1,1.35,0 4.8,4.12,1,1.35,0 8,4.12,1,1.35,1 11.2,4.12,1,1.35,0 1.6,7.02,1,1.35,0 4.8,7.02,1,1.35,1 8,7.02,1,1.35,0 11.2,7.02,1,1.35,0
rose_1 1.6,1.22,1,1.35,0 8,1.22,1,1.35,1 11.2,1.22,1,1.35,0
rose_1b 1.6,1.22,1,1.35,1 4.8,1.22,1,1.35,0 11.2,1.22,1,1.35,0
rose_2 1.6,1.22,1,1.35,0 8,1.22,1,1.35,1 1.6,4.12,1,1.35,0 4.8,4.12,1,1.35,0 8,4.12,1,1.35,0 11.2,4.12,1,1.35,0
rose_2b 4.8,1.22,1,1.35,1 11.2,1.22,1,1.35,0 1.6,4.12,1,1.35,0 4.8,4.35,0.7,0.95,0 8,4.12,1,1.35,0 11.2,4.12,1,1.35,0
rose_3 1.6,1.22,1,1.35,0 8,1.22,1,1.35,0 1.6,4.12,1,1.35,0 4.8,4.12,1,1.35,0 8,4.12,1,1.35,1 11.2,4.12,1,1.35,0 1.6,7.02,1,1.35,0 4.8,7.02,1,1.35,0 8,7.02,1,1.35,0 11.2,7.02,1,1.35,0
gris_1 1.6,1.22,1,1.35,0 8,1.22,1,1.35,1 11.2,1.22,1,1.35,0
gris_2 1.6,1.22,1,1.35,0 8,1.22,1,1.35,1 1.6,4.12,1,1.35,0 4.8,4.12,1,1.35,0 8,4.12,1,1.35,0 11.2,4.12,1,1.35,0
pierre_1 1.6,1.22,1,1.35,1 8,1.22,1,1.35,1 11.2,1.22,1,1.35,0
pierre_2 1.6,1.22,1,1.35,0 8,1.22,1,1.35,1 1.6,4.12,1,1.35,0 4.8,4.12,1,1.35,0 8,4.12,1,1.35,0 11.2,4.12,1,1.35,0
brique_1 1.6,1.22,1,1.35,1 8,1.22,1,1.35,1 11.2,1.22,1,1.35,0
brique_2 1.6,1.22,1,1.35,0 8,1.22,1,1.35,1 1.6,4.12,1,1.35,0 4.8,4.12,1,1.35,0 8,4.12,1,1.35,0 11.2,4.12,1,1.35,0".Split('\n').Select(l => l.Trim().Split(' ')).ToDictionary(v => "facade_" + v[0], v => v.Skip(1).Select(q => q.Split(',').Select(N).ToArray()).ToArray());
        public Func<double, double, double> Route; public bool Relief;
        // en relief : volets, appuis, marquise, sur les façades qu'on voit de la route
        void EnRelief(Bati b, string face, double murs, double demi, double q, double recul, string toit)
        {
            if (!Baies.TryGetValue(face, out var baies)) return; int et = face[^1] == 'b' ? face[^2] - '0' : face[^1] - '0'; bool autre = face[^1] == 'b';
            int n = Math.Max(1, (int)Math.Round(demi * 2 / 3.2)); double large = demi * 2 / n, sx = large / 3.2, sy = murs / (et * 2.9 + 0.3); string volet = "volet_" + face.Split('_')[1] + (autre ? "b" : ""); double R(double v) => Math.Round(v * 20) / 20;
            double[] Ou(double u, double y, double z) => new[] { Math.Cos(q) * u + Math.Sin(q) * (recul + z), y, -Math.Sin(q) * u + Math.Cos(q) * (recul + z) };
            double[] couche = Fois(Lacet(q), new[] { -Math.Sin(Math.PI / 4), 0, 0, Math.Cos(Math.PI / 4) });
            for (int i = 0; i < n; i++)
            {
                foreach (var f in baies.Where(f => (int)(f[0] / 3.2) == i % 4))
                {
                    double u = -demi + (i + f[0] / 3.2 % 1) * large, l = f[2], h = R(f[3] * sy), w = R(l / 2 * sx), haut = (f[1] + f[3]) * sy, bas = f[1] * sy;
                    if (f[4] == 0) foreach (int k in new[] { -1, 1 }) Bande(b, volet, h, w + 0.1, Lacet(q), Ou(u + k * (l * 0.75 + 0.15) * sx, haut, 0.005), new[] { -w / 2, 0.0, 0 }, new[] { -w / 2, 0.0, 0.05 }, new[] { w / 2, 0.0, 0.05 }, new[] { w / 2, 0.0, 0 });
                    double a = R((l + 0.4) * sx) / 2; Bande(b, "beton", 0.07, 3.2, Lacet(q), Ou(u, bas, 0), new[] { -a, 0.0, 0 }, new[] { -a, 0.0, 0.15 }, new[] { a, 0.0, 0.15 }, new[] { a, 0.0, 0 }); Bande(b, "beton", 0.15, 3.2, couche, Ou(u, bas, 0), new[] { -a, 0.0 }, new[] { a, 0.0 });
                }
                if (i % 4 == (autre ? 2 : 1) && Hasard(b.X, b.Z, 31) < 0.55)
                {   // la marquise de la porte : un petit toit et son bord
                    double u = -demi + (i + 0.5) * large, y = Math.Min(murs - 0.1, 2.95 * sy), p = 22 * Math.PI / 180, bas = -(Math.PI / 2 - p); Bande(b, "toit_" + toit, 0.9, 4, Fois(Lacet(q), new[] { Math.Sin(bas / 2), 0, 0, Math.Cos(bas / 2) }), Ou(u, y, 0), new[] { -0.85, 0.0 }, new[] { 0.85, 0.0 });
                    Bande(b, "poteau", 0.1, 2, Lacet(q), Ou(u, y - 0.9 * Math.Sin(p) + 0.02, 0.9 * Math.Cos(p)), new[] { -0.85, 0.0 }, new[] { 0.85, 0.0 });
                }
            }
        }

        // rend la hauteur du bloc plein laissé dessous
        public const double Fond = 1.6;
        public double Habiller(Bati b)
        {
            const double Jeu = 0.03;
            string toit = Toits[b.Toit]; double pente = Pentes[b.Toit] * Math.PI / 180, l = b.L / 2 + Jeu, w = b.W / 2 + Jeu;
            // la hauteur relevée est celle du haut du toit, à 10 % près ; les murs gardent au moins 2,3 m
            double monte = Math.Min(w * Math.Tan(pente), Math.Max(0.25, (b.H - 2.6) / 0.9)), murs = b.H - 0.9 * monte;
            pente = Math.Atan(monte / w);
            int etages = Math.Clamp((int)Math.Round((murs - 0.3) / 2.9), 1, 3);
            string crepi = MursNoms[b.Mur];
            string plein = b.Genre == 2 ? "mur_tole" : b.Genre == 3 && b.Mur != 4 ? "mur_bois" : "mur_" + crepi, face = plein;
            if (b.Genre == 0) face = "facade_" + crepi + "_" + Math.Min(etages, crepi is "ocre" or "blanc" or "rose" ? 3 : 2);
            if (b.Genre == 0 && etages < 3 && (crepi is "ocre" or "blanc" or "rose") && Hasard(b.X, b.Z, 21) < 0.5) face += "b";   // l'autre disposition des fenêtres
            else if (b.Genre == 1 && b.L >= 7) face = "grange";

            void Mur(string image, double demi, double q, double recul)
            {   // vu du dehors, de gauche à droite
                double ox = Math.Sin(q) * recul, oz = Math.Cos(q) * recul;
                if (!image.StartsWith("mur_"))
                {
                    double repete = image == "grange" ? (demi * 2 < 12.8 ? Math.Max(12.8, demi * 2) : demi * 2 / Math.Round(demi * 2 / 12.8)) : 4 * (demi * 2 / Math.Max(1, Math.Round(demi * 2 / 3.2)));
                    Bande(b, image, murs, repete, Lacet(q), new[] { ox, murs, oz }, new[] { -demi, 0.0 }, new[] { demi, 0.0 });
                    return;
                }
                int rangs = Math.Max(1, (int)Math.Round(murs / 3.2)); double h = murs / rangs;
                for (int i = 0; i < rangs; i++) Bande(b, image, h, 3.2, Lacet(q), new[] { ox, murs - i * h, oz }, new[] { -demi, 0.0 }, new[] { demi, 0.0 });
            }
            bool relief = Relief && Route(b.X, b.Z) < 55;   // plus loin, il ne se verrait pas
            if (relief && b.Genre == 0) foreach (double q in new[] { 0.0, Math.PI }) if (Route(b.X + (Math.Sin(b.A) * Math.Cos(q)) * (w + 4), b.Z + (Math.Cos(b.A) * Math.Cos(q)) * (w + 4)) < Route(b.X, b.Z) + 1.5) EnRelief(b, face, murs, l, q, w, toit);
            Mur(face, l, 0, w); Mur(b.Genre == 1 ? plein : face, l, Math.PI, w); Mur(plein, w, Math.PI / 2, l); Mur(plein, w, -Math.PI / 2, l);
            // les pignons : deux parallélogrammes, dont le bas passe derrière le mur
            foreach (double q in new[] { Math.PI / 2, -Math.PI / 2 })
                Bande(b, b.Mur >= 4 && plein.StartsWith("mur_p") ? "mur_gris" : b.Mur == 5 && plein == "mur_brique" ? "mur_ocre" : plein, monte + 0.12, 3.2, Lacet(q), new[] { Math.Sin(q) * (l - 0.02), murs, 0.0 }, new[] { -w, 0.06 }, new[] { 0.0, monte + 0.06 }, new[] { w, 0.06 });
            // les pans du toit, qui débordent
            double deborde = Math.Min(0.35, 0.08 * b.W), long_ = Math.Sqrt(w * w + monte * monte) + deborde, bout = l + (b.Genre == 2 ? 0.1 : 0.25);
            int n = Math.Max(1, (int)Math.Round(long_ / 4)); double pas = long_ / n;
            foreach (double q in new[] { 0.0, Math.PI })
                for (int i = 0; i < n; i++)
                {
                    // la bande pend vers -y : la basculer autour de x l'amène dans la pente
                    double bascule = -(Math.PI / 2 - pente), d = i * pas, z = d * Math.Cos(pente), y = murs + monte + 0.05 - d * Math.Sin(pente);
                    Bande(b, "toit_" + toit, pas, 4, Fois(Lacet(q), new[] { Math.Sin(bascule / 2), 0, 0, Math.Cos(bascule / 2) }), new[] { 0, y, Math.Cos(q) * z }, new[] { -bout, 0.0 }, new[] { bout, 0.0 });
                }
            // sous le sol le plus bas relevé, le mur continue : le terrain du jeu creuse parfois plus
            foreach (var (demi, q, recul) in new[] { (l, 0.0, w), (l, Math.PI, w), (w, Math.PI / 2, l), (w, -Math.PI / 2, l) })
                Bande(b, b.Genre == 0 ? "socle_" + crepi : plein, Fond, 3.2, Lacet(q), new[] { Math.Sin(q) * recul, 0.01, Math.Cos(q) * recul }, new[] { -demi, 0.0 }, new[] { demi, 0.0 });
            // l'épaisseur du toit, aux gouttières et sur les pignons
            double yg = murs + monte + 0.05 - long_ * Math.Sin(pente), zg = long_ * Math.Cos(pente);
            foreach (double q in new[] { 0.0, Math.PI }) Bande(b, "poteau", 0.16, 2, Lacet(q), new[] { 0, yg + 0.01, Math.Cos(q) * zg }, new[] { -bout, 0.0 }, new[] { bout, 0.0 });
            foreach (double q in new[] { Math.PI / 2, -Math.PI / 2 }) Bande(b, "poteau", 0.18, 2, Lacet(q), new[] { Math.Sin(q) * bout, murs + monte + 0.04, 0.0 }, new[] { -zg, -(long_ * Math.Sin(pente)) }, new[] { 0.0, 0.0 }, new[] { zg, -(long_ * Math.Sin(pente)) });
            if (relief && b.Genre != 3)
            {   // la gouttière et sa descente, en zinc
                foreach (double q in new[] { 0.0, Math.PI })
                {
                    double z = zg + 0.1; Bande(b, "poteau_beton", 0.1, 1, Lacet(q), new[] { 0, yg + 0.02, Math.Cos(q) * z }, new[] { -bout, 0.0, -0.1 }, new[] { -bout, 0.0, 0 }, new[] { bout, 0.0, 0 }, new[] { bout, 0.0, -0.1 });
                    Bande(b, "poteau_beton", 0.1, 1, Fois(Lacet(q), new[] { -Math.Sin(Math.PI / 4), 0, 0, Math.Cos(Math.PI / 4) }), new[] { 0, yg - 0.07, Math.Cos(q) * zg }, new[] { -bout, 0.0 }, new[] { bout, 0.0 });
                    double u = (Hasard(b.X, b.Z, 32) < 0.5 ? -1 : 1) * (l - 0.2); Bande(b, "poteau_beton", Math.Round(yg * 5) / 5 + 0.1, 0.4, Lacet(q), new[] { Math.Cos(q) * u, yg, Math.Cos(q) * w }, new[] { -0.045, 0.0, 0 }, new[] { -0.045, 0.0, 0.09 }, new[] { 0.045, 0.0, 0.09 }, new[] { 0.045, 0.0, 0 });
                }
            }
            if (b.Genre == 0 && b.L > 6)
            {   // une cheminée ou deux, près du faîte
                foreach (double u in b.L > 14 ? new[] { -0.28, 0.3 } : new[] { Hasard(b.X, b.Z, 11) < 0.5 ? -0.27 : 0.27 })
                {
                    for (int i = 0; i < 4; i++) { double q = i * Math.PI / 2; Bande(b, Hasard(b.X, b.Z, 12) < 0.5 ? "mur_brique" : "beton", 1.7, 3.2, Lacet(q), new[] { u * b.L + Math.Sin(q) * 0.3, murs + monte + 1.0, Math.Cos(q) * 0.3 - 0.5 }, new[] { -0.3, 0.0 }, new[] { 0.3, 0.0 }); }
                    if (!relief) continue;   // le chapeau et les mitrons
                    double yc = murs + monte + 1.0; void Boite(string im, double dx, double y, double demi, double h) => Bande(b, im, h, 3.2, Lacet(0), new[] { u * b.L + dx, y, -0.5 }, new[] { -demi, 0.0, demi }, new[] { demi, 0.0, demi }, new[] { demi, 0.0, -demi }, new[] { -demi, 0.0, -demi }, new[] { -demi, 0.0, demi });
                    Boite("beton", 0, yc + 0.08, 0.37, 0.1); Bande(b, "beton", 0.74, 3.2, new[] { -Math.Sin(Math.PI / 4), 0, 0, Math.Cos(Math.PI / 4) }, new[] { u * b.L, yc + 0.08, -0.87 }, new[] { -0.37, 0.0 }, new[] { 0.37, 0.0 });
                    foreach (double dx in new[] { -0.15, 0.15 }) Boite("mur_brique", dx, yc + 0.42, 0.09, 0.36);
                }
            }
            return murs - 0.02;
        }
    }

    static readonly string[] Styles = { null, "tarmac_montecarlo", "tarmac_alsace", "tarmac_alsace_dark", "tarmac_greece" };
    static readonly string[] Aspects = { null, "montecarlo", "alsace", "alsace_dark", "greece" };

    public static bool Relief;
    public static string[] Appliquer(string dir, double[][] choix, double[] calage, string images)
    {
        var f = new List<string> { Path.Combine(dir, "stage.json") }; string v = Path.Combine(dir, "variants");
        var dit = new List<string>();
        if (Directory.Exists(v)) f.AddRange(Directory.GetFiles(v, "stage.json", SearchOption.AllDirectories));
        foreach (var json in f) dit.AddRange(Fichier(json, json == f[0], choix, calage, images));
        return dit.ToArray();
    }

    static List<string> Fichier(string json, bool principal, double[][] choix, double[] calage, string images)
    {
        var dit = new List<string>(); string dir = Path.GetDirectoryName(json), marque = Path.Combine(dir, "maisons.json");
        int region = choix.Length > 0 ? (int)choix[0][0] : 0, couverture = choix.Length > 0 ? (int)choix[0][1] : 0, route = choix.Length > 1 ? (int)choix[1][0] % 10 : 0;
        if (region == 0 && route == 0 && !File.Exists(marque)) return dit;
        byte[] b = File.ReadAllBytes(json);
        // les morceaux du fichier à refaire, repérés sans charger les centaines de milliers d'herbes
        (int A, int B) modeles = (-1, -1), segments = (-1, -1), portes = (-1, -1); int ouvre = -1, ferme = -1;
        var poses = new List<(int A, int B, int G)>();   // G : 1 un bâtiment, 2 à nous
        var lit = new Utf8JsonReader(b); string p1 = null, p2 = null;
        while (lit.Read())
        {
            if (lit.TokenType == JsonTokenType.PropertyName) { if (lit.CurrentDepth == 1) { p1 = lit.GetString(); p2 = null; } else if (lit.CurrentDepth == 2) p2 = lit.GetString(); continue; }
            if (lit.CurrentDepth == 1 && p1 == "surface_segments" && lit.TokenType == JsonTokenType.StartArray) { int a = (int)lit.TokenStartIndex; lit.Skip(); segments = (a, (int)lit.BytesConsumed); }
            else if (lit.CurrentDepth == 1 && p1 == "gates" && lit.TokenType == JsonTokenType.StartArray) { int a = (int)lit.TokenStartIndex; lit.Skip(); portes = (a, (int)lit.BytesConsumed); }
            else if (lit.CurrentDepth == 2 && p1 == "objects" && p2 == "templates" && lit.TokenType == JsonTokenType.StartObject) { int a = (int)lit.TokenStartIndex; lit.Skip(); modeles = (a, (int)lit.BytesConsumed); }
            else if (lit.CurrentDepth == 2 && p1 == "objects" && p2 == "instances" && lit.TokenType == JsonTokenType.StartArray)
            {
                ouvre = (int)lit.TokenStartIndex;
                while (lit.Read() && lit.TokenType != JsonTokenType.EndArray)
                {
                    int a = (int)lit.TokenStartIndex, d = lit.CurrentDepth, g = 0;
                    while (lit.Read() && !(lit.TokenType == JsonTokenType.EndObject && lit.CurrentDepth == d))
                        if (lit.TokenType == JsonTokenType.PropertyName && lit.CurrentDepth == d + 1 && lit.ValueTextEquals("id"))
                        { lit.Read(); string id = lit.GetString(); g = id.StartsWith("house_") || id.StartsWith("building_") ? 1 : id.StartsWith(Marque) ? 2 : 0; }
                    poses.Add((a, (int)lit.BytesConsumed, g));
                }
                ferme = (int)lit.TokenStartIndex;
            }
        }
        JsonNode Lire((int A, int B) m) => JsonNode.Parse(b.AsSpan(m.A, m.B - m.A));
        JsonObject avant = File.Exists(marque) ? JsonNode.Parse(File.ReadAllText(marque)).AsObject() : null;
        var changes = new List<(int A, int B, byte[] T)>();
        var garde = new JsonObject();
        byte[] T(JsonNode n) => Encoding.UTF8.GetBytes(n.ToJsonString());

        // ---- l'asphalte : celui de la région, là où aucun n'a été choisi
        if (segments.A >= 0)
        {
            var s = Lire(segments).AsArray(); int m = 0; bool ecrit = false;
            for (int i = 0; i < s.Count; i++)
            {
                if (avant?["route"] is JsonArray r && r.Any(k => k.GetValue<int>() == i)) { s[i]["look"] = null; s[i]["style"] = null; ecrit = true; }
                if (route <= 0 || route >= Styles.Length || (string)s[i]["surface"] != "TarmacSmooth" || s[i]["style"] != null) continue;
                s[i]["look"] = Aspects[route]; s[i]["style"] = Styles[route]; m++; ecrit = true;
                (garde["route"] ??= new JsonArray()).AsArray().Add(i);
            }
            if (ecrit) changes.Add((segments.A, segments.B, T(s)));
            if (m > 0 && principal) dit.Add("route : asphalte de la région (" + Aspects[route] + ")");
        }

        // ---- les bâtiments
        if (principal && modeles.A >= 0 && ouvre >= 0)
        {
            var tpl = Lire(modeles).AsObject();
            foreach (var k in tpl.Select(x => x.Key).Where(k => k.StartsWith(Marque)).ToList()) tpl.Remove(k);
            foreach (var k in avant?["modeles"]?.AsArray().Select(x => (string)x).ToList() ?? new List<string>()) tpl.Remove(k);
            var dOrigine = avant?["poses"]?.AsArray().ToDictionary(x => (string)x["id"], x => x) ?? new Dictionary<string, JsonNode>();
            var fiches = new List<Fiche>();
            if (calage != null)
                for (int i = 2; i + 1 < choix.Length; i += 2)
                { var q = Metres(choix[i][0], choix[i][1], calage); int c = (int)choix[i + 1][0]; fiches.Add(new Fiche { X = q[0], Z = q[1], Mur = (int)choix[i + 1][1], Toit = c / 10 % 10, Genre = c % 10 }); }
            var sorties = new List<string>(); var nouveaux = new List<string>(); var origines = new JsonArray(); var at = new Atelier();
            int echanges = 0, habilles = 0, connus = 0;
            var chez = region == 2 ? new[] { "MonSis", "MonBol", "MonCol" } : new[] { "FraSav", "MonSis" };
            // les bords de la route tous les mètres : l'appli refuse une maison du jeu dont le toit les surplombe et dessine un bloc à sa place
            var bords = new Dictionary<(int, int), List<double[]>>();
            if (portes.A >= 0)
            {
                var g = Lire(portes).AsArray();
                foreach (string cote in new[] { "left", "right" }) for (int i = 0; i + 1 < g.Count; i++)
                {
                    double[] u = P(g[i][cote]), w = P(g[i + 1][cote]); int n = Math.Max(1, (int)Math.Sqrt((u[0] - w[0]) * (u[0] - w[0]) + (u[2] - w[2]) * (u[2] - w[2])));
                    for (int k = 0; k < n; k++) { double t = (double)k / n, x = u[0] + t * (w[0] - u[0]), z = u[2] + t * (w[2] - u[2]); var c = ((int)Math.Floor(x / 40), (int)Math.Floor(z / 40)); if (!bords.TryGetValue(c, out var v)) bords[c] = v = new List<double[]>(); v.Add(new[] { x, z }); }
                }
            }
            bool AuRas(double x, double z, double a, double l, double w)
            {
                double c = Math.Cos(a), s = Math.Sin(a); int r = 1 + (int)(Math.Max(l, w) / 80), cx = (int)Math.Floor(x / 40), cz = (int)Math.Floor(z / 40);
                for (int i = -r; i <= r; i++) for (int j = -r; j <= r; j++) if (bords.TryGetValue((cx + i, cz + j), out var v)) foreach (var q in v)
                { double dx = q[0] - x, dz = q[1] - z; if (Math.Abs(dx * c - dz * s) < l / 2 + 1.8 && Math.Abs(dx * s + dz * c) < w / 2 + 1.8) return true; }
                return false;
            }
            at.Relief = Relief; at.Route = (x, z) =>
            {   // la distance au bord de la route, jusqu'à 80 m
                double d = 1e9; int cx = (int)Math.Floor(x / 40), cz = (int)Math.Floor(z / 40); for (int i = -2; i <= 2; i++) for (int j = -2; j <= 2; j++) if (bords.TryGetValue((cx + i, cz + j), out var v)) foreach (var q in v) d = Math.Min(d, (q[0] - x) * (q[0] - x) + (q[1] - z) * (q[1] - z)); return Math.Sqrt(d);
            };
            foreach (var m in poses.Where(p => p.G == 1))
            {
                var o = Lire((m.A, m.B)); string id = (string)o["id"]; if (dOrigine.TryGetValue(id, out var vrai)) o = vrai.DeepClone();
                if (region == 0) { sorties.Add(o.ToJsonString()); continue; }
                string nom = (string)o["template"]; var tr = o["transform"]; var pos = P(tr["position"]); var ech = P(tr["scale"]); var rot = P(tr["rotation"]);
                double lacet = 2 * Math.Atan2(rot[1], rot[3]);
                Maison mj = nom.StartsWith("acrmg_house_") ? Maisons.FirstOrDefault(x => "acrmg_house_" + x.Nom.ToLowerInvariant() == nom) : null;
                var ba = new Bati { Id = id, X = pos[0], Z = pos[2], Origine = o, A = lacet };
                if (nom.StartsWith("acrmg_house_"))
                {   // le sol et le mur retrouvés d'après la maison posée
                    if (mj != null && chez.Any(mj.Nom.StartsWith) && !AuRas(ba.X, ba.Z, ba.A, mj.X * ech[0], mj.Y * ech[2])) { sorties.Add(o.ToJsonString()); continue; }
                    var forme = tpl[nom]?["bodies"]?[0]?["shapes"]?[0]?["dimensions"]; if (forme == null) { sorties.Add(o.ToJsonString()); continue; }
                    double l = D(forme["width"]) * ech[0], w = D(forme["length"]) * ech[2];
                    ba.H = D(forme["height"]) * ech[1] + 0.3; ba.Y = pos[1] - 0.3; ba.Bas = 0.3;
                    if (l >= w) { ba.L = l; ba.W = w; } else { ba.L = w; ba.W = l; ba.A += Math.PI / 2; }
                }
                else { ba.L = ech[0]; ba.H = ech[1]; ba.W = ech[2]; ba.Y = pos[1]; ba.Bas = 0.3; ba.Facade = nom != Boite; if (ba.W > ba.L) { (ba.L, ba.W) = (ba.W, ba.L); ba.A += Math.PI / 2; } }
                double haut = ba.H - ba.Bas, aire = ba.L * ba.W;
                if (ba.W < 1 || (ba.Facade && haut > 13 && ba.W > 9)) { sorties.Add(o.ToJsonString()); continue; }   // un immeuble garde ses façades
                // ce que l'IGN sait de ce bâtiment
                double c = Math.Cos(ba.A), s = Math.Sin(ba.A); Fiche fi = null; double mieux = 1e9;
                foreach (var q in fiches)
                {
                    double dx = q.X - ba.X, dz = q.Z - ba.Z, u = Math.Abs(dx * c - dz * s), w = Math.Abs(dx * s + dz * c), e = Math.Max(u - ba.L / 2, w - ba.W / 2);
                    if (e < 3 && dx * dx + dz * dz < mieux) { mieux = dx * dx + dz * dz; fi = q; }
                }
                if (fi != null) connus++;
                // genre : 0 maison, 1 grange, 2 hangar, 3 appentis
                ba.Genre = fi != null && fi.Genre > 0 ? fi.Genre - 1 : aire > 260 ? 2 : aire < 32 ? 3 : ba.L > 2.3 * ba.W ? 1 : 0;
                if (ba.Genre == 0 && (aire < 25 || ba.W < 3.5)) ba.Genre = 3;
                // sur une pente, la hauteur relevée compte aussi le terrain qui descend : une maison ne dépasse pas ses deux ou trois étages
                double plus = ba.Genre == 2 ? 11 : ba.Genre == 1 ? 9 : ba.Genre == 3 ? 4.5 : aire < 90 ? 7.5 : 9.5;
                if (haut > plus) { double trop = haut - plus; ba.H -= trop; ba.Y += trop * 0.35; ba.H += trop * 0.35; haut = ba.H - ba.Bas; }
                double h1 = Hasard(ba.X, ba.Z, 2);
                int[] teintes = region == 2 ? new[] { 0, 0, 2, 4, 1, 0 } : new[] { 1, 0, 1, 2, 3, 1, 0, 2 };
                bool nue = ba.Genre is 1 or 3 || Hasard(ba.X, ba.Z, 4) < 0.18;   // une maison « en pierre » est presque toujours crépie
                ba.Mur = fi != null && fi.Mur > 0 ? (fi.Mur == 1 && nue ? 4 : fi.Mur == 4 && nue ? 5 : teintes.Where(t => t != 4).ElementAt((int)(h1 * teintes.Count(t => t != 4)))) : ba.Genre == 1 ? 4 : teintes[(int)(h1 * teintes.Length)];
                ba.Toit = ba.Genre == 2 ? 3 : fi != null && fi.Toit > 0 ? (fi.Toit == 2 ? 2 : fi.Toit == 1 ? (couverture == 2 ? 1 : 0) : 3) : Math.Clamp(couverture - 1, 0, 2);
                // une maison du jeu, si une d'ici ressemble ; une ardoise ou une grange connue garde nos murs, plus proches du vrai
                var g = !AuRas(ba.X, ba.Z, ba.A, ba.L + 0.6, ba.W + 0.6) && ba.Genre is 0 or 3 && ba.Toit != 2 && !(nue && fi != null && fi.Mur is 1 or 4) ? Choisir(chez, ba, haut) : null;
                if (g is { } ch)
                {
                    string t = "acrmg_house_" + ch.M.Nom.ToLowerInvariant();
                    if (!tpl.ContainsKey(t))
                    {
                        tpl[t] = Modele(t, ch.M.X, ch.M.Haut, ch.M.Y, new JsonObject { ["mesh"] = ch.M.Chemin, ["material"] = null, ["lod"] = 0,
                            ["transform"] = new JsonObject { ["position"] = J(-ch.M.Cx, 0, -ch.M.Cy), ["rotation"] = J(0, 0, 0, 1), ["scale"] = null, ["matrix"] = null } });
                        nouveaux.Add(t);
                    }
                    double la = ba.A + (ch.Travers ? Math.PI / 2 : 0) + (Hasard(ba.X, ba.Z, 3) < 0.5 ? Math.PI : 0);
                    var n = o.DeepClone(); n["template"] = t;
                    n["transform"] = new JsonObject { ["position"] = new JsonArray(Math.Round(ba.X, 3), Math.Round(ba.Y + (nom.StartsWith("acrmg_house_") ? 0.3 : Math.Min(0.3, -ch.M.Bas * ch.Sh)), 3), Math.Round(ba.Z, 3)),
                        ["rotation"] = new JsonArray(Lacet(la).Select(x => (JsonNode)Math.Round(x, 8)).ToArray()), ["scale"] = J(ch.Travers ? ch.Sy : ch.Sx, ch.Sh, ch.Travers ? ch.Sx : ch.Sy), ["matrix"] = null };
                    sorties.Add(n.ToJsonString()); origines.Add(o.DeepClone()); echanges++;
                    continue;
                }
                double bloc = at.Habiller(ba);
                if (!tpl.ContainsKey(Boite)) { tpl[Boite] = Modele(Boite, 1, 1, 1, null); nouveaux.Add(Boite); }
                var p = o.DeepClone(); p["template"] = Boite;
                p["transform"] = new JsonObject { ["position"] = new JsonArray(Math.Round(ba.X, 3), Math.Round(ba.Y - Atelier.Fond, 3), Math.Round(ba.Z, 3)),
                    ["rotation"] = new JsonArray(Lacet(ba.A).Select(x => (JsonNode)Math.Round(x, 8)).ToArray()), ["scale"] = J(ba.L, bloc + Atelier.Fond, ba.W), ["matrix"] = null };
                sorties.Add(p.ToJsonString()); origines.Add(o.DeepClone()); habilles++;
            }
            foreach (var i in at.Images)
            {
                string de = Path.Combine(images, i + ".dds"); if (!File.Exists(de)) throw new FileNotFoundException("texture absente : " + i);
                Directory.CreateDirectory(Path.Combine(dir, "render")); File.Copy(de, Path.Combine(dir, "render", Marque + i + ".dds"), true);
            }
            foreach (var kv in at.Modeles.ToList()) { at.Modeles.Remove(kv.Key); tpl[kv.Key] = kv.Value; }
            // les modèles de maisons que plus personne n'emploie restent : le builder ne pose que ce qui est cité
            changes.Add((modeles.A, modeles.B, T(tpl)));
            var tout = new MemoryStream(); bool premier = true;
            void Mettre(ReadOnlySpan<byte> x) { if (!premier) tout.WriteByte((byte)','); premier = false; tout.Write(x); }
            tout.WriteByte((byte)'[');
            foreach (var m in poses.Where(p => p.G == 0)) Mettre(b.AsSpan(m.A, m.B - m.A));
            foreach (var x in sorties) Mettre(Encoding.UTF8.GetBytes(x));
            foreach (var x in at.Poses) Mettre(T(x));
            tout.WriteByte((byte)']');
            changes.Add((ouvre, ferme + 1, tout.ToArray()));
            if (origines.Count > 0) garde["poses"] = origines;
            if (nouveaux.Count > 0) garde["modeles"] = new JsonArray(nouveaux.Select(x => (JsonNode)x).ToArray());
            if (region > 0 && echanges + habilles > 0) dit.Add($"maisons : {echanges} remplacées par celles de la région, {habilles} avec nos façades et un toit en pente, {connus} dont l'IGN connaît le type ou les matériaux");
        }
        using (var w = new FileStream(json + ".tmp", FileMode.Create))
        {
            int fait = 0;
            foreach (var (a, z, t) in changes.OrderBy(c => c.A)) { w.Write(b, fait, a - fait); w.Write(t, 0, t.Length); fait = z; }
            w.Write(b, fait, b.Length - fait);
        }
        // la mémoire d'abord : coupé entre les deux, l'état d'origine se retrouve quand même
        if (garde.Count > 0) { File.WriteAllText(marque + ".tmp", garde.ToJsonString()); File.Move(marque + ".tmp", marque, true); }
        File.Move(json + ".tmp", json, true);
        if (garde.Count == 0) File.Delete(marque);
        return dit;
    }
}
'@
}
$choix = [double[][]]@(@($Edits) | Where-Object { $_ } | ForEach-Object { , [double[]]$_ })
[RapideMaisons]::Relief = $Niveau -gt 0
[RapideMaisons]::Appliquer((Resolve-Path $Ir).Path, $choix, $Calage, (Join-Path $PSScriptRoot 'facades')) | ForEach-Object { Write-Host $_ }
