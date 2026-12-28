# Le paysage au loin (mode simple, pack français) : les vrais bâtiments et les vraies routes de l'IGN (BD TOPO), au-delà de ce
# que l'appli trouve dans le relevé laser. Appelé en dernier par lignes.ps1. La distance est notée par le mode simple.
# Rien ici n'est solide. Chaque kilomètre carré n'est demandé qu'une fois : il est gardé dans _cache/paysage du rallye.
# Tout ce qui est ajouté s'appelle acloin_ et s'enlève. Un mur, un pan de toit ou une chaussée est un « acr_strip » du
# builder ; le builder écarte ce qui est posé hors du monde du jeu : tout est donc posé depuis un point de la route.
param([Parameter(Mandatory)][string]$Ir, $Edits, $Batiments)
$ErrorActionPreference = 'Stop'
if (-not ('RapidePaysage' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Threading.Tasks;

public static class RapidePaysage
{
    const string Nom = "acloin_", Image = "acrssg_";
    const int BatisPlus = 6000;   // morceaux de bâtiments au plus, les plus proches d'abord
    public static string Serveur = "https://data.geopf.fr/wfs/ows";
    static double D(JsonNode n) => n.GetValue<double>();
    static double[] P(JsonNode n) => n.AsArray().Select(D).ToArray();
    static double Carre(double x) => x * x;
    static double Hasard(double x, double z, double k) { double h = Math.Sin(Math.Round(x) * 12.9898 + Math.Round(z) * 78.233 + k * 37.719) * 43758.5453; return h - Math.Floor(h); }

    // ---- le sol : les triangles de la zone de course puis ceux de l'horizon, par cases
    class Sol
    {
        readonly float[] p; readonly Dictionary<(int, int), int> tete = new Dictionary<(int, int), int>(); readonly List<(int T, int Suite)> liste = new List<(int, int)>();
        readonly List<int> tri = new List<int>(); readonly List<bool> route = new List<bool>(); readonly double c;
        public Sol(string glb, HashSet<string> routes, double cote, Func<double, double, bool> utile)
        {
            c = cote; byte[] o = File.ReadAllBytes(glb); int lj = BitConverter.ToInt32(o, 12), debut = 20 + lj + 8; var t = JsonNode.Parse(Encoding.UTF8.GetString(o, 20, lj));
            int I(JsonNode n) => n.GetValue<int>();
            int Ou(int a, out int n) { var x = t["accessors"][a]; var v = t["bufferViews"][I(x["bufferView"])]; n = I(x["count"]); return debut + (v["byteOffset"] == null ? 0 : I(v["byteOffset"])) + (x["byteOffset"] == null ? 0 : I(x["byteOffset"])); }
            var prims = t["meshes"][0]["primitives"].AsArray(); int acc = I(prims[0]["attributes"]["POSITION"]), po = Ou(acc, out int np);
            p = new float[3 * np]; Buffer.BlockCopy(o, po, p, 0, 12 * np);
            foreach (var q in prims)
            {
                if (I(q["attributes"]["POSITION"]) != acc) throw new Exception("forme de " + Path.GetFileName(glb) + " inattendue");
                string mat = q["material"] == null ? "" : (string)t["materials"][I(q["material"])]["name"]; bool r = routes.Contains(mat); int io = Ou(I(q["indices"]), out int ni); int large = I(t["accessors"][I(q["indices"])]["componentType"]) == 5125 ? 4 : 2;
                int Ind(int k) => large == 4 ? BitConverter.ToInt32(o, io + 4 * k) : BitConverter.ToUInt16(o, io + 2 * k);
                for (int k = 0; k + 2 < ni; k += 3)
                {
                    int a = Ind(k), b = Ind(k + 1), d = Ind(k + 2); double x0 = Math.Min(p[3 * a], Math.Min(p[3 * b], p[3 * d])), x1 = Math.Max(p[3 * a], Math.Max(p[3 * b], p[3 * d])), z0 = Math.Min(p[3 * a + 2], Math.Min(p[3 * b + 2], p[3 * d + 2])), z1 = Math.Max(p[3 * a + 2], Math.Max(p[3 * b + 2], p[3 * d + 2]));
                    if (!utile((x0 + x1) / 2, (z0 + z1) / 2)) continue;
                    int n = route.Count; tri.Add(a); tri.Add(b); tri.Add(d); route.Add(r);
                    for (int i = (int)Math.Floor(x0 / c); i <= (int)Math.Floor(x1 / c); i++) for (int j = (int)Math.Floor(z0 / c); j <= (int)Math.Floor(z1 / c); j++)
                    { liste.Add((n, tete.TryGetValue((i, j), out var s) ? s : -1)); tete[(i, j)] = liste.Count - 1; }
                }
            }
        }
        // la hauteur la plus haute ici, et si c'est une chaussée ; NaN : rien
        public double Haut(double x, double z, out bool chaussee)
        {
            chaussee = false; double m = double.NaN; if (!tete.TryGetValue(((int)Math.Floor(x / c), (int)Math.Floor(z / c)), out int i)) return m;
            for (; i >= 0; i = liste[i].Suite)
            {
                int t = liste[i].T, a = 3 * tri[3 * t], b = 3 * tri[3 * t + 1], d = 3 * tri[3 * t + 2];
                double q = (double)(p[b + 2] - p[d + 2]) * (p[a] - p[d]) + (double)(p[d] - p[b]) * (p[a + 2] - p[d + 2]); if (Math.Abs(q) < 1e-9) continue;
                double u = ((p[b + 2] - p[d + 2]) * (x - p[d]) + (p[d] - p[b]) * (z - p[d + 2])) / q, v = ((p[d + 2] - p[a + 2]) * (x - p[d]) + (p[a] - p[d]) * (z - p[d + 2])) / q;
                if (u < -1e-4 || v < -1e-4 || u + v > 1 + 1e-4) continue;
                double y = u * p[a + 1] + v * p[b + 1] + (1 - u - v) * p[d + 1]; if (double.IsNaN(m) || y > m) { m = y; chaussee = route[t]; }
            }
            return m;
        }
    }

    // ---- les données de l'IGN, par kilomètre carré, allégées et gardées
    static readonly HttpClient Client = new HttpClient { Timeout = TimeSpan.FromSeconds(40) };
    static JsonArray Demander(string cache, string couche, int e, int n)
    {
        string f = Path.Combine(cache, $"{couche}_{e}_{n}.json");
        if (File.Exists(f)) return JsonNode.Parse(File.ReadAllText(f)).AsArray();
        string url = Serveur + "?SERVICE=WFS&VERSION=2.0.0&REQUEST=GetFeature&TYPENAMES=BDTOPO_V3:" + couche + $"&OUTPUTFORMAT=application/json&SRSNAME=EPSG:2154&COUNT=5000&BBOX={e * 1000},{n * 1000},{e * 1000 + 1000},{n * 1000 + 1000},EPSG:2154";
        string t = null; for (int essai = 0; t == null; essai++)
            try { t = Client.GetStringAsync(url).GetAwaiter().GetResult(); } catch when (essai < 2) { System.Threading.Thread.Sleep(2000 * (essai + 1)); }
        var sortie = new JsonArray();
        foreach (var x in JsonNode.Parse(t)["features"].AsArray())
        {
            var g = x["geometry"]; if (g == null) continue; var p = x["properties"]; string type = (string)g["type"]; var c = g["coordinates"].AsArray();
            JsonArray Points(JsonNode l) => new JsonArray(l.AsArray().Select(q => (JsonNode)new JsonArray(q.AsArray().Select(v => (JsonNode)Math.Round(D(v), 1)).ToArray())).ToArray());
            var o = new JsonObject { ["id"] = (string)x["id"] };
            if (couche == "batiment")
            {
                foreach (var k in new[] { "nature", "usage_1", "construction_legere", "hauteur", "materiaux_des_murs", "materiaux_de_la_toiture" }) o[k] = p[k]?.DeepClone();
                o["tours"] = type == "Polygon" ? new JsonArray(Points(c[0])) : type == "MultiPolygon" ? new JsonArray(c.Select(q => (JsonNode)Points(q[0])).ToArray()) : new JsonArray();
            }
            else
            {
                if (p["fictif"] is JsonValue fv && fv.ToString() == "true") continue;
                foreach (var k in new[] { "nature", "largeur_de_chaussee", "position_par_rapport_au_sol" }) o[k] = p[k]?.DeepClone();
                o["tours"] = type == "LineString" ? new JsonArray(Points(c)) : type == "MultiLineString" ? new JsonArray(c.Select(q => (JsonNode)Points(q)).ToArray()) : new JsonArray();
            }
            sortie.Add(o);
        }
        Directory.CreateDirectory(cache); File.WriteAllText(f + ".part", sortie.ToJsonString()); File.Move(f + ".part", f, true);
        return sortie;
    }

    // ---- un rectangle autour d'un contour, coupé en deux tant qu'il reste trop de vide (comme l'appli)
    static double Aire(List<double[]> p) { double a = 0; for (int i = 0; i < p.Count; i++) { var q = p[(i + 1) % p.Count]; a += p[i][0] * q[1] - q[0] * p[i][1]; } return a / 2; }
    static IEnumerable<(double X, double Z, double L, double W, double A)> Rectangles(List<double[]> p, int fois)
    {
        double mieux = 1e18, cs = 1, sn = 0, u0 = 0, u1 = 0, v0 = 0, v1 = 0;
        for (int i = 0; i < p.Count; i++)
        {
            var q = p[(i + 1) % p.Count]; double dx = q[0] - p[i][0], dz = q[1] - p[i][1], l = Math.Sqrt(dx * dx + dz * dz); if (l < 0.8) continue; double c = dx / l, s = dz / l;
            double a = p.Min(r => r[0] * c + r[1] * s), b = p.Max(r => r[0] * c + r[1] * s), d = p.Min(r => -r[0] * s + r[1] * c), e = p.Max(r => -r[0] * s + r[1] * c);
            if ((b - a) * (e - d) < mieux) { mieux = (b - a) * (e - d); cs = c; sn = s; u0 = a; u1 = b; v0 = d; v1 = e; }
        }
        if (mieux > 1e17 || mieux < 12) yield break;
        double L = u1 - u0, W = v1 - v0, m = (u0 + u1) / 2, n = (v0 + v1) / 2;
        if (Math.Abs(Aire(p)) < 0.74 * mieux && fois > 0 && Math.Max(L, W) > 9)
        {
            foreach (int cote in new[] { 1, -1 })
            {   // la moitié du contour d'un côté du milieu du grand axe
                double nx = (L >= W ? cs : -sn) * cote, nz = (L >= W ? sn : cs) * cote, k = (L >= W ? m : n) * cote; var r = new List<double[]>();
                for (int i = 0; i < p.Count; i++) { var a = p[i]; var b = p[(i + 1) % p.Count]; double da = a[0] * nx + a[1] * nz - k, db = b[0] * nx + b[1] * nz - k; if (da >= 0) r.Add(a); if (da >= 0 != db >= 0) { double t = da / (da - db); r.Add(new[] { a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1]) }); } }
                if (r.Count > 2) foreach (var x in Rectangles(r, fois - 1)) yield return x;
            }
            yield break;
        }
        double X = m * cs - n * sn, Z = m * sn + n * cs;
        yield return L >= W ? (X, Z, L, W, Math.Atan2(sn, cs)) : (X, Z, W, L, Math.Atan2(cs, -sn));
    }

    class Atelier
    {
        public JsonObject Modeles = new JsonObject(); public List<JsonNode> Poses = new List<JsonNode>(); public HashSet<string> Images = new HashSet<string>(); public long Triangles;
        static double R2(double v) => Math.Round(v, 2);
        // une bande dont le haut suit ces points du monde, et qui pend le long de `bas` (un vecteur unité), posée depuis o
        public void Bande(string image, double[] o, double[] bas, double h, double repete, params double[][] ligne)
        {
            Images.Add(image); double[] y = { -bas[0], -bas[1], -bas[2] }, x, z;
            if (Math.Abs(y[1]) > 0.999) { x = new[] { 1.0, 0, 0 }; y = new[] { 0.0, 1, 0 }; z = new[] { 0.0, 0, 1 }; }
            else { double l = Math.Sqrt(y[0] * y[0] + y[2] * y[2]); x = new[] { y[2] / l, 0, -y[0] / l }; z = new[] { x[1] * y[2] - x[2] * y[1], x[2] * y[0] - x[0] * y[2], x[0] * y[1] - x[1] * y[0] }; }
            double Par(double[] a, double[] p) => a[0] * (p[0] - o[0]) + a[1] * (p[1] - o[1]) + a[2] * (p[2] - o[2]);
            string cle = Nom + Modeles.Count;
            Modeles[cle] = new JsonObject { ["on_road"] = true, ["acr_strip"] = new JsonObject { ["texture"] = "render/" + Image + image + ".dds", ["height_m"] = Math.Max(0.02, R2(h)), ["repeat_m"] = Math.Max(0.1, R2(repete)),
                    ["line"] = new JsonArray(ligne.Select(p => (JsonNode)new JsonArray(R2(Par(x, p)), R2(Par(y, p)), R2(Par(z, p)))).ToArray()) },
                ["decor"] = true, ["source"] = "acr-simple-special-generator", ["renderables"] = new JsonArray(cle), ["inactive_subentities"] = 0, ["constraints"] = 0,
                ["bodies"] = new JsonArray(new JsonObject { ["sub_entity"] = cle, ["static"] = true, ["renderable"] = cle, ["shapes"] = new JsonArray() }) };
            double t = x[0] + y[1] + z[2]; double[] q;   // les colonnes x, y, z en quaternion
            if (t > 0) { double k = 0.5 / Math.Sqrt(t + 1); q = new[] { (y[2] - z[1]) * k, (z[0] - x[2]) * k, (x[1] - y[0]) * k, 0.25 / k }; }
            else if (x[0] > y[1] && x[0] > z[2]) { double k = 2 * Math.Sqrt(1 + x[0] - y[1] - z[2]); q = new[] { 0.25 * k, (y[0] + x[1]) / k, (z[0] + x[2]) / k, (y[2] - z[1]) / k }; }
            else if (y[1] > z[2]) { double k = 2 * Math.Sqrt(1 + y[1] - x[0] - z[2]); q = new[] { (y[0] + x[1]) / k, 0.25 * k, (z[1] + y[2]) / k, (z[0] - x[2]) / k }; }
            else { double k = 2 * Math.Sqrt(1 + z[2] - x[0] - y[1]); q = new[] { (z[0] + x[2]) / k, (z[1] + y[2]) / k, 0.25 * k, (x[1] - y[0]) / k }; }
            double nq = Math.Sqrt(q.Sum(Carre));
            Poses.Add(new JsonObject { ["id"] = cle, ["template"] = cle, ["kind"] = "basic", ["tag"] = null, ["transform"] = new JsonObject { ["position"] = new JsonArray(R2(o[0]), R2(o[1]), R2(o[2])), ["rotation"] = new JsonArray(q.Select(v => (JsonNode)Math.Round(v / nq, 9)).ToArray()), ["scale"] = null, ["matrix"] = null } });
            Triangles += 4 * (ligne.Length - 1);
        }
    }

    public static string[] Appliquer(string dir, int distance, double pres_, double[] bati, string images)
    {
        string json = Path.Combine(dir, "stage.json"), marque = Path.Combine(dir, "paysage.txt");
        if (distance <= 0 && !File.Exists(marque)) return new string[0];
        byte[] o = File.ReadAllBytes(json); (int A, int B) modeles = (-1, -1); int ouvre = -1, ferme = -1; var poses = new List<(int A, int B, int G)>();
        var morceaux = new Dictionary<string, (int A, int B)>(); var lit = new Utf8JsonReader(o); string p1 = null, p2 = null;
        while (lit.Read())
        {
            if (lit.TokenType == JsonTokenType.PropertyName) { if (lit.CurrentDepth == 1) { p1 = lit.GetString(); p2 = null; } else if (lit.CurrentDepth == 2) p2 = lit.GetString(); continue; }
            if (lit.CurrentDepth == 1 && p1 is "gates" or "coordinates" or "surface_segments" && lit.TokenType is JsonTokenType.StartArray or JsonTokenType.StartObject) { int a = (int)lit.TokenStartIndex; lit.Skip(); morceaux[p1] = (a, (int)lit.BytesConsumed); }
            else if (lit.CurrentDepth == 2 && p1 == "objects" && p2 == "templates" && lit.TokenType == JsonTokenType.StartObject) { int a = (int)lit.TokenStartIndex; lit.Skip(); modeles = (a, (int)lit.BytesConsumed); }
            else if (lit.CurrentDepth == 2 && p1 == "objects" && p2 == "instances" && lit.TokenType == JsonTokenType.StartArray)
            {
                ouvre = (int)lit.TokenStartIndex;
                while (lit.Read() && lit.TokenType != JsonTokenType.EndArray)
                {
                    int a = (int)lit.TokenStartIndex, d = lit.CurrentDepth, g = 0;
                    while (lit.Read() && !(lit.TokenType == JsonTokenType.EndObject && lit.CurrentDepth == d))
                        if (lit.TokenType == JsonTokenType.PropertyName && lit.CurrentDepth == d + 1 && lit.ValueTextEquals("id")) { lit.Read(); string id = lit.GetString(); g = id.StartsWith("house_") || id.StartsWith("building_") ? 1 : id.StartsWith(Nom) ? 2 : 0; }
                    poses.Add((a, (int)lit.BytesConsumed, g));
                }
                ferme = (int)lit.TokenStartIndex;
            }
        }
        if (modeles.A < 0 || ouvre < 0) return new string[0];
        JsonNode Lire((int A, int B) m) => JsonNode.Parse(o.AsSpan(m.A, m.B - m.A));
        var tpl = Lire(modeles).AsObject(); foreach (var k in tpl.Select(x => x.Key).Where(k => k.StartsWith(Nom)).ToList()) tpl.Remove(k);
        var at = new Atelier(); var dit = new List<string>(); int nb = 0; double km = 0;
        if (distance > 0)
        {
            var origine = Lire(morceaux["coordinates"])["origin"]; if ((string)origine["crs"] != "EPSG:2154") return new[] { "paysage : seulement en France" };
            double ox = D(origine["easting"]), oy = D(origine["northing"]);
            var portes = Lire(morceaux["gates"]).AsArray().Select(g => (C: P(g["crossing"]), L: P(g["left"]), R: P(g["right"]))).ToArray();
            // la route, un point tous les 10 m : à quelle distance d'elle est un endroit
            var cases = new Dictionary<(int, int), List<int>>(); for (int i = 0; i < portes.Length; i++) { var k = ((int)Math.Floor(portes[i].C[0] / 200), (int)Math.Floor(portes[i].C[2] / 200)); if (!cases.TryGetValue(k, out var u)) cases[k] = u = new List<int>(); u.Add(i); }
            int anneaux = distance / 200 + 2;
            double Loin(double x, double z, out int ici)
            {
                ici = -1; double m = 1e18; int cx = (int)Math.Floor(x / 200), cz = (int)Math.Floor(z / 200);
                for (int r = 0; r <= anneaux; r++)
                {
                    if (ici >= 0 && (r - 1) * 200.0 > Math.Sqrt(m)) break;
                    for (int i = -r; i <= r; i++) for (int j = -r; j <= r; j++) { if (Math.Max(Math.Abs(i), Math.Abs(j)) != r || !cases.TryGetValue((cx + i, cz + j), out var u)) continue; foreach (int k in u) { double d = Carre(portes[k].C[0] - x) + Carre(portes[k].C[2] - z); if (d < m) { m = d; ici = k; } } }
                }
                return ici < 0 ? 1e9 : Math.Sqrt(m);
            }
            // les kilomètres carrés utiles
            var carres = new HashSet<(int, int)>(); foreach (var g in portes) for (int i = -1; i <= 1; i++) for (int j = -1; j <= 1; j++) carres.Add(((int)Math.Floor((g.C[0] + ox + i * distance) / 1000), (int)Math.Floor((oy - g.C[2] + j * distance) / 1000)));
            string cache = Path.Combine(Path.GetDirectoryName(Path.GetDirectoryName(Path.GetDirectoryName(dir.TrimEnd('/', '\\')))), "_cache", "paysage");
            var recus = new System.Collections.Concurrent.ConcurrentBag<(string C, JsonArray V)>(); int rates = 0; string raison = "";
            Parallel.ForEach(carres.SelectMany(c => new[] { ("batiment", c.Item1, c.Item2), ("troncon_de_route", c.Item1, c.Item2) }), new ParallelOptions { MaxDegreeOfParallelism = 4 }, c =>
            { if (rates > 6) return; try { recus.Add((c.Item1, Demander(cache, c.Item1, c.Item2, c.Item3))); } catch (Exception e) { System.Threading.Interlocked.Increment(ref rates); raison = e.Message; } });
            if (rates > 0) dit.Add($"paysage : l'IGN n'a pas tout donné ({raison}). Réinstallez plus tard : seul ce qui manque sera redemandé");
            if (recus.IsEmpty) return dit.ToArray();

            var routes = new HashSet<string>(Lire(morceaux["surface_segments"]).AsArray().Select(s => (string)s["code"]).Where(s => s != null)) { "RoadLine", "TSD+" };
            var pres = new Sol(Path.Combine(dir, "collision.glb"), routes, 4, (x, z) => true); string vista = Path.Combine(dir, "render", "vista.glb");
            var fond = File.Exists(vista) ? new Sol(vista, new HashSet<string>(), 40, (x, z) => Loin(x, z, out _) < distance + 150) : null;
            double Haut(double x, double z, out bool chaussee) { double h = pres.Haut(x, z, out chaussee); if (double.IsNaN(h) && fond != null) h = fond.Haut(x, z, out _); return h; }
            double[] Depuis(int ici) => portes[ici].C;

            // ---- les bâtiments
            var deja = new List<(double X, double Z, double L, double W, double A)>();
            foreach (var m in poses.Where(p => p.G == 1))
            { var i = Lire((m.A, m.B)); var tr = i["transform"]; var dim = tpl[(string)i["template"]]?["bodies"]?[0]?["shapes"]?[0]?["dimensions"]; if (dim == null) continue; var p = P(tr["position"]); var e = P(tr["scale"]); var r = P(tr["rotation"]); deja.Add((p[0], p[2], D(dim["width"]) * e[0], D(dim["length"]) * e[2], 2 * Math.Atan2(r[1], r[3]))); }
            var ici_ = new Dictionary<(int, int), List<int>>(); for (int i = 0; i < deja.Count; i++) { var k = ((int)Math.Floor(deja[i].X / 50), (int)Math.Floor(deja[i].Z / 50)); if (!ici_.TryGetValue(k, out var u)) ici_[k] = u = new List<int>(); u.Add(i); }
            bool Deja(double x, double z)
            {
                int cx = (int)Math.Floor(x / 50), cz = (int)Math.Floor(z / 50);
                for (int i = -1; i <= 1; i++) for (int j = -1; j <= 1; j++) if (ici_.TryGetValue((cx + i, cz + j), out var u)) foreach (int k in u)
                { var b = deja[k]; double c = Math.Cos(b.A), s = Math.Sin(b.A), dx = x - b.X, dz = z - b.Z; if (Math.Abs(dx * c - dz * s) < b.L / 2 + 3 && Math.Abs(dx * s + dz * c) < b.W / 2 + 3) return true; }
                return false;
            }
            bool sud = bati.Length > 0 && bati[0] == 2; int couverture = bati.Length > 1 ? (int)bati[1] : 1;
            var vus = new HashSet<string>(); var liste = new List<(double Loin, int Ici, (double X, double Z, double L, double W, double A) R, double H, int Mur, int Toit, int Genre, double Graine)>();
            foreach (var (couche, v) in recus) if (couche == "batiment") foreach (var b in v)
            {
                if (!vus.Add((string)b["id"])) continue; string nature = (string)b["nature"] ?? "", usage = (string)b["usage_1"] ?? "";
                int Chiffre(string k) { foreach (char ch in (string)b[k] ?? "") if (ch is >= '1' and <= '9') return ch - '0'; return 0; }
                double h = b["hauteur"] is JsonValue hv ? D(hv) : 4.5; if (h < 2) continue; int murs = Chiffre("materiaux_des_murs"), toit = Chiffre("materiaux_de_la_toiture"), num = 0;
                foreach (var tour in b["tours"].AsArray())
                {
                    var pts = tour.AsArray().Select(P).Select(q => new[] { q[0] - ox, oy - q[1] }).ToList(); if (pts.Count > 1 && Carre(pts[0][0] - pts[^1][0]) + Carre(pts[0][1] - pts[^1][1]) < 0.01) pts.RemoveAt(pts.Count - 1);
                    if (pts.Count < 3) continue; double aire = Math.Abs(Aire(pts)); if (aire < 18) continue;
                    foreach (var r in Rectangles(pts, 3))
                    {
                        double d = Loin(r.X, r.Z, out int ici); if (d > distance || ici < 0 || d - Math.Sqrt(r.L * r.L + r.W * r.W) / 2 < pres_ || Deja(r.X, r.Z)) continue;
                        bool legere = b["construction_legere"]?.ToString() == "true";
                        // genre : 0 maison, 1 immeuble, 2 hangar
                        int genre = usage is "Industriel" or "Agricole" || usage.StartsWith("Commercial") && aire > 250 || nature.StartsWith("Industriel") || nature == "Serre" || legere && aire > 90 || aire > 450 && h < 9 && usage != "Résidentiel" ? 2 : h > 10.5 ? 1 : 0;
                        liste.Add((d, ici, r, Math.Min(h, 60), murs, toit, genre, Hasard(pts[0][0], pts[0][1], num)));
                    }
                    num++;
                }
            }
            if (liste.Count > BatisPlus) dit.Add($"paysage : ville très dense, les {BatisPlus} bâtiments les plus proches sur {liste.Count}");
            string[] enduits = sud ? new[] { "ocre", "rose", "ocre", "blanc", "pierre" } : new[] { "blanc", "ocre", "blanc", "rose", "gris", "pierre", "ocre" }, tuiles = { "tuile", "tuile", "canal", "ardoise" };
            foreach (var b in liste.OrderBy(q => q.Loin).Take(BatisPlus))
            {
                var r = b.R; double c = Math.Cos(r.A), s = Math.Sin(r.A), l = r.L / 2, w = r.W / 2; double[] Coin(double u, double v, double y) => new[] { r.X + u * c - v * s, y, r.Z + u * s + v * c };
                double bas = 1e9, haut = -1e9; foreach (var (u, v) in new[] { (l, w), (l, -w), (-l, w), (-l, -w), (0.0, 0.0) }) { var q = Coin(u, v, 0); double y = Haut(q[0], q[2], out _); if (double.IsNaN(y)) continue; bas = Math.Min(bas, y); haut = Math.Max(haut, y); }
                if (bas > 1e8) continue; double sol = (bas + haut) / 2, gouttiere = sol + b.H; var or = Depuis(b.Ici); double enterre = gouttiere - (bas - 1.2);
                string crepi = b.Mur == 4 && b.Graine < 0.3 ? "brique" : enduits[(int)(b.Graine * enduits.Length)];
                double[] Bas = { 0, -1, 0 }; double[][] Tour(double y) => new[] { Coin(l, w, y), Coin(-l, w, y), Coin(-l, -w, y), Coin(l, -w, y), Coin(l, w, y) };
                if (b.Genre == 1)
                {   // un immeuble : des tranches de deux étages, un toit plat
                    string im = b.Graine < 0.5 ? "immeuble_a" : "immeuble_b"; int n = Math.Max(1, (int)Math.Round(b.H / 5.8)); double t = b.H / n;
                    for (int i = 0; i < n; i++) at.Bande(im, or, Bas, t, 12.8, Tour(gouttiere - i * t));
                    at.Bande("beton", or, Bas, enterre - b.H + 0.1, 3.2, Tour(sol + 0.02)); at.Bande("beton", or, new[] { s, 0, -c }, r.W, 3.2, Coin(-l, w, gouttiere - 0.05), Coin(l, w, gouttiere - 0.05));
                }
                else
                {
                    int et = Math.Clamp((int)Math.Round((b.H - 0.3) / 2.9), 1, 2); string face = b.Genre == 2 ? "mur_tole" : r.L * r.W < 30 ? "mur_" + crepi : "facade_" + crepi + "_" + et + (crepi is "ocre" or "blanc" or "rose" && b.Graine * 7 % 1 < 0.5 ? "b" : ""), toit = b.Genre == 2 ? "tole" : b.Toit == 2 ? "ardoise" : b.Graine * 13 % 1 < 0.3 && b.Toit != 2 && couverture != 3 ? (couverture == 2 ? "tuile" : "canal") : b.Toit == 1 && couverture != 2 ? "tuile" : tuiles[Math.Clamp(couverture, 0, 3)];
                    at.Bande(face, or, Bas, b.H, face.StartsWith("mur_") ? 3.2 : 12.8, Tour(gouttiere)); if (enterre > b.H + 0.3) at.Bande(b.Genre == 2 ? "beton" : "socle_" + crepi, or, Bas, enterre - b.H, 3.2, Tour(sol + 0.01));
                    double monte = w * Math.Tan((b.Genre == 2 ? 8 : toit == "ardoise" ? 38 : 19) * Math.PI / 180), dw = w + 0.3, dl = l + 0.25, pan = Math.Sqrt(dw * dw + Carre(monte * dw / w));
                    if (b.Genre == 0 && r.L > 7 && b.Loin < 700)
                    {   // une cheminée : elle change la silhouette
                        double cu = (b.Graine * 5 % 1 < 0.5 ? -0.3 : 0.3) * r.L; at.Bande(b.Graine * 11 % 1 < 0.5 ? "mur_brique" : "beton", or, Bas, 1.8, 3.2, new[] { (0.32, 0.32), (-0.32, 0.32), (-0.32, -0.32), (0.32, -0.32), (0.32, 0.32) }.Select(q => Coin(cu + q.Item1, q.Item2, gouttiere + monte + 0.9)).ToArray());
                    }
                    foreach (int k in new[] { 1, -1 })
                    {
                        double hx = -s * k * dw / pan, hz = c * k * dw / pan, hy = -monte * dw / w / pan;   // du faîte vers la gouttière
                        at.Bande("toit_" + toit, or, new[] { hx, hy, hz }, pan, 4, Coin(-dl, 0, gouttiere + monte), Coin(dl, 0, gouttiere + monte));
                        at.Bande(b.Genre == 2 ? "mur_tole" : "mur_" + crepi, or, Bas, monte + 0.1, 3.2, Coin(k * (l - 0.03), -w, gouttiere), Coin(k * (l - 0.03), 0, gouttiere + monte), Coin(k * (l - 0.03), w, gouttiere));
                    }
                }
                nb++;
            }

            // ---- les routes
            vus.Clear();
            foreach (var (couche, v) in recus) if (couche == "troncon_de_route") foreach (var b in v)
            {
                if (!vus.Add((string)b["id"])) continue; string nature = (string)b["nature"] ?? ""; int etage = int.TryParse((string)b["position_par_rapport_au_sol"], out var ps) ? ps : 0;
                bool terre = nature.StartsWith("Route empierr"), dure = nature.StartsWith("Route à") || nature == "Rond-point" || nature == "Bretelle" || nature.StartsWith("Type auto"); if (!terre && !dure || etage < 0) continue;
                double large = b["largeur_de_chaussee"] is JsonValue lv && D(lv) > 1 ? D(lv) : terre ? 3 : 4.5; string im = terre ? "chemin" : large >= 5.5 ? "route_lignes" : "route_nue";
                foreach (var tour in b["tours"].AsArray())
                {
                    var brut = tour.AsArray().Select(P).Select(q => new[] { q[0] - ox, q.Length > 2 ? q[2] : double.NaN, oy - q[1] }).ToList(); var pts = new List<double[]>();
                    for (int i = 0; i + 1 < brut.Count; i++) { double d = Math.Sqrt(Carre(brut[i + 1][0] - brut[i][0]) + Carre(brut[i + 1][2] - brut[i][2])); int n = Math.Max(1, (int)Math.Ceiling(d / 11)); for (int k = 0; k < n; k++) { double t = (double)k / n; pts.Add(new[] { brut[i][0] + t * (brut[i + 1][0] - brut[i][0]), brut[i][1] + t * (brut[i + 1][1] - brut[i][1]), brut[i][2] + t * (brut[i + 1][2] - brut[i][2]) }); } }
                    if (brut.Count > 1) pts.Add(brut[^1]);
                    var suite = new List<double[]>(); double cx = 0, cz = 0; int vers = 0;
                    void Finir()
                    {
                        if (suite.Count > 1)
                        {   // la chaussée est à plat, en travers du sens de la portion
                            double l0 = Math.Sqrt(cx * cx + cz * cz), px = -cz / l0, pz = cx / l0; var a = suite[0]; var z = suite[^1]; double g = 0.25, dv = suite.Average(q => q[3]), pen = Math.Sqrt(1 + dv * dv);
                            double[] Bout(double[] q, double[] de) { double l = Math.Max(0.1, Math.Sqrt(Carre(q[0] - de[0]) + Carre(q[2] - de[2]))); return new[] { q[0] + (q[0] - de[0]) / l * g, q[1], q[2] + (q[2] - de[2]) / l * g, q[3] }; }
                            suite[0] = Bout(a, suite[1]); suite[^1] = Bout(z, suite[^2]);
                            at.Bande(im, Depuis(vers), new[] { px / pen, dv / pen, pz / pen }, large * pen, 13, suite.Select(q => new[] { q[0] - px * large / 2, q[1] - dv * large / 2, q[2] - pz * large / 2 }).ToArray());
                            for (int i = 1; i < suite.Count; i++) km += Math.Sqrt(Carre(suite[i][0] - suite[i - 1][0]) + Carre(suite[i][2] - suite[i - 1][2])) / 1000;
                        }
                        suite = new List<double[]>();
                    }
                    for (int i = 0; i < pts.Count; i++)
                    {
                        var q = pts[i]; var av = pts[Math.Max(0, i - 1)]; var ap = pts[Math.Min(pts.Count - 1, i + 1)]; double tx = ap[0] - av[0], tz = ap[2] - av[2], tl = Math.Max(0.01, Math.Sqrt(tx * tx + tz * tz)), nx = -tz / tl * large / 2, nz = tx / tl * large / 2;
                        double d = Loin(q[0], q[2], out int ici); if (d > distance || ici < 0 || d < 60) { Finir(); continue; }
                        double y = double.NaN, yg = double.NaN, yd = double.NaN; bool sur = false;
                        foreach (double k in new[] { 0.0, 1, -1 }) { double e = Haut(q[0] + nx * k, q[2] + nz * k, out bool ch); sur |= ch; if (!double.IsNaN(e) && (double.IsNaN(y) || e > y)) y = e; if (k == 1) yd = e; else if (k == -1) yg = e; }
                        if (sur || double.IsNaN(y)) { Finir(); continue; }   // déjà une route du jeu ici
                        double devers = etage > 0 || double.IsNaN(yg) || double.IsNaN(yd) ? 0 : (yd - yg) / large;   // la chaussée penche comme le terrain ; en travers d'une vraie pente, le tracé est décalé : rien
                        if (Math.Abs(devers) > (d < 240 ? 0.22 : 0.4)) { Finir(); continue; }
                        if (devers != 0) y -= Math.Abs(devers) * large / 2;
                        y += d < 240 ? 0.1 : 0.3; if (etage > 0 && !double.IsNaN(q[1])) y = Math.Max(y, q[1]);
                        var pt = new[] { q[0], y, q[2], devers };
                        if (suite.Count > 0 && Math.Abs(devers - suite[0][3]) > 0.05) { var dern = suite[^1]; Finir(); suite.Add(new[] { dern[0], dern[1], dern[2], devers }); }
                        if (suite.Count > 0) { double ex = q[0] - suite[^1][0], ez = q[2] - suite[^1][2]; if (suite.Count == 1) { cx = ex; cz = ez; } else if (cx * ex + cz * ez < Math.Cos(9 * Math.PI / 180) * Math.Sqrt((cx * cx + cz * cz) * (ex * ex + ez * ez))) { var dern = suite[^1]; Finir(); suite.Add(dern); cx = ex; cz = ez; } }
                        else vers = ici;
                        if (suite.Count == 0 || Carre(pt[0] - suite[^1][0]) + Carre(pt[2] - suite[^1][2]) > 0.04) suite.Add(pt);
                    }
                    Finir();
                }
            }
            foreach (var i in at.Images)
            { string de = Path.Combine(images, i + ".dds"); if (!File.Exists(de)) throw new FileNotFoundException("texture absente : " + i); Directory.CreateDirectory(Path.Combine(dir, "render")); File.Copy(de, Path.Combine(dir, "render", Image + i + ".dds"), true); }
            dit.Add($"paysage : {nb} bâtiments et {km:0.0} km de routes ajoutés jusqu'à {distance} m");
        }
        using (var w = new FileStream(json + ".tmp", FileMode.Create))
        {
            var corps = new MemoryStream(o.Length); corps.WriteByte((byte)'['); bool premier = true; void Mettre(ReadOnlySpan<byte> x) { if (!premier) corps.WriteByte((byte)','); premier = false; corps.Write(x); }
            foreach (var m in poses) if (m.G != 2) Mettre(o.AsSpan(m.A, m.B - m.A)); foreach (var x in at.Poses) Mettre(Encoding.UTF8.GetBytes(x.ToJsonString())); corps.WriteByte((byte)']');
            foreach (var kv in at.Modeles.ToList()) { at.Modeles.Remove(kv.Key); tpl[kv.Key] = kv.Value; }
            int fait = 0; foreach (var (x, y, t) in new[] { (A: ouvre, B: ferme + 1, T: corps.ToArray()), (A: modeles.A, B: modeles.B, T: Encoding.UTF8.GetBytes(tpl.ToJsonString())) }.OrderBy(q => q.A)) { w.Write(o, fait, x - fait); w.Write(t, 0, t.Length); fait = y; }
            w.Write(o, fait, o.Length - fait);
        }
        if (distance > 0) File.WriteAllText(marque, distance.ToString()); File.Move(json + ".tmp", json, true);
        if (distance <= 0) { File.Delete(marque); dit.Add("paysage : seulement ce que l'appli trouve"); }
        return dit.ToArray();
    }
}
'@
}
$n = @(@($Edits) | Where-Object { $_ })
$pres = if ($n.Count) { ([double[]]$n[0])[1] * 100 } else { 0 }   # m : plus près, c'est l'appli qui place les bâtiments, solides
$b = @(@($Batiments) | Where-Object { $_ })
$distance = if ($n.Count) { [int]([math]::Round(([double[]]$n[0])[0] * 100)) } else { 0 }
if ($env:ACRSSG_IGN) { [RapidePaysage]::Serveur = $env:ACRSSG_IGN }   # pour les essais
[RapidePaysage]::Appliquer((Resolve-Path $Ir).Path, $distance, $pres, [double[]]$(if ($b.Count) { $b[0] } else { @() }), (Join-Path $PSScriptRoot 'facades')) | ForEach-Object { Write-Host $_ }
