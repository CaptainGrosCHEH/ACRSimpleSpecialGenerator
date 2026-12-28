# Lignes peintes par portion, taille des murs et clôtures, densité des arbres, sol aplani (mode simple, pack français). Appelé par gen-ir-spec.ps1 avant la fabrication du mod. L'appli
# génère toutes les lignes, pleines ; ici, les triangles qui ne doivent pas être peints redeviennent de l'asphalte dans
# collision.glb. Les portions sont dans une version des notes que l'appli ne lit pas (<spéciale>.pacenotes.json, others).
# L'état d'origine reste dans le fichier : relancer sans regénérer repart toujours de lui.
param([Parameter(Mandatory)][string]$Ir)
$ErrorActionPreference = 'Stop'
if (-not ('RapideLignes' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json.Nodes;

public static class RapideLignes
{
    const string Nom = "Lignes peintes (mode simple)";
    const double Trait = 3.5, Cycle = 12.5;   // m : les pointillés de l'appli
    static double D(JsonNode n) => n.GetValue<double>();
    static int I(JsonNode n) => n.GetValue<int>();
    static double[] P(JsonNode n) => n.AsArray().Select(D).ToArray();
    static double Carre(double x) => x * x;

    // lon, lat -> mètres est, nord depuis le départ (ellipsoïde GRS80)
    static double[] Metres(double[] ll, double lon0, double lat0)
    {
        const double A = 6378137, E2 = 0.00669438;
        double f = (ll[1] + lat0) / 2 * Math.PI / 180, w = 1 - E2 * Carre(Math.Sin(f));
        return new[] { (ll[0] - lon0) * Math.PI / 180 * A / Math.Sqrt(w) * Math.Cos(f), (ll[1] - lat0) * Math.PI / 180 * A * (1 - E2) / Math.Pow(w, 1.5) };
    }
    static double[] Poser(double[] p, double x0, double z0, double g, double e)
    {
        double c = Math.Cos(g) * e, s = Math.Sin(g) * e;
        return new[] { x0 + p[0] * c - p[1] * s, z0 - (p[0] * s + p[1] * c) };
    }
    static int Proche(double[][] l, double x, double z, out double d2, int pas = 1)
    {
        int k = 0; d2 = double.MaxValue;
        for (int i = 0; i < l.Length; i += pas) { double d = Carre(l[i][0] - x) + Carre(l[i][2] - z); if (d < d2) { d2 = d; k = i; } }
        return k;
    }
    // le nord de la carte n'est pas celui du fichier : l'angle (et l'échelle) qui met les repères sur la route
    static double Ecart(double[][] l, List<double[]> reperes, double x0, double z0, double g, double e, int pas)
    {
        var d = reperes.Select(r => { var q = Poser(r, x0, z0, g, e); Proche(l, q[0], q[1], out double d2, pas); return Math.Sqrt(d2); }).OrderBy(v => v).ToArray();
        int n = Math.Max(1, d.Length * 3 / 4);   // sans les pires : une partie de la route a pu être redessinée
        return d.Take(n).Average();
    }

    static (double, double, double) Caler(double[][] l, List<double[]> reperes, double[] depart, double pas)
    {
        double g0 = 0, e0 = 1, mieux = double.MaxValue;
        int gros = Math.Max(1, (int)(4 / pas));
        for (double g = -6; g <= 6; g += 0.1) { double q = Ecart(l, reperes, depart[0], depart[2], g * Math.PI / 180, 1, gros); if (q < mieux) { mieux = q; g0 = g; } }
        mieux = Ecart(l, reperes, depart[0], depart[2], g0 * Math.PI / 180, 1, 1);
        for (double dg = 0.05, de = 0.0005; dg > 0.0005; dg /= 2, de /= 2)
            for (bool bouge = true; bouge;)
            {
                bouge = false;
                foreach (var (a, b) in new[] { (dg, 0.0), (-dg, 0.0), (0.0, de), (0.0, -de) })
                {
                    if (Math.Abs(e0 + b - 1) > 0.003) continue;
                    double q = Ecart(l, reperes, depart[0], depart[2], (g0 + a) * Math.PI / 180, e0 + b, 1);
                    if (q < mieux - 1e-4) { mieux = q; g0 += a; e0 += b; bouge = true; }
                }
            }
        if (mieux > 6) throw new Exception($"les réglages par portion (lignes peintes, taille des murs) ne tombent plus sur la route ({mieux:0} m d'écart). Dans « Changer la route, les objets et le décor », refaites-en un, puis regénérez");
        return (g0, e0, mieux);
    }

    static JsonArray Version(string dir, string nom)
    {
        string s = Path.GetDirectoryName(Path.GetDirectoryName(dir.TrimEnd('/', '\\')));
        string notes = Path.Combine(s, Path.GetFileName(s) + ".pacenotes.json");
        if (File.Exists(notes))
            foreach (var o in JsonNode.Parse(File.ReadAllText(notes))["others"]?.AsArray() ?? new JsonArray())
                if ((string)o["name"] == nom) return o["edits"].AsArray();
        return null;
    }

    // ---- pour maisons.ps1 et foret.ps1 : ce que le mode simple a noté, et le passage de lon, lat aux mètres du fichier
    public static double[][] Notes(string dir, string nom) =>
        (Version(dir, nom) ?? new JsonArray()).Where(e => e["delete"] == null || !e["delete"].GetValue<bool>()).Select(e => P(e["at"])).ToArray();
    public static double[] Calage(string dir, string nom)
    {
        var stage = JsonNode.Parse(File.ReadAllBytes(Path.Combine(dir, "stage.json")));
        var l = stage["road_line"].AsArray().Select(P).ToArray();
        double lon0 = D(stage["coordinates"]["start_geo"]["lon"]), lat0 = D(stage["coordinates"]["start_geo"]["lat"]);
        var depart = P(stage["timing"].AsArray().First(v => (string)v["type"] == "start")["position"]);
        var reperes = Version(dir, nom).Where(e => e["delete"] != null && e["delete"].GetValue<bool>()).Select(e => Metres(P(e["at"]), lon0, lat0)).ToList();
        var (g, e0, _) = Caler(l, reperes, depart, D(stage["total_distance_m"]) / (l.Length - 1));
        return new[] { lon0, lat0, depart[0], depart[2], g * Math.PI / 180, e0 };
    }

    // ---- la taille des murs et des clôtures : l'échelle de leurs morceaux dans stage.json, image et collision ensemble
    const string NomTailles = "Tailles (mode simple)";
    // nom, hauteur et épaisseur du morceau de l'appli ; Mur : sa hauteur se compte au-dessus de la route
    static readonly (string Nom, double H, double E, bool Mur)[] Genres = { ("parapet", 0.8, 0.45, true), ("wall", 1, 0.6, true), ("wooden_fence", 1.2, 0, false), ("wire_fence", 1.7, 0, false) };
    class Taille { public int Genre; public string Cote; public double A, B, H, E; public int N; }

    static double[] Tourner(double[] q, double x, double y, double z)
    {   // v + 2 q x (q x v + w v)
        double a = q[1] * z - q[2] * y + q[3] * x, b = q[2] * x - q[0] * z + q[3] * y, c = q[0] * y - q[1] * x + q[3] * z;
        return new[] { x + 2 * (q[1] * c - q[2] * b), y + 2 * (q[2] * a - q[0] * c), z + 2 * (q[0] * b - q[1] * a) };
    }

    // ---- aplanir : la route, et le sol à côté, sans leurs bosses. Des lignes de hauteurs parallèles à la route (tous les
    // 50 cm) sont lissées chacune dans sa longueur : un fossé ou un talus régulier ne change pas. L'écart de hauteur est
    // gardé dans aplanir.json comme une carte (distance le long de la route, distance à son axe) : elle s'ajoute au sol, aux
    // hauteurs de stage.json et aux objets, et s'enlève de même.
    const string NomAplanir = "Aplanir (mode simple)";
    const double PasLat = 0.5;
    class Carte { public int De, NM, NL; public double Lat0; public float[] E; }   // E[(m - De) * NL + lat]
    class Axe
    {
        public double[][] L; public double Pas; public double[] Tx, Tz;
        readonly Dictionary<(int, int), List<int>> cases = new Dictionary<(int, int), List<int>>();
        public Axe(double[][] l, double pas)
        {
            L = l; Pas = pas; int n = l.Length; Tx = new double[n]; Tz = new double[n];
            for (int i = 0; i < n; i++)
            {
                double[] a = l[Math.Max(0, i - 2)], b = l[Math.Min(n - 1, i + 2)];
                double t = Math.Max(1e-9, Math.Sqrt(Carre(b[0] - a[0]) + Carre(b[2] - a[2])));
                Tx[i] = (b[0] - a[0]) / t; Tz[i] = (b[2] - a[2]) / t;
                var c = ((int)Math.Floor(l[i][0] / 16), (int)Math.Floor(l[i][2] / 16));
                if (!cases.TryGetValue(c, out var q)) cases[c] = q = new List<int>();
                q.Add(i);
            }
        }
        // m : en points de la route ; lat : à droite ; part : 0 à mi-chemin d'une autre partie de la route, 1 loin d'elle
        public bool Ou(double x, double y, double z, out double m, out double lat, out double part)
        {
            int cx = (int)Math.Floor(x / 16), cz = (int)Math.Floor(z / 16), k = -1; double d2 = double.MaxValue; m = lat = part = 0;
            for (int a = -1; a <= 1; a++) for (int b = -1; b <= 1; b++)
                if (cases.TryGetValue((cx + a, cz + b), out var q))
                    foreach (int i in q)
                    {
                        double d = Carre(L[i][0] - x) + Carre(L[i][2] - z);
                        if (d < d2 && Math.Abs(L[i][1] - y) <= 5 + 1.3 * Math.Sqrt(d)) { d2 = d; k = i; }
                    }
            if (k < 0) return false;
            double autre = double.MaxValue;
            for (int a = -1; a <= 1; a++) for (int b = -1; b <= 1; b++)
                if (cases.TryGetValue((cx + a, cz + b), out var q))
                    foreach (int i in q) if (Math.Abs(i - k) * Pas > 3 * Math.Sqrt(d2) + 25) autre = Math.Min(autre, Carre(L[i][0] - x) + Carre(L[i][2] - z));
            double dx = x - L[k][0], dz = z - L[k][2];
            m = Math.Clamp(k + (dx * Tx[k] + dz * Tz[k]) / Pas, 0, L.Length - 1);
            lat = dz * Tx[k] - dx * Tz[k];
            part = autre == double.MaxValue ? 1 : Doux((Math.Sqrt(autre) - Math.Sqrt(d2)) / 4);
            return true;
        }
    }
    static double Doux(double u) { u = Math.Clamp(u, 0, 1); return u * u * (3 - 2 * u); }
    static double Ecart(Axe axe, List<Carte> cartes, double x, double y, double z)
    {
        if (!axe.Ou(x, y, z, out double m, out double lat, out double part)) return 0;
        double e = 0;
        foreach (var c in cartes)
        {
            double u = m - c.De, v = (lat - c.Lat0) / PasLat;
            if (u < 0 || v < 0 || u > c.NM - 1 || v > c.NL - 1) continue;
            int i = Math.Min((int)u, c.NM - 2), j = Math.Min((int)v, c.NL - 2); u -= i; v -= j;
            e += (1 - u) * ((1 - v) * c.E[i * c.NL + j] + v * c.E[i * c.NL + j + 1]) + u * ((1 - v) * c.E[(i + 1) * c.NL + j] + v * c.E[(i + 1) * c.NL + j + 1]);
        }
        return e * part;
    }

    // les hauteurs du sol, où qu'on les demande
    class Sol
    {
        readonly float[] p; readonly List<int> tri = new List<int>(); readonly Dictionary<(int, int), List<int>> cases = new Dictionary<(int, int), List<int>>();
        public Sol(float[] pos, IEnumerable<int[]> prims, Axe axe, bool[] utile)
        {
            p = pos;
            foreach (var idx in prims)
                for (int t = 0; t < idx.Length; t += 3)
                {
                    int a = idx[t], b = idx[t + 1], c = idx[t + 2];
                    if (!utile[a] && !utile[b] && !utile[c]) continue;
                    int k = tri.Count; tri.Add(a); tri.Add(b); tri.Add(c);
                    double x0 = Math.Min(p[3 * a], Math.Min(p[3 * b], p[3 * c])), x1 = Math.Max(p[3 * a], Math.Max(p[3 * b], p[3 * c])), z0 = Math.Min(p[3 * a + 2], Math.Min(p[3 * b + 2], p[3 * c + 2])), z1 = Math.Max(p[3 * a + 2], Math.Max(p[3 * b + 2], p[3 * c + 2]));
                    if (x1 - x0 > 60 || z1 - z0 > 60) continue;
                    for (int i = (int)Math.Floor(x0 / 2); i <= (int)Math.Floor(x1 / 2); i++) for (int j = (int)Math.Floor(z0 / 2); j <= (int)Math.Floor(z1 / 2); j++)
                    { if (!cases.TryGetValue((i, j), out var q)) cases[(i, j)] = q = new List<int>(); q.Add(k); }
                }
        }
        public double Haut(double x, double z, double pres)
        {
            double mieux = double.NaN;
            if (!cases.TryGetValue(((int)Math.Floor(x / 2), (int)Math.Floor(z / 2)), out var q)) return mieux;
            foreach (int k in q)
            {
                int a = 3 * tri[k], b = 3 * tri[k + 1], c = 3 * tri[k + 2];
                double d = (double)(p[b + 2] - p[c + 2]) * (p[a] - p[c]) + (double)(p[c] - p[b]) * (p[a + 2] - p[c + 2]);
                if (Math.Abs(d) < 1e-9) continue;
                double u = ((p[b + 2] - p[c + 2]) * (x - p[c]) + (p[c] - p[b]) * (z - p[c + 2])) / d, v = ((p[c + 2] - p[a + 2]) * (x - p[c]) + (p[a] - p[c]) * (z - p[c + 2])) / d;
                if (u < -1e-4 || v < -1e-4 || u + v > 1 + 1e-4) continue;
                double y = u * p[a + 1] + v * p[b + 1] + (1 - u - v) * p[c + 1];
                if (double.IsNaN(mieux) || Math.Abs(y - pres) < Math.Abs(mieux - pres)) mieux = y;
            }
            return mieux;
        }
    }

    // une portion [a, b] (en points de la route) ; sigma 0 : une courbe tendue d'un bout à l'autre, sinon un lissage
    static Carte Lisser(Axe axe, Sol sol, double[] demiG, double[] demiD, double a, double b, double sigma, double plein, double fin, double plafond)
    {
        int n = axe.L.Length, bord = (int)Math.Ceiling(8 / axe.Pas), marge = bord + (int)Math.Ceiling(Math.Max(8, 3 * sigma) / axe.Pas);
        int de = Math.Max(0, (int)Math.Floor(a) - bord), vers = Math.Min(n - 1, (int)Math.Ceiling(b) + bord);
        double g = demiG.Max() + fin, d = demiD.Max() + fin;
        int jg = (int)Math.Ceiling(g / PasLat), jd = (int)Math.Ceiling(d / PasLat);
        var c = new Carte { De = de, NM = vers - de + 1, NL = jg + jd + 1, Lat0 = -jg * PasLat };
        c.E = new float[c.NM * c.NL];
        int m0 = Math.Max(0, de - marge), m1 = Math.Min(n - 1, vers + marge), nm = m1 - m0 + 1;
        var h = new double[nm]; var s = new double[nm];
        for (int j = 0; j < c.NL; j++)
        {
            double lat = c.Lat0 + j * PasLat; int trous = 0;
            for (int i = 0; i < nm; i++)
            {
                int k = m0 + i; double y = axe.L[k][1];
                double la = Math.Clamp(lat, -Math.Max(0, demiG[k] - 0.4), Math.Max(0, demiD[k] - 0.4));   // la chaussée seulement : une falaise ou un vide à côté ne doit pas la tirer ; le bas-côté suit le bord
                h[i] = sol.Haut(axe.L[k][0] - axe.Tz[k] * la, axe.L[k][2] + axe.Tx[k] * la, y) - y;   // par rapport à l'axe
                if (double.IsNaN(h[i])) trous++;
            }
            if (trous > nm / 3) continue;
            int avant = -1;
            for (int i = 0; i <= nm; i++)
                if (i == nm || !double.IsNaN(h[i]))
                {
                    for (int k = avant + 1; k < i; k++) h[k] = avant < 0 ? h[i] : i == nm ? h[avant] : h[avant] + (h[i] - h[avant]) * (k - avant) / (i - avant);
                    avant = i;
                }
            for (int i = 0; i < nm; i++) h[i] += axe.L[m0 + i][1];
            if (sigma > 0)
            {
                int w = (int)Math.Ceiling(3 * sigma / axe.Pas); var noyau = Enumerable.Range(-w, 2 * w + 1).Select(q => Math.Exp(-0.5 * Carre(q * axe.Pas / sigma))).ToArray();
                // aux bouts : la pente continue, elle ne s'aplatit pas
                double Lire(int i) => i < 0 ? 2 * h[0] - h[Math.Min(nm - 1, -i)] : i >= nm ? 2 * h[nm - 1] - h[Math.Max(0, 2 * nm - 2 - i)] : h[i];
                for (int i = 0; i < nm; i++) { double t = 0, u = 0; for (int q = -w; q <= w; q++) { t += noyau[q + w] * Lire(i + q); u += noyau[q + w]; } s[i] = t / u; }
            }
            else
            {   // hauteur et pente de chaque côté, prises sur 6 m hors de la portion
                int ia = Math.Max(0, (int)Math.Round(a) - m0), ib = Math.Min(nm - 1, (int)Math.Round(b) - m0), w = Math.Max(2, (int)Math.Round(6 / axe.Pas));
                (double Y, double P) Droite(int x0, int x1, int en)
                {
                    x0 = Math.Max(0, x0); x1 = Math.Min(nm - 1, x1); if (x1 - x0 < 2) return (h[en], 0);
                    double mx = 0, my = 0, xx = 0, xy = 0; int q = x1 - x0 + 1;
                    for (int i = x0; i <= x1; i++) { mx += i; my += h[i]; } mx /= q; my /= q;
                    for (int i = x0; i <= x1; i++) { xx += Carre(i - mx); xy += (i - mx) * (h[i] - my); }
                    return (my + xy / xx * (en - mx), xy / xx);
                }
                var A = Droite(ia - w, ia, ia); var B = Droite(ib, ib + w, ib); double lon = Math.Max(1, ib - ia);
                double corde = (B.Y - A.Y) / lon, borne = 0.12 * axe.Pas;   // une pente prise sur le pied de la bosse ne la refait pas
                double pa = corde + Math.Clamp(A.P - corde, -borne, borne), pb = corde + Math.Clamp(B.P - corde, -borne, borne);
                for (int i = 0; i < nm; i++)
                {
                    if (i <= ia) { s[i] = A.Y + pa * (i - ia); continue; }
                    if (i >= ib) { s[i] = B.Y + pb * (i - ib); continue; }
                    double u = (i - ia) / lon, u2 = u * u, u3 = u2 * u;
                    s[i] = (2 * u3 - 3 * u2 + 1) * A.Y + (u3 - 2 * u2 + u) * lon * pa + (-2 * u3 + 3 * u2) * B.Y + (u3 - u2) * lon * pb;
                }
            }
            for (int i = de; i <= vers; i++)
            {
                double hors = lat < 0 ? -lat - demiG[i] : lat - demiD[i], cote = hors <= plein ? 1 : 1 - Doux((hors - plein) / (fin - plein));
                double bout = Math.Min(de == 0 && a <= 0 ? 1 : Doux((i - (a - bord)) / bord), vers == n - 1 && b >= n - 1 ? 1 : Doux((b + bord - i) / bord));
                c.E[(i - de) * c.NL + j] = (float)(Math.Clamp(s[i - m0] - h[i - m0], -plafond, plafond) * cote * bout);
            }
        }
        return c;
    }

    // les morceaux posés bout à bout : leur longueur ; 0 pour le reste, qui est seulement monté ou descendu
    static readonly (string, double)[] Morceaux = { ("guardrail", 4), ("wall", 2), ("parapet", 2), ("wire_fence", 2), ("wooden_fence", 3), ("crowd_barrier_line", 2), ("barbed_net", 4) };
    static double Longueur(string id)
    {
        if (id.Contains("_post_") || id.StartsWith("rockface")) return 0;
        foreach (var (k, l) in Morceaux) if (id.StartsWith(k + "_left_") || id.StartsWith(k + "_right_")) return l;
        return 0;
    }
    // les hauteurs d'un stage.json : les tableaux de points et la position des objets, réécrites au fil
    static byte[] Hauteurs(byte[] b, double bas, double sommet, Func<double, double, double, double> ecart)
    {
        var lit = new System.Text.Json.Utf8JsonReader(b);
        var sortie = new MemoryStream(b.Length + 4096); int fait = 0;
        var noms = new string[64]; string nom = null; double piece = 0; double[] ici = null;
        while (lit.Read())
        {
            int d = lit.CurrentDepth;
            if (lit.TokenType == System.Text.Json.JsonTokenType.PropertyName) { nom = d < 8 ? lit.GetString() : null; if (d < 64) noms[d] = nom; continue; }
            if (lit.TokenType == System.Text.Json.JsonTokenType.String && d == 4 && nom == "id") { piece = Longueur(lit.GetString()); continue; }
            if (lit.TokenType != System.Text.Json.JsonTokenType.StartArray) continue;
            string haut = d > 1 ? noms[1] : null;
            bool point = d == 2 && (haut == "centreline" || haut == "road_line")
                || d == 3 && (haut == "gates" && (noms[3] == "crossing" || noms[3] == "left" || noms[3] == "right") || haut == "timing" && noms[3] == "position")
                || d == 5 && (haut == "objects" || haut == "drive_objects") && noms[2] == "instances" && noms[4] == "transform" && noms[5] == "position";
            if (d == 5 && piece > 0 && noms[4] == "transform" && noms[5] == "rotation")
            {   // un morceau de glissière, de mur ou de clôture suit la nouvelle pente jusqu'à son autre bout
                int q0 = (int)lit.TokenStartIndex; var q = new double[4]; bool bon = true;
                for (int i = 0; i < 4; i++) { if (!lit.Read() || lit.TokenType != System.Text.Json.JsonTokenType.Number) { bon = false; break; } q[i] = lit.GetDouble(); }
                if (!bon || !lit.Read()) continue;
                // l'axe x du morceau, en long
                double ax = 1 - 2 * (q[1] * q[1] + q[2] * q[2]), ay = 2 * (q[0] * q[1] + q[2] * q[3]), az = 2 * (q[0] * q[2] - q[1] * q[3]), plat = Math.Sqrt(ax * ax + az * az);
                if (plat < 0.3) continue;
                double lon = piece * plat, de0 = ecart(ici[0], ici[1], ici[2]), de1 = ecart(ici[0] + ax * piece, ici[1] + ay * piece, ici[2] + az * piece);
                double tourne = Math.Atan2(ay * piece + de1 - de0, lon) - Math.Atan2(ay, plat);
                if (Math.Abs(tourne) < 1e-4) continue;
                // autour de l'horizontale en travers du morceau
                double sn = Math.Sin(tourne / 2), cs = Math.Cos(tourne / 2), ux = -az / plat * sn, uz = ax / plat * sn;
                var n = new[] { cs * q[0] + ux * q[3] - uz * q[1], cs * q[1] + uz * q[0] - ux * q[2], cs * q[2] + uz * q[3] + ux * q[1], cs * q[3] - ux * q[0] - uz * q[2] };
                sortie.Write(b, fait, q0 - fait);
                var tr = Encoding.ASCII.GetBytes("[" + string.Join(", ", n.Select(v => Math.Round(v, 8).ToString("0.0#######", System.Globalization.CultureInfo.InvariantCulture))) + "]");
                sortie.Write(tr, 0, tr.Length); fait = (int)lit.BytesConsumed;
                continue;
            }
            string borne = d == 3 && haut == "collision" && noms[2] == "bounds" ? noms[3] : null;
            if (!point && borne != "min" && borne != "max") continue;
            if (!lit.Read() || lit.TokenType != System.Text.Json.JsonTokenType.Number) continue; double x = lit.GetDouble();
            if (!lit.Read() || lit.TokenType != System.Text.Json.JsonTokenType.Number) continue; double y = lit.GetDouble(); int de = (int)lit.TokenStartIndex, vers = (int)lit.BytesConsumed;
            if (!lit.Read() || lit.TokenType != System.Text.Json.JsonTokenType.Number) continue; double z = lit.GetDouble();
            if (d == 5) ici = new[] { x, y, z };
            double e = borne == "min" ? bas - y : borne == "max" ? sommet - y : ecart(x, y, z);
            if (Math.Abs(e) < 5e-4) continue;
            sortie.Write(b, fait, de - fait);
            var t = Encoding.ASCII.GetBytes(Math.Round(y + e, 4).ToString("0.0###", System.Globalization.CultureInfo.InvariantCulture));
            sortie.Write(t, 0, t.Length); fait = vers;
        }
        sortie.Write(b, fait, b.Length - fait);
        return sortie.ToArray();
    }

    class Maille { public byte[] O; public int Debut, Lj; public JsonNode Tete; public int Acc, Depart, N; public float[] P; }
    static Maille Charger(string glb)
    {
        var m = new Maille { O = File.ReadAllBytes(glb) };
        m.Lj = BitConverter.ToInt32(m.O, 12); m.Debut = 20 + m.Lj + 8; m.Tete = JsonNode.Parse(Encoding.UTF8.GetString(m.O, 20, m.Lj));
        var prims = m.Tete["meshes"][0]["primitives"].AsArray();
        m.Acc = I(prims[0]["attributes"]["POSITION"]);
        if (prims.Any(p => I(p["attributes"]["POSITION"]) != m.Acc)) throw new Exception(Path.GetFileName(glb) + " n'a pas la forme attendue");
        var a = m.Tete["accessors"][m.Acc]; var v = m.Tete["bufferViews"][I(a["bufferView"])];
        if (v["byteStride"] != null && I(v["byteStride"]) != 12) throw new Exception(Path.GetFileName(glb) + " n'a pas la forme attendue");
        m.N = I(a["count"]); m.Depart = m.Debut + (v["byteOffset"] == null ? 0 : I(v["byteOffset"])) + (a["byteOffset"] == null ? 0 : I(a["byteOffset"]));
        m.P = new float[3 * m.N]; Buffer.BlockCopy(m.O, m.Depart, m.P, 0, 12 * m.N);
        return m;
    }
    static void Deplacer(Maille m, Axe axe, List<Carte> cartes, double signe)
    {
        var y = new float[m.N];
        System.Threading.Tasks.Parallel.For(0, m.N, i => { y[i] = (float)(m.P[3 * i + 1] + signe * Ecart(axe, cartes, m.P[3 * i], m.P[3 * i + 1], m.P[3 * i + 2])); });
        for (int i = 0; i < m.N; i++) m.P[3 * i + 1] = y[i];
    }
    static byte[] Rendre(Maille m)
    {
        Buffer.BlockCopy(m.P, 0, m.O, m.Depart, 12 * m.N);
        double bas = double.MaxValue, haut = double.MinValue;
        for (int i = 0; i < m.N; i++) { bas = Math.Min(bas, m.P[3 * i + 1]); haut = Math.Max(haut, m.P[3 * i + 1]); }
        var a = m.Tete["accessors"][m.Acc]; if (a["min"] != null) { a["min"][1] = bas; a["max"][1] = haut; }
        var j = Encoding.UTF8.GetBytes(m.Tete.ToJsonString()); int plein = (j.Length + 3) / 4 * 4, reste = m.O.Length - (20 + m.Lj);
        var o = new MemoryStream(20 + plein + reste);
        using (var w = new BinaryWriter(o, Encoding.UTF8, true))
        {
            w.Write(0x46546C67u); w.Write(2u); w.Write((uint)(20 + plein + reste)); w.Write((uint)plein); w.Write(0x4E4F534Au); w.Write(j);
            for (int i = j.Length; i < plein; i++) w.Write((byte)0x20);
            w.Write(m.O, 20 + m.Lj, reste);
        }
        return o.ToArray();
    }
    static Axe LireAxe(JsonNode stage) { var l = stage["road_line"].AsArray().Select(P).ToArray(); return new Axe(l, D(stage["total_distance_m"]) / (l.Length - 1)); }
    static List<string> Stages(string dir)
    {
        var f = new List<string> { Path.Combine(dir, "stage.json") }; string v = Path.Combine(dir, "variants");
        if (Directory.Exists(v)) f.AddRange(Directory.GetFiles(v, "stage.json", SearchOption.AllDirectories));
        return f;
    }
    // tout est prêt à côté avant de remplacer ; coupé pendant le remplacement, ces fichiers ne sont plus sûrs
    static void Remplacer(string dir, Maille m, Axe axe, List<Carte> cartes, double signe, string garder)
    {
        string marque = Path.Combine(dir, "aplanir.json"), glb = Path.Combine(dir, "collision.glb");
        var fichiers = Stages(dir);
        double bas = double.MaxValue, sommet = double.MinValue;
        for (int i = 0; i < m.N; i++) { bas = Math.Min(bas, m.P[3 * i + 1]); sommet = Math.Max(sommet, m.P[3 * i + 1]); }
        foreach (var f in fichiers) File.WriteAllBytes(f + ".tmp", Hauteurs(File.ReadAllBytes(f), bas, sommet, (x, y, z) => signe * Ecart(axe, cartes, x, y, z)));
        File.WriteAllBytes(glb + ".tmp", Rendre(m));
        File.WriteAllText(marque, "{\"etat\": \"en cours\"}");
        foreach (var f in fichiers.Append(glb)) File.Move(f + ".tmp", f, true);
        if (garder == null) { File.Delete(marque); return; }
        var o = new JsonObject { ["etat"] = "fait", ["choix"] = garder, ["cartes"] = new JsonArray(cartes.Select(c => { var t = new byte[4 * c.E.Length]; Buffer.BlockCopy(c.E, 0, t, 0, t.Length); return (JsonNode)new JsonObject { ["de"] = c.De, ["nm"] = c.NM, ["nl"] = c.NL, ["lat0"] = c.Lat0, ["e"] = Convert.ToBase64String(t) }; }).ToArray()) };
        File.WriteAllText(marque, o.ToJsonString());
    }

    // relancé sans regénérer : le sol d'abord comme l'appli l'a fait
    static (string Choix, List<Carte> Cartes) avant;   // ce que Deplanir vient d'enlever
    public static string[] Deplanir(string dir)
    {
        string marque = Path.Combine(dir, "aplanir.json");
        if (!File.Exists(marque)) return new string[0];
        var o = JsonNode.Parse(File.ReadAllText(marque));
        if ((string)o["etat"] == "en cours") throw new Exception("aplanir : interrompu en cours d'écriture. En mode avancé, cochez Refaire toutes les étapes dans 6 · Générer, puis recommencez");
        var cartes = o["cartes"].AsArray().Select(c => { var t = Convert.FromBase64String((string)c["e"]); var e = new float[t.Length / 4]; Buffer.BlockCopy(t, 0, e, 0, t.Length); return new Carte { De = I(c["de"]), NM = I(c["nm"]), NL = I(c["nl"]), Lat0 = D(c["lat0"]), E = e }; }).ToList();
        var axe = LireAxe(JsonNode.Parse(File.ReadAllBytes(Path.Combine(dir, "stage.json"))));
        var m = Charger(Path.Combine(dir, "collision.glb"));
        avant = ((string)o["choix"], cartes);
        Deplacer(m, axe, cartes, -1);
        Remplacer(dir, m, axe, cartes, -1, null);
        return new string[0];
    }

    public static string[] Aplanir(string dir)
    {
        var choix = Version(dir, NomAplanir);
        if (choix == null) return new string[0];
        var stage = JsonNode.Parse(File.ReadAllBytes(Path.Combine(dir, "stage.json")));
        var axe = LireAxe(stage); int n = axe.L.Length;
        string cle = choix.ToJsonString();
        // les mêmes portions : les mêmes cartes. Et avec des dos d'âne déjà posés, en mesurer d'autres les effacerait
        bool bosses = File.Exists(Path.Combine(dir, "bosses.json"));
        if (avant.Cartes != null && (avant.Choix == cle || bosses))
        {
            var m = Charger(Path.Combine(dir, "collision.glb"));
            Deplacer(m, axe, avant.Cartes, 1);
            Remplacer(dir, m, axe, avant.Cartes, 1, avant.Choix);
            return new[] { avant.Choix == cle ? "aplanir : comme avant" : "aplanir : changement pas encore pris, regénérez la spéciale" };
        }
        if (bosses) return new[] { "aplanir : pas encore pris, regénérez la spéciale" };
        double lon0 = D(stage["coordinates"]["start_geo"]["lon"]), lat0 = D(stage["coordinates"]["start_geo"]["lat"]);
        var depart = P(stage["timing"].AsArray().First(t => (string)t["type"] == "start")["position"]);
        int force = 0; var reperes = new List<double[]>(); var bouts = new List<(double[] A, double[] B)>(); double[] ouvert = null;
        foreach (var e in choix)
        {
            string lien = (string)e["link_next"];
            if (e["delete"] != null && e["delete"].GetValue<bool>()) reperes.Add(Metres(P(e["at"]), lon0, lat0));
            else if (lien == "into") ouvert = Metres(P(e["at"]), lon0, lat0);
            else if (lien == "none" && ouvert != null) { bouts.Add((ouvert, Metres(P(e["at"]), lon0, lat0))); ouvert = null; }
            else force = (int)Math.Round(P(e["at"])[0]);
        }
        // les demi-largeurs de la route, d'après les portes
        var portes = stage["gates"].AsArray(); var gd = portes.Select(g => D(g["distance"])).ToArray();
        double Plan(JsonNode g, string c) { double[] a = P(g["crossing"]), b = P(g[c]); return Math.Sqrt(Carre(a[0] - b[0]) + Carre(a[2] - b[2])); }
        var gl = portes.Select(g => Plan(g, "left")).ToArray(); var gr = portes.Select(g => Plan(g, "right")).ToArray();
        double[] hl = new double[n], hr = new double[n];
        for (int i = 0, k = 1; i < n; i++)
        {
            double m = i * axe.Pas; while (k < gd.Length - 1 && gd[k] < m) k++;
            double u = Math.Clamp((m - gd[k - 1]) / Math.Max(1e-6, gd[k] - gd[k - 1]), 0, 1);
            hl[i] = gl[k - 1] + u * (gl[k] - gl[k - 1]); hr[i] = gr[k - 1] + u * (gr[k] - gr[k - 1]);
        }
        var maille = Charger(Path.Combine(dir, "collision.glb"));
        var utile = new bool[maille.N];
        System.Threading.Tasks.Parallel.For(0, maille.N, i => { utile[i] = axe.Ou(maille.P[3 * i], maille.P[3 * i + 1], maille.P[3 * i + 2], out _, out double lat, out _) && Math.Abs(lat) < 24; });
        var indices = maille.Tete["meshes"][0]["primitives"].AsArray().Select(p =>
        {
            var a = maille.Tete["accessors"][I(p["indices"])]; var v = maille.Tete["bufferViews"][I(a["bufferView"])]; var t = new int[I(a["count"])];
            if (I(a["componentType"]) != 5125) throw new Exception("aplanir : collision.glb n'a pas la forme attendue");
            Buffer.BlockCopy(maille.O, maille.Debut + (v["byteOffset"] == null ? 0 : I(v["byteOffset"])) + (a["byteOffset"] == null ? 0 : I(a["byteOffset"])), t, 0, 4 * t.Length); return t;
        }).ToList();
        var cartes = new List<Carte>(); var dit = new List<string>();
        var ligne0 = axe.L.Select(q => q[1]).ToArray();
        void Faire(double a, double b, double sigma, double plein, double fin, double plafond, string nom)
        {
            var c = Lisser(axe, new Sol(maille.P, indices, axe, utile), hl, hr, a, b, sigma, plein, fin, plafond);
            var une = new List<Carte> { c };
            Deplacer(maille, axe, une, 1);
            double plus = 0;
            for (int i = 0; i < n; i++) { double e = Ecart(axe, une, axe.L[i][0], axe.L[i][1], axe.L[i][2]); plus = Math.Max(plus, Math.Abs(e)); axe.L[i][1] += e; }
            cartes.Add(c); dit.Add($"aplanir : {nom}, jusqu'à {plus * 100:0} cm");
        }
        if (force > 0) Faire(0, n - 1, force == 1 ? 7 : 16, 1, 6, 1, force == 1 ? "toute la route, un peu" : "toute la route, beaucoup");
        if (bouts.Count > 0)
        {
            foreach (var b in bouts) { reperes.Add(b.A); reperes.Add(b.B); }
            var (g0, e0, _) = Caler(axe.L, reperes, depart, axe.Pas);
            foreach (var (A, B) in bouts)
            {
                double[] p = Poser(A, depart[0], depart[2], g0 * Math.PI / 180, e0), q = Poser(B, depart[0], depart[2], g0 * Math.PI / 180, e0);
                double x = Proche(axe.L, p[0], p[1], out _), y = Proche(axe.L, q[0], q[1], out _), a = Math.Min(x, y), b = Math.Max(x, y);
                Faire(a, b, (b - a) * axe.Pas <= 80 ? 0 : 18, 6, 12, 2, $"de {a * axe.Pas:0} à {b * axe.Pas:0} m");
            }
        }
        // les hauteurs de départ de la route : les mêmes cartes s'y ajoutent, d'un coup
        for (int i = 0; i < n; i++) axe.L[i][1] = ligne0[i];
        Remplacer(dir, maille, axe, cartes, 1, cle);
        return dit.ToArray();
    }

    // ---- l'horizon : une grille large (16 à 128 m), que le builder cache là où le sol la couvre en entier. Au moindre trou dans le
    // sol à côté de la route, un de ses triangles reste, passe à travers la chaussée, et le builder refuse tout le mod. Ceux
    // qui passent sous la route, ou au-dessus, descendent donc nettement sous elle ; on ne les y voit pas.
    const double SousRoute = 2.5;   // m ; le builder regarde de 1 m sous la route à 6 m au-dessus
    public static string[] Horizon(string dir)
    {
        string glb = Path.Combine(dir, "render", "vista.glb");
        if (!File.Exists(glb)) return new string[0];
        var m = Charger(glb);
        var l = JsonNode.Parse(File.ReadAllBytes(Path.Combine(dir, "stage.json")))["road_line"].AsArray().Select(P).ToArray();
        const double C = 64;
        (int, int) Case(double x, double z) => ((int)Math.Floor(x / C), (int)Math.Floor(z / C));
        var utile = new HashSet<(int, int)>();
        foreach (var q in l) { var (a, b) = Case(q[0], q[2]); for (int i = -1; i <= 1; i++) for (int j = -1; j <= 1; j++) utile.Add((a + i, b + j)); }
        var cases = new Dictionary<(int, int), List<(int A, int B, int C)>>();
        foreach (var p in m.Tete["meshes"][0]["primitives"].AsArray())
        {
            var acc = m.Tete["accessors"][I(p["indices"])]; var v = m.Tete["bufferViews"][I(acc["bufferView"])]; var t = new int[I(acc["count"])];
            if (I(acc["componentType"]) != 5125) throw new Exception("horizon : vista.glb n'a pas la forme attendue");
            Buffer.BlockCopy(m.O, m.Debut + (v["byteOffset"] == null ? 0 : I(v["byteOffset"])) + (acc["byteOffset"] == null ? 0 : I(acc["byteOffset"])), t, 0, 4 * t.Length);
            for (int k = 0; k + 2 < t.Length; k += 3)
            {
                int a = t[k], b = t[k + 1], c = t[k + 2];
                var (x0, z0) = Case(Math.Min(m.P[3 * a], Math.Min(m.P[3 * b], m.P[3 * c])), Math.Min(m.P[3 * a + 2], Math.Min(m.P[3 * b + 2], m.P[3 * c + 2])));
                var (x1, z1) = Case(Math.Max(m.P[3 * a], Math.Max(m.P[3 * b], m.P[3 * c])), Math.Max(m.P[3 * a + 2], Math.Max(m.P[3 * b + 2], m.P[3 * c + 2])));
                for (int i = x0; i <= x1; i++) for (int j = z0; j <= z1; j++)
                    if (utile.Contains((i, j))) { if (!cases.TryGetValue((i, j), out var q)) cases[(i, j)] = q = new List<(int, int, int)>(); q.Add((a, b, c)); }
            }
        }
        var baisse = new Dictionary<int, double>(); int n = l.Length;
        for (int i = 0; i < n; i++)
        {
            double[] u = l[Math.Max(0, i - 1)], w = l[Math.Min(n - 1, i + 1)];
            double lon = Math.Max(1e-6, Math.Sqrt(Carre(w[0] - u[0]) + Carre(w[2] - u[2]))), tx = (w[0] - u[0]) / lon, tz = (w[2] - u[2]) / lon;
            double large = (l[i].Length > 3 ? l[i][3] : 6) + 2;   // toute la largeur de chaque côté : la ligne n'est pas toujours au milieu
            for (double o = -large; o <= large + 0.01; o += 0.5)
            {
                double x = l[i][0] - tz * o, z = l[i][2] + tx * o;
                if (!cases.TryGetValue(Case(x, z), out var q)) continue;
                foreach (var (a, b, c) in q)
                {
                    double ax = m.P[3 * a], az = m.P[3 * a + 2], bx = m.P[3 * b], bz = m.P[3 * b + 2], cx = m.P[3 * c], cz = m.P[3 * c + 2];
                    double d = (bz - cz) * (ax - cx) + (cx - bx) * (az - cz); if (Math.Abs(d) < 1e-9) continue;
                    double e = ((bz - cz) * (x - cx) + (cx - bx) * (z - cz)) / d, f = ((cz - az) * (x - cx) + (ax - cx) * (z - cz)) / d;
                    if (e < -1e-6 || f < -1e-6 || e + f > 1 + 1e-6) continue;
                    double trop = e * m.P[3 * a + 1] + f * m.P[3 * b + 1] + (1 - e - f) * m.P[3 * c + 1] - (l[i][1] - SousRoute);
                    if (trop <= 0.01) continue;
                    foreach (int k in new[] { a, b, c }) baisse[k] = Math.Max(trop, baisse.TryGetValue(k, out double deja) ? deja : 0);
                }
            }
        }
        if (baisse.Count == 0) return new string[0];
        foreach (var (k, h) in baisse) m.P[3 * k + 1] = (float)(m.P[3 * k + 1] - h);
        File.WriteAllBytes(glb + ".tmp", Rendre(m)); File.Move(glb + ".tmp", glb, true);
        return new[] { $"horizon : abaissé sous la route ({baisse.Count} points)" };
    }

    // ---- moins d'arbres : une partie de ceux trouvés sur le terrain s'en va de stage.json ; ceux plantés à la main restent.
    // Le fichier peut avoir des centaines de milliers d'objets (l'herbe) : il est lu au fil, sans le charger en arbre.
    const string NomArbres = "Arbres (mode simple)";
    public static string[] Arbres(string dir)
    {
        string json = Path.Combine(dir, "stage.json"), marque = Path.Combine(dir, "arbres.json");
        var choix = Version(dir, NomArbres);
        double part = choix == null ? 1 : P(choix[0]["at"])[0];
        if (part >= 1 && !File.Exists(marque)) return new string[0];
        var b = File.ReadAllBytes(json);
        var morceaux = new List<(int A, int B, bool Arbre, double X, double Z)>();
        int ouvre = -1, ferme = -1;
        var lit = new System.Text.Json.Utf8JsonReader(b);
        string p1 = null, p2 = null;
        while (ouvre < 0 && lit.Read())
        {
            if (lit.TokenType == System.Text.Json.JsonTokenType.PropertyName) { if (lit.CurrentDepth == 1) { p1 = lit.GetString(); p2 = null; } else if (lit.CurrentDepth == 2) p2 = lit.GetString(); }
            else if (lit.TokenType == System.Text.Json.JsonTokenType.StartArray && lit.CurrentDepth == 2 && p1 == "objects" && p2 == "instances") ouvre = (int)lit.TokenStartIndex;
        }
        if (ouvre < 0) return new string[0];
        while (lit.Read() && lit.TokenType != System.Text.Json.JsonTokenType.EndArray)
        {
            int a = (int)lit.TokenStartIndex, d = lit.CurrentDepth; string id = null; double x = 0, z = 0;
            while (lit.Read() && !(lit.TokenType == System.Text.Json.JsonTokenType.EndObject && lit.CurrentDepth == d))
                if (lit.TokenType == System.Text.Json.JsonTokenType.PropertyName)
                {
                    if (lit.CurrentDepth == d + 1 && lit.ValueTextEquals("id")) { lit.Read(); id = lit.GetString(); }
                    else if (lit.CurrentDepth == d + 2 && lit.ValueTextEquals("position")) { lit.Read(); lit.Read(); x = lit.GetDouble(); lit.Read(); lit.Read(); z = lit.GetDouble(); }
                }
            morceaux.Add((a, (int)lit.BytesConsumed, id != null && (id.StartsWith("tree_") || id.StartsWith("far_tree_")), x, z));
        }
        ferme = (int)lit.TokenStartIndex;
        // déjà passé sur cette génération : les arbres retirés reviennent d'abord, parmi les autres
        var retires = new List<(string T, double X, double Z)>();
        if (File.Exists(marque))
            foreach (var o in JsonNode.Parse(File.ReadAllText(marque)).AsArray()) { var q = P(o["transform"]["position"]); retires.Add((o.ToJsonString(), q[0], q[2])); }

        var miens = new List<double[]>();
        if (part < 1)
        {   // les arbres plantés à la main, de lon, lat aux mètres du fichier
            string sd = Path.GetDirectoryName(Path.GetDirectoryName(dir.TrimEnd('/', '\\'))), toml = Path.Combine(sd, Path.GetFileName(sd) + ".toml");
            var t = File.Exists(toml) ? System.Text.RegularExpressions.Regex.Match(File.ReadAllText(toml), @"(?ms)^\[planting\](.*?)(^\[|\z)").Groups[1].Value : "";
            var plantes = System.Text.RegularExpressions.Regex.Matches(t, @"at = \[(-?[\d.]+), (-?[\d.]+)\]").Select(v => new[] { double.Parse(v.Groups[1].Value, System.Globalization.CultureInfo.InvariantCulture), double.Parse(v.Groups[2].Value, System.Globalization.CultureInfo.InvariantCulture) }).ToList();
            if (plantes.Count > 0)
            {
                var stage = JsonNode.Parse(b);
                var l = stage["road_line"].AsArray().Select(P).ToArray();
                double lon0 = D(stage["coordinates"]["start_geo"]["lon"]), lat0 = D(stage["coordinates"]["start_geo"]["lat"]);
                var depart = P(stage["timing"].AsArray().First(v => (string)v["type"] == "start")["position"]);
                var reperes = choix.Where(e => e["delete"] != null && e["delete"].GetValue<bool>()).Select(e => Metres(P(e["at"]), lon0, lat0)).ToList();
                var (g0, e0, _) = Caler(l, reperes, depart, D(stage["total_distance_m"]) / (l.Length - 1));
                miens = plantes.Select(q => Poser(Metres(q, lon0, lat0), depart[0], depart[2], g0 * Math.PI / 180, e0)).ToList();
            }
        }
        var cases = new Dictionary<(int, int), List<double[]>>();
        foreach (var q in miens)
        {
            var c = ((int)Math.Floor(q[0] / 4), (int)Math.Floor(q[1] / 4));
            if (!cases.TryGetValue(c, out var u)) cases[c] = u = new List<double[]>();
            u.Add(q);
        }
        bool Mien(double x, double z)
        {
            int cx = (int)Math.Floor(x / 4), cz = (int)Math.Floor(z / 4);
            for (int i = -1; i <= 1; i++) for (int k = -1; k <= 1; k++)
                if (cases.TryGetValue((cx + i, cz + k), out var u) && u.Any(q => Carre(q[0] - x) + Carre(q[1] - z) < 6.25)) return true;
            return false;
        }
        bool Reste(double x, double z)
        {   // toujours les mêmes, d'une installation à l'autre
            double h = Math.Abs(Math.Sin(x * 12.9898 + z * 78.233) * 43758.5453); h -= Math.Floor(h);
            return h < part || Mien(x, z);
        }
        var dehors = new List<string>(); int total = 0; bool premier = true;
        using (var w = new FileStream(json + ".tmp", FileMode.Create))
        {
            w.Write(b, 0, ouvre + 1);
            void Mettre(byte[] o, int a, int n) { if (!premier) w.WriteByte((byte)','); premier = false; w.Write(o, a, n); }
            foreach (var m in morceaux)
            {
                if (m.Arbre) { total++; if (!Reste(m.X, m.Z)) { dehors.Add(Encoding.UTF8.GetString(b, m.A, m.B - m.A)); continue; } }
                Mettre(b, m.A, m.B - m.A);
            }
            foreach (var m in retires)
            {
                total++;
                if (!Reste(m.X, m.Z)) { dehors.Add(m.T); continue; }
                var o = Encoding.UTF8.GetBytes(m.T); Mettre(o, 0, o.Length);
            }
            w.Write(b, ferme, b.Length - ferme);
        }
        File.WriteAllText(marque, "[" + string.Join(",", dehors) + "]");
        File.Move(json + ".tmp", json, true);
        return new[] { $"arbres : {total - dehors.Count} gardés sur {total}" };
    }

    public static string[] Tailles(string dir)
    {
        string json = Path.Combine(dir, "stage.json"), marque = Path.Combine(dir, "tailles.json");
        var choix = Version(dir, NomTailles);
        if (choix == null && !File.Exists(marque)) return new string[0];
        var stage = JsonNode.Parse(File.ReadAllText(json));
        if (stage["objects"]?["instances"] is not JsonArray morceaux) return new string[0];
        // toujours depuis les tailles de l'appli : l'appli refait le dossier à chaque génération
        var origine = File.Exists(marque) ? JsonNode.Parse(File.ReadAllText(marque)).AsObject() : new JsonObject();
        foreach (var o in morceaux)
            if (origine[(string)o["id"]] is JsonObject avant) { o["transform"]["position"] = avant["position"].DeepClone(); o["transform"]["scale"] = avant["scale"]?.DeepClone(); }

        var l = stage["road_line"].AsArray().Select(P).ToArray();
        double pas = D(stage["total_distance_m"]) / (l.Length - 1);
        var geo = stage["coordinates"]["start_geo"];
        double lon0 = D(geo["lon"]), lat0 = D(geo["lat"]);
        var depart = P(stage["timing"].AsArray().First(t => (string)t["type"] == "start")["position"]);
        var reperes = new List<double[]>(); var tailles = new List<(double[] A, double[] B, Taille T)>();
        double[] debut = null, fin = null;
        foreach (var e in choix ?? new JsonArray())
        {   // une taille : début, fin, puis [hauteur, épaisseur] (0 : celle de l'appli)
            var at = P(e["at"]);
            if (e["delete"] != null && e["delete"].GetValue<bool>()) { reperes.Add(Metres(at, lon0, lat0)); continue; }
            string lien = (string)e["link_next"];
            if (lien == "into") debut = Metres(at, lon0, lat0);
            else if (lien == "none") fin = Metres(at, lon0, lat0);
            else if (debut != null && fin != null)
            {
                tailles.Add((debut, fin, new Taille { Genre = int.Parse((string)e["severity"]) - 1, Cote = (string)e["direction"], H = at[0], E = at[1] }));
                reperes.Add(debut); reperes.Add(fin); debut = fin = null;
            }
        }
        var note = new JsonObject();
        if (tailles.Count > 0)
        {
            var (g0, e0, _) = Caler(l, reperes, depart, pas);
            foreach (var (a, b, t) in tailles)
            {
                double[] p = Poser(a, depart[0], depart[2], g0 * Math.PI / 180, e0), q = Poser(b, depart[0], depart[2], g0 * Math.PI / 180, e0);
                double x = Proche(l, p[0], p[1], out _) * pas, y = Proche(l, q[0], q[1], out _) * pas;
                t.A = Math.Min(x, y); t.B = Math.Max(x, y);
            }
            var portes = stage["gates"].AsArray();
            var gd = portes.Select(g => D(g["distance"])).ToArray();
            foreach (var o in morceaux)
            {
                string id = (string)o["id"];
                int genre = Array.FindIndex(Genres, g => id.StartsWith(g.Nom + "_left_") || id.StartsWith(g.Nom + "_right_"));
                if (genre < 0) continue;
                var G = Genres[genre];
                string cote = id.StartsWith(G.Nom + "_left_") ? "left" : "right";
                if (!tailles.Any(v => v.T.Genre == genre && v.T.Cote == cote)) continue;
                var tr = o["transform"];
                var pos = P(tr["position"]); var q = P(tr["rotation"]);
                var ech = tr["scale"] is JsonArray sa ? P(sa) : new double[] { 1, 1, 1 };
                double long2 = ech[0] * (genre == 2 ? 3 : 2) / 2;   // du bout du morceau à son milieu
                double[] ax = Tourner(q, 1, 0, 0), haut = Tourner(q, 0, 1, 0);
                double mx = pos[0] + ax[0] * long2, my = pos[1] + ax[1] * long2, mz = pos[2] + ax[2] * long2;
                int k = 0; double d2 = double.MaxValue;
                for (int i = 0; i < l.Length; i++) { double d = Carre(l[i][0] - mx) + Carre(l[i][2] - mz) + (Math.Abs(l[i][1] - my) > 8 ? 1e4 : 0); if (d < d2) { d2 = d; k = i; } }
                double m = k * pas;
                var t = tailles.Select(v => v.T).LastOrDefault(v => v.Genre == genre && v.Cote == cote && m >= v.A - 1 && m <= v.B + 1);
                if (t == null) continue;
                note[id] = new JsonObject { ["position"] = tr["position"].DeepClone(), ["scale"] = tr["scale"]?.DeepClone() };
                double bas = 0;
                if (t.E > 0 && G.E > 0) { ech[2] = t.E / G.E; bas = Math.Clamp(t.E - G.E, 0, 2); }   // plus épais : plus profond, le sol peut descendre derrière
                if (t.H > 0)
                {
                    if (!G.Mur) ech[1] *= t.H / G.H;
                    else
                    {   // son dessus à cette hauteur au-dessus du bord de la route ; son pied ne bouge pas
                        int j = Array.FindIndex(gd, v => v >= m); if (j < 0) j = gd.Length - 1; if (j == 0) j = 1;
                        double u = Math.Clamp((m - gd[j - 1]) / Math.Max(1e-6, gd[j] - gd[j - 1]), 0, 1);
                        double route = D(portes[j - 1][cote][1]) * (1 - u) + D(portes[j][cote][1]) * u;
                        ech[1] = Math.Max(0.3, ech[1] + (route + t.H - (my + haut[1] * ech[1])) / haut[1]);
                    }
                }
                ech[1] += bas;
                tr["position"] = new JsonArray(pos.Select((v, i) => (JsonNode)Math.Round(v - haut[i] * bas, 3)).ToArray());
                tr["scale"] = new JsonArray(ech.Select(v => (JsonNode)Math.Round(v, 5)).ToArray());
                t.N++;
            }
        }
        File.WriteAllText(json + ".tmp", stage.ToJsonString());
        File.WriteAllText(marque, note.ToJsonString());
        File.Move(json + ".tmp", json, true);
        var noms = new[] { "muret", "mur", "clôture en bois", "grillage" };
        return tailles.Select(v => v.T).Select(t => $"tailles : {noms[t.Genre]} de {t.A:0} à {t.B:0} m, " + (t.H > 0 ? $"{t.H:0.0#} m de haut" : "hauteur de l'appli") + (t.E > 0 ? $", {t.E:0.0#} m d'épaisseur" : "") + $" ({t.N} morceaux)").ToArray();
    }

    class Peint { public double A, B; public int Style; }

    public static string[] Appliquer(string dir)
    {
        string glb = Path.Combine(dir, "collision.glb");
        var choix = Version(dir, Nom);

        JsonNode tete; int lj;
        using (var f = new BinaryReader(File.OpenRead(glb)))
        {
            if (f.ReadUInt32() != 0x46546C67) throw new Exception("collision.glb illisible");
            f.ReadUInt32(); f.ReadUInt32(); lj = f.ReadInt32(); f.ReadUInt32();
            tete = JsonNode.Parse(Encoding.UTF8.GetString(f.ReadBytes(lj)));
        }
        var origine = tete["extras"]?["lignes"];
        var habite = Version(dir, "Bâtiments (mode simple)"); bool tirets = habite != null && habite.Count > 1 && P(habite[1]["at"])[0] >= 10;
        if (choix == null && origine == null && !tirets) return new string[0];
        var octets = File.ReadAllBytes(glb);
        int debut = 20 + lj + 8, bin = BitConverter.ToInt32(octets, 20 + lj);
        var acces = tete["accessors"].AsArray(); var vues = tete["bufferViews"].AsArray(); var maille = tete["meshes"][0];
        if (origine != null)
        {   // déjà passé sur cette génération : on repart des lignes d'origine
            maille["primitives"] = origine["primitives"].DeepClone();
            while (acces.Count > I(origine["accessors"])) acces.RemoveAt(acces.Count - 1);
            while (vues.Count > I(origine["bufferViews"])) vues.RemoveAt(vues.Count - 1);
            bin = I(origine["bin"]);
        }
        else
        {
            var x = tete["extras"] as JsonObject ?? new JsonObject();
            if (tete["extras"] == null) tete["extras"] = x;
            x["lignes"] = new JsonObject { ["primitives"] = maille["primitives"].DeepClone(), ["accessors"] = acces.Count, ["bufferViews"] = vues.Count, ["bin"] = bin };
        }
        var ajouts = new List<byte[]>();
        var dit = new List<string>();
        if (choix == null && !tirets) dit.Add("lignes : plus de portions, retour aux lignes de la génération");
        else Peindre(dir, choix ?? new JsonArray(), choix == null, tirets, octets, debut, bin, tete, maille, acces, vues, ajouts, dit);

        int total = bin + ajouts.Sum(a => a.Length);
        tete["buffers"][0]["byteLength"] = total;
        var j = Encoding.UTF8.GetBytes(tete.ToJsonString());
        int plein = (j.Length + 3) / 4 * 4;
        using (var w = new BinaryWriter(File.Create(glb + ".tmp")))
        {
            w.Write(0x46546C67u); w.Write(2u); w.Write((uint)(20 + plein + 8 + total));
            w.Write((uint)plein); w.Write(0x4E4F534Au); w.Write(j);
            for (int i = j.Length; i < plein; i++) w.Write((byte)0x20);
            w.Write((uint)total); w.Write(0x004E4942u);
            w.Write(octets, debut, bin);
            foreach (var a in ajouts) w.Write(a);
        }
        File.Move(glb + ".tmp", glb, true);
        return dit.ToArray();
    }

    static void Peindre(string dir, JsonArray choix, bool seulBords, bool tirets, byte[] octets, int debut, int bin, JsonNode tete, JsonNode maille, JsonArray acces, JsonArray vues, List<byte[]> ajouts, List<string> dit)
    {
        var stage = JsonNode.Parse(File.ReadAllText(Path.Combine(dir, "stage.json")));
        var prims = maille["primitives"].AsArray();
        string Mat(JsonNode p) => (string)tete["materials"][I(p["material"])]["name"];
        var ligne = prims.FirstOrDefault(p => Mat(p) == "RoadLine");
        if (ligne == null) { dit.Add("lignes : aucune route en asphalte à peindre"); return; }
        var route = prims.FirstOrDefault(p => Mat(p) == "TSD+") ?? throw new Exception("lignes : l'asphalte de la route n'a pas été trouvé");

        // la route, un point par mètre ; ses distances et ses deux demi-largeurs viennent des portes
        var l = stage["road_line"].AsArray().Select(P).ToArray();
        int n = l.Length;
        double pas = D(stage["total_distance_m"]) / (n - 1);
        var portes = stage["gates"].AsArray();
        var gd = portes.Select(g => D(g["distance"])).ToArray();
        double Plan(JsonNode g, string c) { double[] a = P(g["crossing"]), b = P(g[c]); return Math.Sqrt(Carre(a[0] - b[0]) + Carre(a[2] - b[2])); }
        var gl = portes.Select(g => Plan(g, "left")).ToArray(); var gr = portes.Select(g => Plan(g, "right")).ToArray();
        double[] hl = new double[n], hr = new double[n], large = new double[n], tx = new double[n], tz = new double[n];
        for (int i = 0, k = 1; i < n; i++)
        {
            double m = i * pas;
            while (k < gd.Length - 1 && gd[k] < m) k++;
            double u = Math.Clamp((m - gd[k - 1]) / Math.Max(1e-6, gd[k] - gd[k - 1]), 0, 1);
            hl[i] = gl[k - 1] + u * (gl[k] - gl[k - 1]); hr[i] = gr[k - 1] + u * (gr[k] - gr[k - 1]);
            double[] a = l[Math.Max(0, i - 1)], b = l[Math.Min(n - 1, i + 1)];
            double t = Math.Max(1e-9, Math.Sqrt(Carre(b[0] - a[0]) + Carre(b[2] - a[2])));
            tx[i] = (b[0] - a[0]) / t; tz[i] = (b[2] - a[2]) / t;
        }
        int d10 = Math.Max(1, (int)Math.Round(10 / pas)), d30 = Math.Max(1, (int)Math.Round(30 / pas));
        var serre = new bool[n];
        for (int i = 0; i < n; i++)
        {
            large[i] = Enumerable.Range(Math.Max(0, i - d10), Math.Min(n - 1, i + d10) - Math.Max(0, i - d10) + 1).Select(k => l[k][3]).OrderBy(v => v).ElementAt((Math.Min(n - 1, i + d10) - Math.Max(0, i - d10)) / 2);
            int a = Math.Max(0, i - d10 / 2), b = Math.Min(n - 1, i + d10 / 2);
            double tour = Math.Abs(Math.Atan2(tx[a] * tz[b] - tz[a] * tx[b], tx[a] * tx[b] + tz[a] * tz[b]));
            if (tour / Math.Max(1e-6, (b - a) * pas) >= 1 / 150.0)
                for (int k = Math.Max(0, i - d30); k <= Math.Min(n - 1, i + d30); k++) serre[k] = true;
        }

        // les choix : le style partout, des repères sur la route, puis chaque portion (début, fin)
        var geo = stage["coordinates"]["start_geo"];
        double lon0 = D(geo["lon"]), lat0 = D(geo["lat"]);
        var depart = P(stage["timing"].AsArray().First(t => (string)t["type"] == "start")["position"]);
        int partout = 1;
        var reperes = new List<double[]>(); var bouts = new List<(double[] A, double[] B, int S)>(); double[] ouvert = null;
        foreach (var e in choix)
        {
            var m = Metres(P(e["at"]), lon0, lat0);
            string lien = (string)e["link_next"];
            if (e["delete"] != null && e["delete"].GetValue<bool>()) { reperes.Add(m); continue; }
            int s = int.Parse((string)e["severity"]);
            if (lien == "into") ouvert = m;
            else if (lien == "none" && ouvert != null) { bouts.Add((ouvert, m, s)); ouvert = null; }
            else partout = s;
        }
        foreach (var b in bouts) { reperes.Add(b.A); reperes.Add(b.B); }
        double g0 = 0, e0 = 1, mieux = 0;
        if (bouts.Count > 0) (g0, e0, mieux) = Caler(l, reperes, depart, pas);
        var peints = new List<Peint>();
        foreach (var b in bouts)
        {
            double[] a = Poser(b.A, depart[0], depart[2], g0 * Math.PI / 180, e0), z = Poser(b.B, depart[0], depart[2], g0 * Math.PI / 180, e0);
            double x = Proche(l, a[0], a[1], out _) * pas, y = Proche(l, z[0], z[1], out _) * pas;
            peints.Add(new Peint { A = Math.Min(x, y), B = Math.Max(x, y), Style = b.S });
        }

        var cases = new Dictionary<(int, int), List<int>>();
        for (int i = 0; i < n; i++)
        {
            var c = ((int)Math.Floor(l[i][0] / 8), (int)Math.Floor(l[i][2] / 8));
            if (!cases.TryGetValue(c, out var q)) cases[c] = q = new List<int>();
            q.Add(i);
        }
        int Vue(int a, out int nb) { var x = acces[a]; var v = vues[I(x["bufferView"])]; nb = I(x["count"]); return debut + (v["byteOffset"] == null ? 0 : I(v["byteOffset"])) + (x["byteOffset"] == null ? 0 : I(x["byteOffset"])); }
        int pos = Vue(I(ligne["attributes"]["POSITION"]), out _);
        if (I(ligne["attributes"]["POSITION"]) != I(route["attributes"]["POSITION"]) || I(acces[I(ligne["indices"])]["componentType"]) != 5125 || I(acces[I(route["indices"])]["componentType"]) != 5125)
            throw new Exception("lignes : collision.glb n'a pas la forme attendue");
        int oi = Vue(I(ligne["indices"]), out int ni);
        var garde = new List<byte>(ni * 4); var rend = new List<byte>(ni * 4);
        for (int t = 0; t < ni; t += 3)
        {
            double x = 0, y = 0, z = 0;
            for (int k = 0; k < 3; k++) { int o = pos + 12 * (int)BitConverter.ToUInt32(octets, oi + 4 * (t + k)); x += BitConverter.ToSingle(octets, o) / 3; y += BitConverter.ToSingle(octets, o + 4) / 3; z += BitConverter.ToSingle(octets, o + 8) / 3; }
            int i = -1; double d2 = double.MaxValue; int cx = (int)Math.Floor(x / 8), cz = (int)Math.Floor(z / 8);
            for (int a = -1; a <= 1; a++) for (int b = -1; b <= 1; b++)
                if (cases.TryGetValue((cx + a, cz + b), out var q))
                    foreach (int k in q) { double d = Carre(l[k][0] - x) + Carre(l[k][2] - z) + (Math.Abs(l[k][1] - y) > 3 ? 1e4 : 0); if (d < d2) { d2 = d; i = k; } }
            bool peint = partout != 6;   // au-delà des bouts de la route
            if (i >= 0)
            {
                double dx = x - l[i][0], dz = z - l[i][2];
                double m = i * pas + dx * tx[i] + dz * tz[i], droite = dz * tx[i] - dx * tz[i];
                double milieu = Math.Abs(droite - (hr[i] - hl[i]) / 2), bord = Math.Min(Math.Abs(droite - hr[i] + 0.21), Math.Abs(droite + hl[i] - 0.21));
                var ici = peints.LastOrDefault(p => m >= p.A && m <= p.B);
                int s = ici != null ? ici.Style : partout;
                if (s == 6) peint = false;
                else if (bord < milieu)
                {   // les bords en tirets, comme sur une départementale ; par rangée de la route, pour des bouts droits
                    double rang = double.MaxValue;
                    if (tirets) for (int k = 0; k < 3; k++) { int o = pos + 12 * (int)BitConverter.ToUInt32(octets, oi + 4 * (t + k)); rang = Math.Min(rang, i * pas + (BitConverter.ToSingle(octets, o) - l[i][0]) * tx[i] + (BitConverter.ToSingle(octets, o + 8) - l[i][2]) * tz[i]); }
                    peint = s != 5 && (!tirets || ((rang + 0.3) % 8 + 8) % 8 < 3.6);
                }
                else if (seulBords) peint = true;
                else
                {
                    double mini = ici != null ? 3 : s == 1 ? 5 : 4;
                    bool trait = ((m % Cycle) + Cycle) % Cycle < Trait;
                    peint = s != 4 && large[i] >= mini - 0.05 && (s == 3 || trait || (s != 2 && serre[i]));
                }
            }
            var vers = peint ? garde : rend;
            for (int k = 0; k < 12; k++) vers.Add(octets[oi + 4 * t + k]);
        }
        void Ecrire(JsonNode p, byte[] idx)
        {
            uint min = uint.MaxValue, max = 0;
            for (int k = 0; k < idx.Length; k += 4) { uint v = BitConverter.ToUInt32(idx, k); min = Math.Min(min, v); max = Math.Max(max, v); }
            vues.Add(new JsonObject { ["buffer"] = 0, ["byteOffset"] = bin + ajouts.Sum(a => a.Length), ["byteLength"] = idx.Length, ["target"] = 34963 });
            acces.Add(new JsonObject { ["bufferView"] = vues.Count - 1, ["componentType"] = 5125, ["count"] = idx.Length / 4, ["type"] = "SCALAR", ["min"] = new JsonArray((JsonNode)min), ["max"] = new JsonArray((JsonNode)max) });
            p["indices"] = acces.Count - 1;
            ajouts.Add(idx);
        }
        if (rend.Count > 0)
        {
            int or = Vue(I(route["indices"]), out int nr);
            var tout = new byte[nr * 4 + rend.Count];
            Buffer.BlockCopy(octets, or, tout, 0, nr * 4); rend.CopyTo(tout, nr * 4);
            Ecrire(route, tout);
            if (garde.Count > 0) Ecrire(ligne, garde.ToArray()); else prims.Remove(ligne);
        }
        var noms = new[] { "", "automatiques", "centrale en pointillés", "centrale continue", "sans centrale", "centrale seule", "effacées" };
        dit.Add($"lignes : {noms[partout]} partout ; {garde.Count / 12} triangles peints, {rend.Count / 12} effacés" + (peints.Count > 0 ? $" (calage {mieux:0.0} m)" : ""));
        foreach (var p in peints.OrderBy(p => p.A)) dit.Add($"lignes : {noms[p.Style]} de {p.A:0} à {p.B:0} m");
    }
}
'@
}
# les détails d'avant s'en vont d'abord : le reste attend le sol de l'appli. Ils sont remis à la fin, par bosses.ps1
try { & (Join-Path $PSScriptRoot 'details.ps1') -Ir (Resolve-Path $Ir).Path -Defaire } catch { Write-Host "détails : pas défaits ($($_.Exception.Message))" }
[RapideLignes]::Deplanir((Resolve-Path $Ir).Path) | ForEach-Object { Write-Host $_ }
try { & (Join-Path $PSScriptRoot 'talus.ps1') -Ir (Resolve-Path $Ir).Path } catch { Write-Host "talus : laissé tel quel ($($_.Exception.Message))" }
# des maisons d'ici, de vraies façades, les vraies essences ; ce qui échoue laisse le décor de l'appli
$dossier = (Resolve-Path $Ir).Path
$niveau = 0; $n = @([RapideLignes]::Notes($dossier, 'Paysage (mode simple)')); if ($n.Count -gt 1) { $niveau = [int]([double[]]$n[1])[0] }   # Détails en plus : 0 aucun, 1 normal, 2 beaucoup
foreach ($quoi in @(@('maisons', 'Bâtiments (mode simple)', 3), @('bord', 'Bâtiments (mode simple)', 1e9), @('foret', 'Forêts (mode simple)', 1))) {
    try {
        $notes = [RapideLignes]::Notes($dossier, $quoi[1])
        $calage = $null
        if ($notes.Count -gt $quoi[2]) { try { $calage = [RapideLignes]::Calage($dossier, $quoi[1]) } catch { Write-Host "$($quoi[0]) : relevés de l'IGN laissés de côté ($($_.Exception.Message))" } }
        & (Join-Path $PSScriptRoot "$($quoi[0]).ps1") -Ir $dossier -Edits $notes -Calage $calage -Niveau $niveau
    } catch { Write-Host "$($quoi[0]) : laissé tel quel ($($_.Exception.Message))" }
}
try { & (Join-Path $PSScriptRoot 'paysage.ps1') -Ir $dossier -Edits ([RapideLignes]::Notes($dossier, 'Paysage (mode simple)')) -Batiments ([RapideLignes]::Notes($dossier, 'Bâtiments (mode simple)')) }
catch { Write-Host "paysage : laissé tel quel ($($_.Exception.Message))" }
[RapideLignes]::Arbres((Resolve-Path $Ir).Path) | ForEach-Object { Write-Host $_ }
[RapideLignes]::Tailles((Resolve-Path $Ir).Path) | ForEach-Object { Write-Host $_ }
[RapideLignes]::Appliquer((Resolve-Path $Ir).Path) | ForEach-Object { Write-Host $_ }
[RapideLignes]::Aplanir((Resolve-Path $Ir).Path) | ForEach-Object { Write-Host $_ }
try { & (Join-Path $PSScriptRoot 'talus.ps1') -Ir (Resolve-Path $Ir).Path -Fin } catch { Write-Host "contrôle : non fait ($($_.Exception.Message))" }
try { [RapideLignes]::Horizon((Resolve-Path $Ir).Path) | ForEach-Object { Write-Host $_ } }
catch { Write-Host "horizon : laissé tel quel ($($_.Exception.Message))" }
