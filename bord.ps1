# Ce qui fait un bord de route habité (mode simple, pack français) : murets devant les maisons, poteaux et fils
# électriques, bornes blanches et chevrons des virages, herbes sèches. Appelé par lignes.ps1 après maisons.ps1. Rien de tout cela n'est relevé : c'est vraisemblable, placé d'après
# les vraies maisons, et jamais sur la route, une glissière, une rubalise ou un bâtiment. Tout ce qui est ajouté s'appelle
# acbord_ et s'enlève ; les herbes changées sont notées dans bord.txt.
param([Parameter(Mandatory)][string]$Ir, $Edits, [double[]]$Calage, [int]$Niveau = 0)
$ErrorActionPreference = 'Stop'
if (-not ('RapideBord' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

public static class RapideBord
{
    const string Nom = "acbord_", Image = "acrssg_", Boite = "acrmg_building";
    static double D(JsonNode n) => n.GetValue<double>();
    static double[] P(JsonNode n) => n.AsArray().Select(D).ToArray();
    static double N(string s) => double.Parse(s, CultureInfo.InvariantCulture);
    static double Carre(double x) => x * x;
    static double Hasard(double x, double z, double k) { double h = Math.Sin(x * 12.9898 + z * 78.233 + k * 37.719) * 43758.5453; return h - Math.Floor(h); }
    static double[] Lacet(double a) => new[] { 0, Math.Sin(a / 2), 0, Math.Cos(a / 2) };
    static JsonArray J(params double[] v) => new JsonArray(v.Select(x => (JsonNode)Math.Round(x, 5)).ToArray());

    class Bati { public double X, Z, L, W, A, H; public bool Dedans(double x, double z, double m)
        { double c = Math.Cos(A), s = Math.Sin(A), dx = x - X, dz = z - Z; return Math.Abs(dx * c - dz * s) < L / 2 + m && Math.Abs(dx * s + dz * c) < W / 2 + m; } }

    // un bord de la route : ses points tous les 2,5 m, et vers où est le dehors
    class Bord
    {
        public double[][] Pt, Dehors; public const double Pas = 2.5;
        public Bord(double[][] axe, double[][] cote)
        {
            var s = new double[axe.Length]; for (int i = 1; i < s.Length; i++) s[i] = s[i - 1] + Math.Sqrt(Carre(axe[i][0] - axe[i - 1][0]) + Carre(axe[i][2] - axe[i - 1][2]));
            int n = (int)(s[^1] / Pas); Pt = new double[n][]; Dehors = new double[n][];
            for (int k = 0, i = 0; k < n; k++)
            {
                double m = k * Pas; while (i < s.Length - 2 && s[i + 1] < m) i++;
                double u = (m - s[i]) / Math.Max(1e-6, s[i + 1] - s[i]);
                double[] M(double[][] l) => new[] { l[i][0] + u * (l[i + 1][0] - l[i][0]), l[i][1] + u * (l[i + 1][1] - l[i][1]), l[i][2] + u * (l[i + 1][2] - l[i][2]) };
                double[] a = M(axe), c = M(cote); double dx = c[0] - a[0], dz = c[2] - a[2], d = Math.Max(1e-6, Math.Sqrt(dx * dx + dz * dz));
                Pt[k] = c; Dehors[k] = new[] { dx / d, dz / d };
            }
        }
        public double[] A(int k, double loin) => new[] { Pt[k][0] + Dehors[k][0] * loin, Pt[k][1], Pt[k][2] + Dehors[k][1] * loin };
    }

    class Atelier
    {
        public JsonObject Modeles = new JsonObject(); public List<JsonNode> Poses = new List<JsonNode>(); public HashSet<string> Images = new HashSet<string>();
        public void Bloc(double x, double y, double z, double a, double l, double h, double w) => Poses.Add(new JsonObject { ["id"] = Nom + Poses.Count, ["template"] = Boite, ["kind"] = "basic", ["tag"] = null,
            ["transform"] = new JsonObject { ["position"] = J(x, y, z), ["rotation"] = J(Lacet(a)), ["scale"] = J(l, h, w), ["matrix"] = null } });
        public void Bande(string image, double x, double y, double z, double a, double h, double repete, params double[][] ligne) => BandeQ(image, x, y, z, Lacet(a), h, repete, ligne);
        // une boîte habillée de ses quatre côtés et du dessus : centre au sol, longueur, hauteur, épaisseur
        public void Boite4(string image, double x, double y, double z, double a, double l, double h, double w, double repete, bool dessus)
        {
            for (int i = 0; i < 4; i++)
            {
                double g = a + i * Math.PI / 2, demi = (i % 2 == 0 ? l : w) / 2, loin = (i % 2 == 0 ? w : l) / 2;
                Bande(image, x + Math.Sin(g) * loin, y + h, z + Math.Cos(g) * loin, g, h, repete, new[] { -demi, 0.0, 0.0 }, new[] { demi, 0.0, 0.0 });
            }
            if (!dessus) return;
            double c = Math.Cos(Math.PI / 4), s = -Math.Sin(Math.PI / 4), sa = Math.Sin(a / 2), ca = Math.Cos(a / 2);   // couchée : lacet, puis un quart de tour autour de x
            BandeQ(image, x - Math.Sin(a) * w / 2, y + h, z - Math.Cos(a) * w / 2, new[] { ca * s, sa * c, -sa * s, ca * c }, w, repete, new[] { new[] { -l / 2, 0.0, 0.0 }, new[] { l / 2, 0.0, 0.0 } });
        }
        public void BandeQ(string image, double x, double y, double z, double[] q, double h, double repete, double[][] ligne)
        {
            Images.Add(image);
            string F(double v) => ((long)Math.Round(v * 100)).ToString(CultureInfo.InvariantCulture).Replace('-', 'm');
            string cle = Nom + image + "_" + F(h) + "_" + F(repete) + "_" + string.Join("_", ligne.SelectMany(p => p).Select(F));
            if (!Modeles.ContainsKey(cle)) Modeles[cle] = new JsonObject { ["on_road"] = true,
                ["acr_strip"] = new JsonObject { ["texture"] = "render/" + Image + image + ".dds", ["height_m"] = Math.Round(h, 3), ["repeat_m"] = Math.Round(repete, 3), ["line"] = new JsonArray(ligne.Select(p => (JsonNode)J(p)).ToArray()) },
                ["decor"] = true, ["source"] = "acr-simple-special-generator", ["renderables"] = new JsonArray(cle), ["inactive_subentities"] = 0, ["constraints"] = 0,
                ["bodies"] = new JsonArray(new JsonObject { ["sub_entity"] = cle, ["static"] = true, ["renderable"] = cle, ["shapes"] = new JsonArray() }) };
            Poses.Add(new JsonObject { ["id"] = Nom + Poses.Count, ["template"] = cle, ["kind"] = "basic", ["tag"] = null,
                ["transform"] = new JsonObject { ["position"] = J(x, y, z), ["rotation"] = J(q), ["scale"] = null, ["matrix"] = null } });
        }
    }

    public static bool Relief;
    // ce qu'est le sol à cet endroit, d'après la carte de l'appli (render/land_cover) ; "" : elle n'en dit rien
    static Func<double, double, string> Carte(string dir)
    {
        string f = Path.Combine(dir, "render", "land_cover", "manifest.json"); if (!File.Exists(f)) return (x, z) => ""; var m = JsonNode.Parse(File.ReadAllText(f)); int w = m["width"].GetValue<int>(), h = m["height"].GetValue<int>(); var c = new byte[w * h]; var noms = m["classes"].AsArray().Select(q => (string)q).ToArray(); double x0 = D(m["min_x"]), z0 = D(m["min_z"]), p = D(m["cell_m"]);
        using (var s = new System.IO.Compression.GZipStream(File.OpenRead(Path.Combine(Path.GetDirectoryName(f), (string)m["grid"])), System.IO.Compression.CompressionMode.Decompress)) { int lu = 0, n; while (lu < c.Length && (n = s.Read(c, lu, c.Length - lu)) > 0) lu += n; }
        return (x, z) => { int i = (int)Math.Floor((x - x0) / p), j = (int)Math.Floor((z - z0) / p); return i < 0 || j < 0 || i >= w || j >= h ? "" : noms[c[j * w + i]]; };
    }
    public static string[] Appliquer(string dir, double[][] choix, string images)
    {
        string json = Path.Combine(dir, "stage.json"), marque = Path.Combine(dir, "bord.txt");
        bool actif = choix.Length > 1 && (int)choix[1][0] / 10 > 0;
        if (!actif && !File.Exists(marque)) return new string[0];
        bool sud = actif && choix[0][0] == 2;
        var avant = new Dictionary<string, (string T, double S)>(); var retires = new List<string>(); var sansMur = new HashSet<int>(); int murs = 0;
        if (File.Exists(marque)) foreach (var l in File.ReadLines(marque)) { var v = l.Split('\t'); if (v.Length == 3) avant[v[0]] = (v[1], N(v[2])); else if (v.Length == 2 && v[0] == "mur") retires.Add(v[1]); }
        byte[] o = File.ReadAllBytes(json);
        (int A, int B) modeles = (-1, -1), portes = (-1, -1); int ouvre = -1, ferme = -1;
        var poses = new List<(int A, int B, int G)>();   // G : 1 bâtiment, 2 à nous, 3 herbe, 4 obstacle, 0 le reste
        var lit = new Utf8JsonReader(o); string p1 = null, p2 = null;
        while (lit.Read())
        {
            if (lit.TokenType == JsonTokenType.PropertyName) { if (lit.CurrentDepth == 1) { p1 = lit.GetString(); p2 = null; } else if (lit.CurrentDepth == 2) p2 = lit.GetString(); continue; }
            if (lit.CurrentDepth == 1 && p1 == "gates" && lit.TokenType == JsonTokenType.StartArray) { int a = (int)lit.TokenStartIndex; lit.Skip(); portes = (a, (int)lit.BytesConsumed); }
            else if (lit.CurrentDepth == 2 && p1 == "objects" && p2 == "templates" && lit.TokenType == JsonTokenType.StartObject) { int a = (int)lit.TokenStartIndex; lit.Skip(); modeles = (a, (int)lit.BytesConsumed); }
            else if (lit.CurrentDepth == 2 && p1 == "objects" && p2 == "instances" && lit.TokenType == JsonTokenType.StartArray)
            {
                ouvre = (int)lit.TokenStartIndex;
                while (lit.Read() && lit.TokenType != JsonTokenType.EndArray)
                {
                    int a = (int)lit.TokenStartIndex, d = lit.CurrentDepth, g = 4;
                    while (lit.Read() && !(lit.TokenType == JsonTokenType.EndObject && lit.CurrentDepth == d))
                        if (lit.TokenType == JsonTokenType.PropertyName && lit.CurrentDepth == d + 1 && lit.ValueTextEquals("id"))
                        {
                            lit.Read(); string id = lit.GetString();
                            g = id.StartsWith("house_") || id.StartsWith("building_") ? 1 : id.StartsWith(Nom) ? 2 : id.StartsWith("grass_") ? 3
                                : id.StartsWith("tree_") || id.StartsWith("far_tree_") || id.StartsWith("shrub_") || id.StartsWith("stone_") || id.StartsWith("low_") || id.StartsWith("loose_") || id.StartsWith(Image) || id.StartsWith("acloin_") ? 0 : 4;
                        }
                    poses.Add((a, (int)lit.BytesConsumed, g));
                }
                ferme = (int)lit.TokenStartIndex;
            }
        }
        if (modeles.A < 0 || ouvre < 0 || portes.A < 0) return new string[0];
        JsonNode Lire((int A, int B) m) => JsonNode.Parse(o.AsSpan(m.A, m.B - m.A));
        var tpl = Lire(modeles).AsObject(); foreach (var k in tpl.Select(x => x.Key).Where(k => k.StartsWith(Nom)).ToList()) tpl.Remove(k);
        var gates = Lire(portes).AsArray(); double[][] Rang(string c) => gates.Select(g => P(g[c])).ToArray();
        var axe = Rang("crossing"); var bords = new[] { new Bord(axe, Rang("left")), new Bord(axe, Rang("right")) }; int n = bords[0].Pt.Length;
        // les points des deux bords par cases de 8 m : à quelle distance de la route est un endroit
        var cases = new Dictionary<(int, int), List<(int Cote, int K)>>();
        for (int c = 0; c < 2; c++) for (int k = 0; k < n; k++)
        { var q = bords[c].Pt[k]; var i = ((int)Math.Floor(q[0] / 8), (int)Math.Floor(q[2] / 8)); if (!cases.TryGetValue(i, out var u)) cases[i] = u = new List<(int, int)>(); u.Add((c, k)); }
        // distance signée au bord le plus proche (négative : sur la route) ; 99 : loin
        double Hors(double x, double z)
        {
            int cx = (int)Math.Floor(x / 8), cz = (int)Math.Floor(z / 8); double m = 1e9; (int C, int K) q = (0, -1);
            for (int i = -2; i <= 2; i++) for (int j = -2; j <= 2; j++) if (cases.TryGetValue((cx + i, cz + j), out var u))
                foreach (var v in u) { var t = bords[v.Cote].Pt[v.K]; double d = Carre(t[0] - x) + Carre(t[2] - z); if (d < m) { m = d; q = v; } }
            if (q.K < 0) return 99; var b = bords[q.C]; return (x - b.Pt[q.K][0]) * b.Dehors[q.K][0] + (z - b.Pt[q.K][2]) * b.Dehors[q.K][1];
        }

        var at = new Atelier(); int murets = 0, poteaux = 0, herbes = 0; double metres = 0; int bornes = 0, panneaux = 0;
        if (actif)
        {
            var batis = new List<Bati>(); var gene = new HashSet<(int, int)>();
            foreach (var m in poses)
            {
                if (m.G == 4) { var q = P(Lire((m.A, m.B))["transform"]["position"]); gene.Add(((int)Math.Floor(q[0] / 2), (int)Math.Floor(q[2] / 2))); }
                if (m.G != 1) continue;
                var i = Lire((m.A, m.B)); var tr = i["transform"]; var p = P(tr["position"]); var e = P(tr["scale"]); var r = P(tr["rotation"]); var dim = tpl[(string)i["template"]]?["bodies"]?[0]?["shapes"]?[0]?["dimensions"];
                if (dim == null) continue;
                batis.Add(new Bati { X = p[0], Z = p[2], L = D(dim["width"]) * e[0], H = D(dim["height"]) * e[1], W = D(dim["length"]) * e[2], A = 2 * Math.Atan2(r[1], r[3]) });
            }
            bool Gene(double x, double z, int r) { int cx = (int)Math.Floor(x / 2), cz = (int)Math.Floor(z / 2); for (int i = -r; i <= r; i++) for (int j = -r; j <= r; j++) if (gene.Contains((cx + i, cz + j))) return true; return false; }
            bool Libre(double[] q, double loin, int r) => Hors(q[0], q[2]) > loin - 0.6 && !Gene(q[0], q[2], r) && !batis.Any(b => b.Dedans(q[0], q[2], 0.4));

            // le bord le plus proche de chaque bâtiment
            var ici = new List<(Bati B, int C, int K, double Loin)>();
            foreach (var b in batis)
            {
                double m = 1e9; int c0 = 0, k0 = 0;
                for (int c = 0; c < 2; c++) for (int k = 0; k < n; k += 2) { var t = bords[c].Pt[k]; double d = Carre(t[0] - b.X) + Carre(t[2] - b.Z); if (d < m) { m = d; c0 = c; k0 = k; } }
                ici.Add((b, c0, k0, Math.Sqrt(m)));
            }
            // les murets : devant deux maisons sur trois, avec un portail
            const double Devant = 1.9; var mure = new int[2, n]; var haut = new double[2, n];
            foreach (var (b, c, k, loin) in ici)
            {
                double aire = b.L * b.W; if (aire < 45 || aire > 260 || b.H < 3 || loin - Math.Min(b.L, b.W) / 2 < 3 || loin > 26 || Hasard(b.X, b.Z, 5) > 0.67) continue;
                int demi = (int)((Math.Max(b.L, b.W) / 2 + 5) / Bord.Pas), portail = k + (int)Math.Round((Hasard(b.X, b.Z, 6) - 0.5) * demi);
                bool bois_ = Hasard(b.X, b.Z, 10) < 0.42; if (bois_ && (!Relief || Hasard(b.X, b.Z, 11) < 0.35)) continue;   // celle-ci n'a pas de clôture, ou une palissade
                int teinte = bois_ ? 5 : 1 + (int)(Hasard(b.X, b.Z, 7) * 4); double h = (bois_ ? 1.05 : 0.8) + (bois_ ? 0.45 : 0.7) * Hasard(b.X, b.Z, 8);
                for (int i = Math.Max(0, k - demi); i < Math.Min(n - 1, k + demi); i++)
                    if (mure[c, i] == 0 && Math.Abs(i - portail) > 0 && Libre(bords[c].A(i, Devant), Devant, 1) && Libre(bords[c].A(i + 1, Devant), Devant, 1)) { mure[c, i] = teinte; haut[c, i] = h; }
            }
            var teintes = sud ? new[] { "", "ocre", "pierre", "blanc", "rose" } : new[] { "", "blanc", "gris", "blanc", "pierre" };
            for (int c = 0; c < 2; c++) for (int i = 0; i < n - 1; i++)
            {
                if (mure[c, i] == 0) continue;
                int j = i; while (j < n - 1 && j - i < 2 && mure[c, j] == mure[c, i] && haut[c, j] == haut[c, i]) j++;   // des pans de 5 m au plus
                var a = bords[c].A(i, Devant); var z = bords[c].A(j, Devant); double dx = z[0] - a[0], dz = z[2] - a[2], l = Math.Sqrt(dx * dx + dz * dz) + 0.03, lac = Math.Atan2(-dz, dx);
                double x = (a[0] + z[0]) / 2, zz = (a[2] + z[2]) / 2, bas = Math.Min(a[1], z[1]) - 1, h = Math.Max(a[1], z[1]) + haut[c, i] - bas; bool planches = mure[c, i] == 5; string im = planches ? "palissade" : "mur_" + teintes[mure[c, i]]; double ep = planches ? 0.06 : 0.2;
                at.Bloc(x, bas, zz, lac, l, h, ep);
                at.Boite4(im, x, bas, zz, lac, l + 0.04, h + 0.02, ep + 0.06, 3.2, true);
                if (!planches) at.Boite4("beton", x, bas + h + 0.02, zz, lac, l + 0.08, 0.06, 0.34, 3.2, true);   // le chaperon
                murets++; metres += l; i = j - 1;
            }
            // la ligne électrique : le long des parties habitées, du côté où il y a le plus de maisons
            var habite = new bool[n]; foreach (var (b, c, k, loin) in ici) if (loin < 50) for (int i = Math.Max(0, k - 28); i <= Math.Min(n - 1, k + 28); i++) habite[i] = true;
            for (int de = 0; de < n; de++)
            {
                if (!habite[de]) continue; int vers = de; while (vers < n && habite[vers]) vers++;
                if (vers - de > 36)
                {
                    int cote = ici.Count(q => q.K >= de && q.K < vers && q.C == 0 && q.Loin < 50) > ici.Count(q => q.K >= de && q.K < vers && q.C == 1 && q.Loin < 50) ? 0 : 1;
                    bool bois = Hasard(bords[0].Pt[de][0], bords[0].Pt[de][2], 9) < 0.6; double[] dernier = null;
                    for (int k = de + 2; k < vers; k += 16)
                    {
                        double[] q = null; foreach (int e in new[] { 0, 2, -2, 4, -4 }) { int i = k + e; if (i < 0 || i >= n) continue; var t = bords[cote].A(i, 2.6); if (Libre(t, 2.6, 1)) { q = t; break; } }
                        if (q == null) { dernier = null; continue; }
                        double lac = Hasard(q[0], q[2], 3) * 0.3, r = 0.13;
                        at.Bloc(q[0], q[1] - 2, q[2], lac, 2 * r - 0.02, 10, 2 * r - 0.02);
                        for (int f = 0; f < 4; f++) { double g = lac + f * Math.PI / 2; at.Bande(bois ? "poteau" : "poteau_beton", q[0] + Math.Sin(g) * r, q[1] + 8.03, q[2] + Math.Cos(g) * r, g, 10, 0.8, new[] { -r, 0.0, 0.0 }, new[] { r, 0.0, 0.0 }); }
                        poteaux++;
                        if (dernier != null)
                        {
                            double dx = q[0] - dernier[0], dy = q[1] - dernier[1], dz = q[2] - dernier[2], l = Math.Sqrt(dx * dx + dz * dz), px = -dz / l, pz = dx / l;
                            if (l < 62) foreach (var (h, d) in new[] { (7.8, 0.0), (7.5, 0.18), (7.5, -0.18), (6.3, 0.0) })
                            {   // un fil pend un peu
                                double fleche = 0.0004 * l * l * (h < 7 ? 1.6 : 1);
                                at.Bande("fil", dernier[0] + px * d, dernier[1] + h, dernier[2] + pz * d, 0, h < 7 ? 0.045 : 0.03, 4, Enumerable.Range(0, 9).Select(i => { double u = i / 8.0; return new[] { dx * u, dy * u - 4 * fleche * u * (1 - u), dz * u }; }).ToArray());
                            }
                        }
                        dernier = q;
                    }
                }
                de = vers;
            }
            // les virages : des bornes blanches au dehors, des chevrons quand c'est serré
            var milieu = Enumerable.Range(0, n).Select(k => new[] { (bords[0].Pt[k][0] + bords[1].Pt[k][0]) / 2, (bords[0].Pt[k][2] + bords[1].Pt[k][2]) / 2 }).ToArray();
            double derniere = -99, dernier_ = -99;
            for (int k = 6; k < n - 6; k++)
            {
                double ax = milieu[k][0] - milieu[k - 5][0], az = milieu[k][1] - milieu[k - 5][1], bx = milieu[k + 5][0] - milieu[k][0], bz = milieu[k + 5][1] - milieu[k][1];
                double tour = Math.Atan2(ax * bz - az * bx, ax * bx + az * bz), rayon = 5 * Bord.Pas / Math.Max(1e-6, Math.Abs(tour)); if (rayon > 130) continue;
                // z va vers le sud : un angle positif tourne à droite ; le dehors est alors à gauche
                int c = tour > 0 ? 0 : 1; double m = k * Bord.Pas;
                bool serre = rayon < 65;
                if (serre && m - dernier_ > 12)
                {
                    var q = bords[c].A(k, 1.7); double t = Math.Sqrt(bx * bx + bz * bz), fx = bx / t, fz = bz / t;   // le sens de la marche ; à droite : (-fz, fx)
                    double dx = (tour > 0 ? -fz : fz) * 0.5, dz = (tour > 0 ? fx : -fx) * 0.5;
                    if (Libre(q, 1.7, 0))
                    {
                        at.Bande("chevrons", q[0], q[1] + 1.35, q[2], 0, 0.5, 1, new[] { -dx, 0.0, -dz }, new[] { dx, 0.0, dz });
                        at.Bande("poteau_beton", q[0] + fx * 0.03, q[1] + 1.35, q[2] + fz * 0.03, 0, 0.5, 1, new[] { -dx, 0.0, -dz }, new[] { dx, 0.0, dz });   // le dos est gris
                        at.Boite4("poteau_beton", q[0] + fx * 0.07, q[1] - 0.8, q[2] + fz * 0.07, 0, 0.06, 2.1, 0.06, 0.4, false);
                        panneaux++; dernier_ = m;
                    }
                }
                if (m - derniere > (serre ? 8 : 14))
                {
                    var q = bords[c].A(k, 1.15);
                    if (Libre(q, 1.15, 0)) { at.Boite4("borne", q[0], q[1] - 0.25, q[2], Hasard(q[0], q[2], 4), 0.11, 1.05, 0.11, 0.4, true); bornes++; derniere = m; }
                }
            }
            // les murs de soutènement que l'appli invente au pied des pentes : trop hauts, penchés ou trop courts, ils s'en vont
            foreach (var suite in poses.Select((m, k) => (M: m, K: k)).Where(q => q.M.G == 4).Select(q => (q.K, I: Lire((q.M.A, q.M.B)))).Where(q => ((string)q.I["id"]).StartsWith("wall_")).GroupBy(q => ((string)q.I["id"])[..((string)q.I["id"]).LastIndexOf('_')]))
            {
                var pans = suite.Select(q => { var e = q.I["transform"]["scale"] == null ? new[] { 1.0, 1, 1 } : P(q.I["transform"]["scale"]); var r = P(q.I["transform"]["rotation"]); return (q.K, L: 2 * e[0], H: e[1], Droit: 1 - 2 * (r[0] * r[0] + r[2] * r[2])); }).ToList();
                if (pans.Sum(q => q.L) >= 16 && pans.All(q => q.H <= 3.7 && q.Droit > 0.96)) continue;
                foreach (var q in pans) { sansMur.Add(q.K); murs++; }
            }
            if (!tpl.ContainsKey(Boite)) tpl[Boite] = new JsonObject { ["source"] = "acr-map-generator scenery", ["renderables"] = new JsonArray(Boite), ["inactive_subentities"] = 0, ["constraints"] = 0,
                ["bodies"] = new JsonArray(new JsonObject { ["sub_entity"] = Boite, ["static"] = true, ["renderable"] = Boite, ["shapes"] = new JsonArray(new JsonObject { ["id"] = Boite + "_col", ["kind"] = "box",
                    ["dimensions"] = new JsonObject { ["width"] = 1.0, ["height"] = 1.0, ["length"] = 1.0, ["shell"] = 0.0 }, ["transform"] = new JsonObject { ["position"] = J(0, 0.5, 0), ["rotation"] = J(0, 0, 0, 1), ["scale"] = null, ["matrix"] = null },
                    ["shape_class"] = "sConcrete", ["dr2_material"] = null, ["acr_wall"] = "PM_WallConcrete", ["breaks_on_impulse"] = null }) }) };
            foreach (var i in at.Images)
            { string de = Path.Combine(images, i + ".dds"); if (!File.Exists(de)) throw new FileNotFoundException("texture absente : " + i); Directory.CreateDirectory(Path.Combine(dir, "render")); File.Copy(de, Path.Combine(dir, "render", Image + i + ".dds"), true); }
        }

        // les herbes sèches, de 0,7 à 9 m du bord : (nom, chemin, taille de ... à)
        string paille = "/Game/Foliage/GroundCover/Greece/DryStrawGrass/SM_DryStrawGrass_01";
        var hautes = new[] { ("drystrawgrass_01", paille, 1.5, 2.2), ("drystrawgrass_01", paille, 2.0, 2.9), ("drystrawgrass_01", paille, 1.7, 2.4), ("drystrawgrass_01", paille, 1.4, 2.0), ("drygrass04", "/Game/Foliage/GroundCover/DryGrass04/SM_Drygrass04", 0.45, 0.7) };
        // l'herbe sèche selon l'endroit, et par taches : peu sous les bois, un peu dans les prés, beaucoup au bord des champs
        var carte = Relief ? Carte(dir) : null;
        double Seche(double x, double z)
        {
            if (carte == null) return 0.75; var sorte = new[] { (0.0, 0.0), (6.0, 0.0), (-6.0, 0.0), (0.0, 6.0), (0.0, -6.0) }.Select(d => carte(x + d.Item1, z + d.Item2)).FirstOrDefault(q => q != "") ?? "";
            double part = sorte switch { "forest" or "forest_conifer" => 0.12, "meadow" or "wetland" or "yard" => 0.35, "crop" => 0.5, "straw" or "soil" => 0.9, "scrub" => 0.75, _ => 0.5 };
            double i = Math.Floor(x / 14), j = Math.Floor(z / 14), u = x / 14 - i, v = z / 14 - j, t = (Hasard(i, j, 41) * (1 - u) + Hasard(i + 1, j, 41) * u) * (1 - v) + (Hasard(i, j + 1, 41) * (1 - u) + Hasard(i + 1, j + 1, 41) * u) * v; return Math.Min(0.92, part * (0.35 + 1.3 * t));
        }
        var notes = new StringBuilder(); if (actif) foreach (var t in retires) notes.Append("mur\t").Append(t).Append('\n');
        string tmp = json + ".tmp";
        using (var w = new FileStream(tmp, FileMode.Create))
        {
            var corps = new MemoryStream(o.Length); corps.WriteByte((byte)'['); bool premier = true;
            void Mettre(ReadOnlySpan<byte> x) { if (!premier) corps.WriteByte((byte)','); premier = false; corps.Write(x); }
            if (!actif) foreach (var t in retires) Mettre(Encoding.UTF8.GetBytes(t));
            for (int k = 0; k < poses.Count; k++)
            {
                var m = poses[k]; if (m.G == 2) continue; if (sansMur.Contains(k)) { notes.Append("mur\t").Append(Lire((m.A, m.B)).ToJsonString()).Append('\n'); continue; }
                if (m.G != 3) { Mettre(o.AsSpan(m.A, m.B - m.A)); continue; }
                var a = Lire((m.A, m.B)); string id = (string)a["id"], nom = (string)a["template"]; var tr = a["transform"]; double s = P(tr["scale"])[0]; bool change = false;
                if (avant.TryGetValue(id, out var v)) { nom = v.T; s = v.S; change = true; }
                if (actif && (nom.EndsWith("_wildgrass02") || nom.EndsWith("_willow_01") || nom.EndsWith("_grasstall_01")))
                {
                    var p = P(tr["position"]); double h = Hasard(p[0], p[2], 1);
                    double part = Seche(p[0], p[2]); if (h < part && Hors(p[0], p[2]) is > 0.7 and < 9)
                    {
                        var (hn, chemin, s0, s1) = hautes[Math.Min(hautes.Length - 1, (int)(h / part * hautes.Length))]; string t = "acrmg_decor_" + hn;
                        if (!tpl.ContainsKey(t))
                        {   // le même modèle avec une autre plante, dans sa propre matière
                            var c = JsonNode.Parse(tpl[nom].ToJsonString().Replace(nom, t)); c["acr_render"]["mesh"] = chemin; if (c["acr_render"]["materials"] != null) c["acr_render"].AsObject().Remove("materials"); tpl[t] = c;
                        }
                        notes.Append(id).Append('\t').Append(nom).Append('\t').Append(s.ToString("R", CultureInfo.InvariantCulture)).Append('\n');
                        nom = t; s = Math.Round(s0 + (s1 - s0) * Hasard(p[0], p[2], 2), 3); change = true; herbes++;
                    }
                }
                if (change) { a["template"] = nom; tr["scale"] = new JsonArray(s, s, s); Mettre(Encoding.UTF8.GetBytes(a.ToJsonString())); } else Mettre(o.AsSpan(m.A, m.B - m.A));
            }
            foreach (var x in at.Poses) Mettre(Encoding.UTF8.GetBytes(x.ToJsonString()));
            corps.WriteByte((byte)']');
            foreach (var kv in at.Modeles.ToList()) { at.Modeles.Remove(kv.Key); tpl[kv.Key] = kv.Value; }
            var parts = new List<(int A, int B, byte[] T)> { (ouvre, ferme + 1, corps.ToArray()), (modeles.A, modeles.B, Encoding.UTF8.GetBytes(tpl.ToJsonString())) };
            int fait = 0; foreach (var (x, y, t) in parts.OrderBy(q => q.A)) { w.Write(o, fait, x - fait); w.Write(t, 0, t.Length); fait = y; }
            w.Write(o, fait, o.Length - fait);
        }
        if (actif) File.WriteAllText(marque, notes.ToString());
        File.Move(tmp, json, true);
        if (!actif) { File.Delete(marque); return new[] { "bord de route : celui de l'appli" }; }
        return new[] { $"bord de route : {metres:0} m de murets, {poteaux} poteaux électriques, {bornes} bornes et {panneaux} chevrons, {murs + retires.Count} pans de mur invraisemblables enlevés, {herbes} touffes d'herbe sèche" };
    }
}
'@
}
$choix = [double[][]]@(@($Edits) | Where-Object { $_ } | ForEach-Object { , [double[]]$_ })
[RapideBord]::Relief = $Niveau -gt 0
[RapideBord]::Appliquer((Resolve-Path $Ir).Path, $choix, (Join-Path $PSScriptRoot 'facades')) | ForEach-Object { Write-Host $_ }
