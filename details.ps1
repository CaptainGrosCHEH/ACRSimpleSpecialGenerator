# Les détails du paysage (mode simple, pack français). Appelé en tout dernier par bosses.ps1 ; lignes.ps1 le défait d'abord.
# - Les collines : l'installateur dessine l'horizon avec un terrain du pays de Galles posé au hasard. Ici, tout ce qui tient
#   dans le monde du jeu devient du vrai sol : forêt, pré, champ, d'après l'IGN (BD TOPO, registre parcellaire).
# - Les bois au loin : des arbres du jeu, là où on peut les voir de la route.
# - Le bord de la route : feuilles mortes et branches sous les arbres, fleurs dans les prés, pierres au pied des pentes,
#   rochers et buissons dans les talus.
# Rien ici n'est solide. Tout ce qui est ajouté s'appelle acplus_, et le sol d'origine est gardé à côté : tout s'enlève.
param([Parameter(Mandatory)][string]$Ir, [int]$Niveau = 0, [switch]$Defaire)
$ErrorActionPreference = 'Stop'
if (-not ('RapideDetails' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net.Http;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Threading.Tasks;

public static class RapideDetails
{
    const string Nom = "acplus_"; const double Pres = 235;   // m : plus près de la route, l'appli a déjà son sol et ses arbres
    public static string Serveur = "https://data.geopf.fr/wfs/ows";
    static double D(JsonNode n) => n.GetValue<double>();
    static int I(JsonNode n) => n.GetValue<int>();
    static double[] P(JsonNode n) => n.AsArray().Select(D).ToArray();
    static double Carre(double x) => x * x;
    static double Hasard(double x, double z, double k) { double h = Math.Sin(Math.Round(x * 10) * 12.9898 + Math.Round(z * 10) * 78.233 + k * 37.719) * 43758.5453; return h - Math.Floor(h); }
    static double Doux(double x, double z, double pas, double k)
    {   // un bruit doux, de 0 à 1
        x /= pas; z /= pas; double i = Math.Floor(x), j = Math.Floor(z), u = x - i, v = z - j; u = u * u * (3 - 2 * u); v = v * v * (3 - 2 * v);
        return (Hasard(i, j, k) * (1 - u) + Hasard(i + 1, j, k) * u) * (1 - v) + (Hasard(i, j + 1, k) * (1 - u) + Hasard(i + 1, j + 1, k) * u) * v;
    }

    // ---- le sol, en triangles : sa hauteur en un point
    class Sol
    {
        readonly float[] p; readonly List<int> t; readonly int[] tete, suite, quoi; readonly double x0, z0, c; readonly int w, h;
        public Sol(float[] pts, List<int> tri, double cote)
        {
            p = pts; t = tri; c = cote; double a = 1e18, b = 1e18, d = -1e18, e = -1e18; foreach (int i in t) { a = Math.Min(a, p[3 * i]); d = Math.Max(d, p[3 * i]); b = Math.Min(b, p[3 * i + 2]); e = Math.Max(e, p[3 * i + 2]); }
            if (t.Count == 0) { a = b = d = e = 0; } x0 = a; z0 = b; w = (int)((d - a) / c) + 1; h = (int)((e - b) / c) + 1; tete = new int[w * h]; Array.Fill(tete, -1); var s = new List<int>(t.Count / 2); var q = new List<int>(t.Count / 2);
            for (int k = 0; k + 2 < t.Count; k += 3)
            {
                float ax = p[3 * t[k]], bx = p[3 * t[k + 1]], cx = p[3 * t[k + 2]], az = p[3 * t[k] + 2], bz = p[3 * t[k + 1] + 2], cz = p[3 * t[k + 2] + 2];
                int i0 = (int)((Math.Min(ax, Math.Min(bx, cx)) - x0) / c), i1 = (int)((Math.Max(ax, Math.Max(bx, cx)) - x0) / c), j0 = (int)((Math.Min(az, Math.Min(bz, cz)) - z0) / c), j1 = (int)((Math.Max(az, Math.Max(bz, cz)) - z0) / c);
                for (int j = j0; j <= j1; j++) for (int i = i0; i <= i1; i++) { q.Add(k); s.Add(tete[j * w + i]); tete[j * w + i] = q.Count - 1; }
            }
            suite = s.ToArray(); quoi = q.ToArray();
        }
        public double Haut(double x, double z)
        {
            int i = (int)Math.Floor((x - x0) / c), j = (int)Math.Floor((z - z0) / c); double m = double.NaN; if (i < 0 || j < 0 || i >= w || j >= h) return m;
            for (int k = tete[j * w + i]; k >= 0; k = suite[k])
            {
                int a = 3 * t[quoi[k]], b = 3 * t[quoi[k] + 1], d = 3 * t[quoi[k] + 2]; double q = (double)(p[b + 2] - p[d + 2]) * (p[a] - p[d]) + (double)(p[d] - p[b]) * (p[a + 2] - p[d + 2]); if (Math.Abs(q) < 1e-9) continue;
                double u = ((p[b + 2] - p[d + 2]) * (x - p[d]) + (p[d] - p[b]) * (z - p[d + 2])) / q, v = ((p[d + 2] - p[a + 2]) * (x - p[d]) + (p[a] - p[d]) * (z - p[d + 2])) / q; if (u < -1e-4 || v < -1e-4 || u + v > 1.0001) continue;
                double y = u * p[a + 1] + v * p[b + 1] + (1 - u - v) * p[d + 1]; if (double.IsNaN(m) || y > m) m = y;
            }
            return m;
        }
    }
    class Maillage
    {
        public byte[] O; public JsonNode Tete; public int Debut; public float[] P; public List<(int[] T, string Mat)> Listes = new List<(int[], string)>();
        public Maillage(string f)
        {
            O = File.ReadAllBytes(f); int lj = BitConverter.ToInt32(O, 12); Debut = 20 + lj + 8; Tete = JsonNode.Parse(Encoding.UTF8.GetString(O, 20, lj)); var prims = Tete["meshes"][0]["primitives"].AsArray(); int acc = I(prims[0]["attributes"]["POSITION"]);
            int Ou(int a, out int n) { var x = Tete["accessors"][a]; var v = Tete["bufferViews"][I(x["bufferView"])]; if (v["byteStride"] != null && I(v["byteStride"]) != 12) throw new Exception("forme de " + Path.GetFileName(f) + " inattendue"); n = I(x["count"]); return Debut + (v["byteOffset"] == null ? 0 : I(v["byteOffset"])) + (x["byteOffset"] == null ? 0 : I(x["byteOffset"])); }
            int po = Ou(acc, out int np); P = new float[3 * np]; Buffer.BlockCopy(O, po, P, 0, 12 * np);
            foreach (var q in prims)
            {
                if (I(q["attributes"]["POSITION"]) != acc || I(Tete["accessors"][I(q["indices"])]["componentType"]) != 5125) throw new Exception("forme de " + Path.GetFileName(f) + " inattendue");
                int io = Ou(I(q["indices"]), out int ni); var t = new int[ni]; Buffer.BlockCopy(O, io, t, 0, 4 * ni); Listes.Add((t, q["material"] == null ? "" : (string)Tete["materials"][I(q["material"])]["name"]));
            }
        }
    }

    // ---- le monde du jeu, comme l'installateur le calcule : ce qui est posé en dehors est refusé
    class Monde
    {
        readonly double cs, sn, cx, cz, tx, tz, dy, x0, x1, z0, z1, y1;
        const double HX0 = -2048, HX1 = 802, HZ0 = -964, HZ1 = 2048;
        public Monde(List<double[]> route, double bas, double haut)
        {
            cx = (route.Min(p => p[0]) + route.Max(p => p[0])) / 2; cz = (route.Min(p => p[1]) + route.Max(p => p[1])) / 2;
            (double L, double H, double X, double Z) Tour(int deg)
            { double r = deg * Math.PI / 180, c = Math.Cos(r), s = Math.Sin(r), a = 1e18, b = -1e18, d = 1e18, e = -1e18; foreach (var q in route) { double u = c * (q[0] - cx) + s * (q[1] - cz), v = -s * (q[0] - cx) + c * (q[1] - cz); a = Math.Min(a, u); b = Math.Max(b, u); d = Math.Min(d, v); e = Math.Max(e, v); } return (b - a, e - d, (a + b) / 2, (d + e) / 2); }
            dy = 333 - bas; double mieux = -1e18; int ici = 0; for (int g = 0; g < 360; g++) { var q = Tour(g); double s = Math.Min((802 + 1950 - q.L) / 2, (HZ1 - HZ0 - q.H) / 2); if (s > mieux + 1e-6) { mieux = s; ici = g; } }
            if (mieux >= 100 && 333 + haut - bas + 10 <= 534)
            { var q = Tour(ici); tx = (802 - 1950) / 2.0 - q.X; tz = (HZ0 + HZ1) / 2 - q.Z; x0 = HX0; x1 = HX1; z0 = HZ0; z1 = HZ1; y1 = 534; }
            else
            {
                double aire = 1e18; for (int g = 0; g < 180; g++) { var q = Tour(g); double a = (q.L + 800) * (q.H + 800); if (a < aire - 1e-6) { aire = a; ici = g; } }
                var b = Tour(ici); double mx = (HX0 + HX1) / 2, mz = (HZ0 + HZ1) / 2; tx = mx - b.X; tz = mz - b.Z;
                x0 = Math.Min(HX0, mx - b.L / 2 - 400); x1 = Math.Max(HX1, mx + b.L / 2 + 400); z0 = Math.Min(HZ0, mz - b.H / 2 - 400); z1 = Math.Max(HZ1, mz + b.H / 2 + 400); y1 = Math.Max(534, 333 + haut - bas + 150);
            }
            cs = Math.Cos(ici * Math.PI / 180); sn = Math.Sin(ici * Math.PI / 180);
        }
        public bool Dedans(double x, double y, double z, double marge)
        { double u = cs * (x - cx) + sn * (z - cz) + tx, v = -sn * (x - cx) + cs * (z - cz) + tz; return u > x0 + marge && u < x1 - marge && v > z0 + marge && v < z1 - marge && y + dy < y1 - 5 && y + dy > 310; }
    }

    // ---- les cartes de l'IGN, par carrés de 2 km, gardées dans _cache/paysage
    static readonly HttpClient Client = new HttpClient { Timeout = TimeSpan.FromSeconds(45) };
    static JsonArray Demander(string cache, string couche, string champ, int e, int n)
    {
        string f = Path.Combine(cache, $"{couche.Split(':')[1]}_2km_{e}_{n}.json"); if (File.Exists(f)) return JsonNode.Parse(File.ReadAllText(f)).AsArray();
        string url = Serveur + "?SERVICE=WFS&VERSION=2.0.0&REQUEST=GetFeature&TYPENAMES=" + couche + $"&OUTPUTFORMAT=application/json&SRSNAME=EPSG:2154&COUNT=5000&BBOX={e * 2000},{n * 2000},{e * 2000 + 2000},{n * 2000 + 2000},EPSG:2154";
        string t = null; for (int essai = 0; t == null; essai++) try { t = Client.GetStringAsync(url).GetAwaiter().GetResult(); } catch when (essai < 2) { System.Threading.Thread.Sleep(2000 * (essai + 1)); }
        var sortie = new JsonArray();
        foreach (var x in JsonNode.Parse(t)["features"].AsArray())
        {
            var g = x["geometry"]; if (g == null) continue; string type = (string)g["type"]; var c = g["coordinates"].AsArray(); if (type != "Polygon" && type != "MultiPolygon") continue;
            JsonNode Tour(JsonNode l)
            {   // un point tous les 3 m suffit
                var r = new JsonArray(); double u = 1e18, v = 1e18; var a = l.AsArray(); for (int i = 0; i < a.Count; i++) { double p = D(a[i][0]), q = D(a[i][1]); if (i < a.Count - 1 && Carre(p - u) + Carre(q - v) < 9) continue; r.Add(Math.Round(p)); r.Add(Math.Round(q)); u = p; v = q; }
                return r;
            }
            var tours = new JsonArray(); foreach (var poly in type == "Polygon" ? new[] { (JsonNode)c } : c.ToArray()) foreach (var l in poly.AsArray()) tours.Add(Tour(l));
            sortie.Add(new JsonObject { ["id"] = (string)x["id"], ["q"] = x["properties"]?[champ]?.ToString() ?? "", ["t"] = tours });
        }
        Directory.CreateDirectory(cache); File.WriteAllText(f + ".part", sortie.ToJsonString()); File.Move(f + ".part", f, true); return sortie;
    }
    // remplit une carte de cases : l'intérieur d'un contour, trous compris
    static void Remplir(byte[] carte, int w, int h, double x0, double z0, double pas, List<double[]> tours, byte valeur)
    {
        double a = 1e18, b = -1e18; foreach (var t in tours) for (int i = 1; i < t.Length; i += 2) { a = Math.Min(a, t[i]); b = Math.Max(b, t[i]); }
        int j0 = Math.Max(0, (int)Math.Ceiling((a - z0) / pas - 0.5)), j1 = Math.Min(h - 1, (int)Math.Floor((b - z0) / pas - 0.5)); if (j1 < j0) return; var coupe = new List<double>[j1 - j0 + 1];
        foreach (var t in tours) { int n = t.Length / 2; for (int i = 0, k = n - 1; i < n; k = i++) { double ax = t[2 * k], az = t[2 * k + 1], bx = t[2 * i], bz = t[2 * i + 1]; if (az == bz) continue; int u = Math.Max(j0, (int)Math.Ceiling((Math.Min(az, bz) - z0) / pas - 0.5)), v = Math.Min(j1, (int)Math.Ceiling((Math.Max(az, bz) - z0) / pas - 0.5) - 1); for (int j = u; j <= v; j++) (coupe[j - j0] ??= new List<double>()).Add(ax + (z0 + (j + 0.5) * pas - az) / (bz - az) * (bx - ax)); } }
        for (int j = j0; j <= j1; j++) { var c = coupe[j - j0]; if (c == null) continue; c.Sort(); for (int i = 0; i + 1 < c.Count; i += 2) { int u = Math.Max(0, (int)Math.Ceiling((c[i] - x0) / pas - 0.5)), v = Math.Min(w - 1, (int)Math.Floor((c[i + 1] - x0) / pas - 0.5)); for (int k = u; k <= v; k++) carte[j * w + k] = valeur; } }
    }

    // ---- défaire : le sol et sa carte d'origine reviennent, ce qui est à nous s'en va
    public static string[] Defaire(string dir)
    {
        string glb = Path.Combine(dir, "collision.glb"), note = Path.Combine(dir, "details_sol.json"), carte = Path.Combine(dir, "render", "land_cover"), marque = Path.Combine(dir, "details.txt");
        if (File.Exists(note))
        {
            var o = File.ReadAllBytes(glb); int lj = BitConverter.ToInt32(o, 12); var n = JsonNode.Parse(File.ReadAllText(note)); int bin = I(n["bin"]); var j = Encoding.UTF8.GetBytes((string)n["tete"]);
            if (I(n["taille"]) == o.Length) Ecrire(glb, j, o, 20 + lj + 8, bin, null);
            File.Delete(note);
        }
        foreach (var f in new[] { "manifest.json", "cover.u8.gz" }) if (File.Exists(Path.Combine(carte, "avant_" + f))) File.Move(Path.Combine(carte, "avant_" + f), Path.Combine(carte, f), true);
        if (File.Exists(marque)) { var s = new Fiche(Path.Combine(dir, "stage.json")); s.Ecrire(new List<string>(), new JsonObject()); File.Delete(marque); }
        return new string[0];
    }
    static void Ecrire(string f, byte[] j, byte[] o, int debut, int bin, byte[] plus)
    {
        int nj = (j.Length + 3) / 4 * 4, b0 = (bin + 3) / 4 * 4, total = b0 + (plus?.Length ?? 0);
        using (var w = new BinaryWriter(new FileStream(f + ".tmp", FileMode.Create)))
        { w.Write(0x46546C67); w.Write(2); w.Write(28 + nj + total); w.Write(nj); w.Write(0x4E4F534A); w.Write(j); for (int k = j.Length; k < nj; k++) w.Write((byte)' '); w.Write(total); w.Write(0x4E4942); w.Write(o, debut, bin); for (int k = bin; k < b0; k++) w.Write((byte)0); if (plus != null) w.Write(plus); }
        File.Move(f + ".tmp", f, true);
    }

    // ---- stage.json, lu par morceaux
    class Fiche
    {
        readonly string f; readonly byte[] o; readonly Dictionary<string, (int A, int B)> m = new Dictionary<string, (int, int)>(); (int A, int B) modeles = (-1, -1); int ouvre = -1, ferme = -1;
        public List<(int A, int B, string Id, double X, double Y, double Z)> Poses = new List<(int, int, string, double, double, double)>();
        public Fiche(string json)
        {
            f = json; o = File.ReadAllBytes(json); var lit = new Utf8JsonReader(o); string p1 = null, p2 = null;
            while (lit.Read())
            {
                if (lit.TokenType == JsonTokenType.PropertyName) { if (lit.CurrentDepth == 1) { p1 = lit.GetString(); p2 = null; } else if (lit.CurrentDepth == 2) p2 = lit.GetString(); continue; }
                if (lit.CurrentDepth == 1 && p1 is "gates" or "coordinates" or "collision" or "surface_segments" && lit.TokenType is JsonTokenType.StartArray or JsonTokenType.StartObject) { if (lit.CurrentDepth != 1 || !(p1 is "gates" or "coordinates" or "collision" or "surface_segments")) continue; int a = (int)lit.TokenStartIndex; lit.Skip(); m[p1] = (a, (int)lit.BytesConsumed); }
                else if (lit.CurrentDepth == 2 && p1 == "objects" && p2 == "templates" && lit.TokenType == JsonTokenType.StartObject) { int a = (int)lit.TokenStartIndex; lit.Skip(); modeles = (a, (int)lit.BytesConsumed); }
                else if (lit.CurrentDepth == 2 && p1 == "objects" && p2 == "instances" && lit.TokenType == JsonTokenType.StartArray)
                {
                    ouvre = (int)lit.TokenStartIndex;
                    while (lit.Read() && lit.TokenType != JsonTokenType.EndArray)
                    {
                        int a = (int)lit.TokenStartIndex, d = lit.CurrentDepth; string id = ""; double x = 0, y = 0, z = 0;
                        while (lit.Read() && !(lit.TokenType == JsonTokenType.EndObject && lit.CurrentDepth == d)) if (lit.TokenType == JsonTokenType.PropertyName)
                        { if (lit.CurrentDepth == d + 1 && lit.ValueTextEquals("id")) { lit.Read(); id = lit.GetString(); } else if (lit.CurrentDepth == d + 2 && lit.ValueTextEquals("position")) { lit.Read(); lit.Read(); x = lit.GetDouble(); lit.Read(); y = lit.GetDouble(); lit.Read(); z = lit.GetDouble(); } }
                        Poses.Add((a, (int)lit.BytesConsumed, id, x, y, z));
                    }
                    ferme = (int)lit.TokenStartIndex;
                }
            }
            if (modeles.A < 0 || ouvre < 0) throw new Exception("stage.json n'a pas la forme attendue");
        }
        public JsonNode Lire(int a, int b) => JsonNode.Parse(o.AsSpan(a, b - a));
        public JsonNode Morceau(string n) => m.TryGetValue(n, out var q) ? Lire(q.A, q.B) : null;
        public JsonObject Modeles() => Lire(modeles.A, modeles.B).AsObject();
        public void Ecrire(List<string> plus, JsonObject neufs)
        {
            var tpl = Modeles(); foreach (var k in tpl.Select(x => x.Key).Where(k => k.StartsWith(Nom)).ToList()) tpl.Remove(k); foreach (var k in neufs.ToList()) { neufs.Remove(k.Key); tpl[k.Key] = k.Value; }
            using (var w = new FileStream(f + ".tmp", FileMode.Create, FileAccess.Write, FileShare.None, 1 << 20))
            {
                void Texte(string t) { var u = Encoding.UTF8.GetBytes(t); w.Write(u, 0, u.Length); }
                void Objets() { bool premier = true; w.WriteByte((byte)'['); foreach (var q in Poses) if (!q.Id.StartsWith(Nom)) { if (!premier) w.WriteByte((byte)','); premier = false; w.Write(o, q.A, q.B - q.A); } foreach (var t in plus) { if (!premier) w.WriteByte((byte)','); premier = false; Texte(t); } w.WriteByte((byte)']'); }
                if (modeles.A < ouvre) { w.Write(o, 0, modeles.A); Texte(tpl.ToJsonString()); w.Write(o, modeles.B, ouvre - modeles.B); Objets(); w.Write(o, ferme + 1, o.Length - ferme - 1); }
                else { w.Write(o, 0, ouvre); Objets(); w.Write(o, ferme + 1, modeles.A - ferme - 1); Texte(tpl.ToJsonString()); w.Write(o, modeles.B, o.Length - modeles.B); }
            }
            File.Move(f + ".tmp", f, true);
        }
    }

    // nom, dossier du jeu, hauteur (arbres) ou grandeur en plan (pierres), dessous, milieu en x et en y
    class Plante { public string Nom, Chemin; public double H, Bas, Cx, Cy; }
    static Dictionary<string, Plante> Jeu = @"Blackmaple01 Foliage/Trees/Blackmaple/SM_Blackmaple01 19.7 0 0 0
Blackmaple02 Foliage/Trees/Blackmaple/SM_Blackmaple02 12.9 0 0 0
Blackmaple03 Foliage/Trees/Blackmaple/SM_Blackmaple03 13.1 0 0 0
Blackmaple06 Foliage/Trees/Blackmaple/SM_Blackmaple06 22.1 0 0 0
Silverbirch01 Foliage/Trees/Silverbirch/SM_Silverbirch01 18.2 0 0 0
Silverbirch04 Foliage/Trees/Silverbirch/SM_Silverbirch04 4.1 0 0 0
Silverbirch08 Foliage/Trees/Silverbirch/SM_Silverbirch08 2.8 0 0 0
Silverbirch11 Foliage/Trees/Silverbirch/SM_Silverbirch11 10.2 0 0 0
Silverbirch14 Foliage/Trees/Silverbirch/SM_Silverbirch14 15.8 0 0 0
Spruce01 Foliage/Trees/Spruce/SM_Spruce01 22.5 0 0 0
Spruce02 Foliage/Trees/Spruce/SM_Spruce02 18.1 0 0 0
Spruce05 Foliage/Trees/Spruce/SM_Spruce05 19.4 0 0 0
Spruce07 Foliage/Trees/Spruce/SM_Spruce07 3.2 0 0 0
Smoketree01 Foliage/Trees/Smoketree/SM_Smoketree01 7.3 0 0 0
Smoketree06 Foliage/Trees/Smoketree/SM_Smoketree06 10.3 0 0 0
BlackmapleMonteCarlo02 Foliage/Trees/BlackmapleMonteCarlo/SM_BlackmapleMonteCarlo02 12.9 0 0 0
BlackmapleMonteCarlo01 Foliage/Trees/BlackmapleMonteCarlo/SM_BlackmapleMonteCarlo01 19.7 0 0 0
AleppoPine02 Foliage/Trees/AleppoPine/SM_AleppoPine02 15.9 0 0 0
AleppoPine04 Foliage/Trees/AleppoPine/SM_AleppoPine04 14.1 0 0 0
AleppoPine11 Foliage/Trees/AleppoPine/SM_AleppoPine11 13.2 0 0 0
Boxthorn01 Foliage/Trees/Boxthorn/SM_Boxthorn01 3.5 0 0 0
Boxthorn03 Foliage/Trees/Boxthorn/SM_Boxthorn03 4.2 0 0 0
Dead_Leaves_01 Foliage/GroundCover/DeadLeaves/SM_Dead_Leaves_01 0.05 0 0 0
Dead_Leaves_02 Foliage/GroundCover/DeadLeaves/SM_Dead_Leaves_02 0.05 0 0 0
PlantDebri_01 Foliage/GroundCover/Greece/PlantDebri/SM_PlantDebri_01 0.05 0 0 0
BranchDebri_01 Foliage/GroundCover/Greece/BranchDebri/SM_BranchDebri_01 0.05 0 0 0
SpruceDebriSweden_01 Foliage/GroundCover/Sweden/SpruceDebriSweden/SM_SpruceDebriSweden_01 0.05 0 0 0
Starwort_01 Foliage/GroundCover/Greece/Starwort/SM_Starwort_01 0.52 0 0 0
Sorrel_01 Foliage/GroundCover/Sorrel/SM_Sorrel_01 0.05 0 0 0
Flowerplant01 Foliage/GroundCover/FlowerPlant01/SM_Flowerplant01 0.39 0 0 0
WillowFlower_01 Foliage/GroundCover/WillowFlower/SM_WillowFlower_01 0.4 0 0 0
Willow_01 Foliage/GroundCover/Willow/SM_Willow_01 0.5 0 0 0
WildGrass02 Foliage/GroundCover/WildGrass/SM_WildGrass02 0.3 0 0 0
DryStrawGrass_01 Foliage/GroundCover/Greece/DryStrawGrass/SM_DryStrawGrass_01 0.3 0 0 0
ForestBoulderVecsch2qx Props/Nature/ForestBoulderVecsch2qx/SM_ForestBoulderVecsch2qx 1.217 0.75 0.014 0.052
ForestBoulderWe2rbgvaw Props/Nature/ForestBoulderWe2rbgvaw/SM_ForestBoulderWe2rbgvaw 1.434 1.13 -0.014 -0.079
ForestBoulderWfstchwaw Props/Nature/ForestBoulderWfstchwaw/SM_ForestBoulderWfstchwaw 2.416 1.65 0.063 0.036
ForestBoulderWgosajs Props/Nature/ForestBoulderWgosajs/SM_ForestBoulderWgosajs 1.281 0.9 0.001 0.042
ForestBoulderWgprbiq Props/Nature/ForestBoulderWgprbiq/SM_ForestBoulderWgprbiq 0.999 0.63 -0.001 0.012
ForestBoulderWgprbjf Props/Nature/ForestBoulderWgprbjf/SM_ForestBoulderWgprbjf 0.816 0.65 -0.001 -0.002
ForestRockWjxqcct Props/Nature/ForestRockWjxqcct/SM_ForestRockWjxqcct 1.218 0.61 0 -0.001
RockWjwvac3 Props/Nature/RockWjwvac3/SM_RockWjwvac3 0.974 0.48 0 -0.001
ForestRockWgqrfdi Props/Nature/ForestRockWgqrfdi/SM_ForestRockWgqrfdi 0.437 0.22 -0.019 -0.018
GreElaSmallLimestoneB Props/GreeceProps/GreElaSmallStones/SM_GreElaSmallLimestoneB 0.334 0.2 -0.002 -0.006
GreElaSmallLimestoneC Props/GreeceProps/GreElaSmallStones/SM_GreElaSmallLimestoneC 0.299 0.2 0.01 -0.006
GreElaSmallLimestoneE Props/GreeceProps/GreElaSmallStones/SM_GreElaSmallLimestoneE 0.343 0.15 0.003 -0.004".Split('\n').Select(l => l.Trim().Split(' ')).Select(v => new Plante { Nom = v[0], Chemin = "/Game/" + v[1], H = N(v[2]), Bas = N(v[3]), Cx = N(v[4]), Cy = N(v[5]) }).ToDictionary(p => p.Nom);
    static double N(string s) => double.Parse(s, CultureInfo.InvariantCulture);

    class Atelier
    {
        public JsonObject Modeles = new JsonObject(); public List<string> Poses = new List<string>();
        static string F(double v, int n) => Math.Round(v, n).ToString("0.#######", CultureInfo.InvariantCulture);
        public void Poser(string nom, double x, double y, double z, double lacet, double s, double nx = 0, double ny = 1, double nz = 0)
        {
            var p = Jeu[nom]; string t = Nom + nom.ToLowerInvariant();
            if (!Modeles.ContainsKey(t)) Modeles[t] = new JsonObject { ["acr_render"] = new JsonObject { ["mesh"] = p.Chemin, ["material"] = null, ["lod"] = 0, ["transform"] = new JsonObject { ["position"] = new JsonArray(-p.Cx, 0.0, -p.Cy), ["rotation"] = new JsonArray(0.0, 0.0, 0.0, 1.0), ["scale"] = null, ["matrix"] = null } },
                ["decor"] = true, ["source"] = "acr-simple-special-generator", ["renderables"] = new JsonArray(t), ["inactive_subentities"] = 0, ["constraints"] = 0, ["bodies"] = new JsonArray(new JsonObject { ["sub_entity"] = t, ["static"] = true, ["renderable"] = t, ["shapes"] = new JsonArray() }) };
            // debout sur la normale : la rotation qui y amène la verticale, après le lacet
            double a = nz, c = -nx, w = 1 + ny, l = Math.Sqrt(a * a + c * c + w * w); a /= l; c /= l; w /= l; double sy = Math.Sin(lacet / 2), cy = Math.Cos(lacet / 2);
            Poses.Add("{\"id\":\"" + Nom + Poses.Count + "\",\"template\":\"" + t + "\",\"kind\":\"basic\",\"tag\":null,\"transform\":{\"position\":[" + F(x, 3) + "," + F(y, 3) + "," + F(z, 3) + "],\"rotation\":[" + F(a * cy - c * sy, 7) + "," + F(w * sy, 7) + "," + F(c * cy + a * sy, 7) + "," + F(w * cy, 7) + "],\"scale\":[" + F(s, 4) + "," + F(s, 4) + "," + F(s, 4) + "],\"matrix\":null}}");
        }
    }

    public static string[] Appliquer(string dir, int niveau)
    {
        string glb = Path.Combine(dir, "collision.glb"), vista = Path.Combine(dir, "render", "vista.glb"); if (niveau <= 0) return new string[0];
        var dit = new List<string>(); var fiche = new Fiche(Path.Combine(dir, "stage.json")); var at = new Atelier();
        var portes = fiche.Morceau("gates").AsArray().Select(g => (C: P(g["crossing"]), L: P(g["left"]), R: P(g["right"]))).ToArray(); var origine = fiche.Morceau("coordinates")["origin"]; bool france = (string)origine["crs"] == "EPSG:2154"; double ox = D(origine["easting"]), oy = D(origine["northing"]);
        var bornes = fiche.Morceau("collision")["bounds"]; double bas = D(bornes["min"][1]), haut = D(bornes["max"][1]);
        var monde = new Monde(portes.SelectMany(g => new[] { g.C, g.L, g.R }).Select(p => new[] { p[0], p[2] }).ToList(), bas, haut);
        var sol = new Maillage(glb);
        try { Bord(dir, niveau, fiche, portes, sol, at, dit); } catch (Exception e) { dit.Add("détails : laissé tel quel (bord de route : " + e.Message + ")"); }
        if (france && File.Exists(vista)) try { Collines(dir, niveau, fiche, portes, monde, sol, new Maillage(vista), ox, oy, bas, at, dit); } catch (Exception e) { dit.Add("détails : laissé tel quel (collines : " + e.Message + ")"); }
        File.WriteAllText(Path.Combine(dir, "details.txt"), niveau.ToString()); fiche.Ecrire(at.Poses, at.Modeles); return dit.ToArray();
    }

    static void Collines(string dir, int niveau, Fiche fiche, (double[] C, double[] L, double[] R)[] portes, Monde monde, Maillage sol, Maillage fond, double ox, double oy, double bas, Atelier at, List<string> dit)
    {
        // ---- le sol déjà dessiné, par cases de 4 m
        const double K = 4; double x0 = 1e18, z0 = 1e18, x1 = -1e18, z1 = -1e18; var pf = fond.P; var tf = fond.Listes.SelectMany(l => l.T).ToArray(); var garde = new List<int>();
        for (int k = 0; k + 2 < tf.Length; k += 3)
        {
            double mx = 0, my = 0, mz = 0; bool ok = true; for (int i = 0; i < 3; i++) { int a = 3 * tf[k + i]; mx += pf[a] / 3; my += pf[a + 1] / 3; mz += pf[a + 2] / 3; ok &= pf[a + 1] > bas; } if (!ok || !monde.Dedans(mx, bas, mz, 12)) continue;
            double ux = pf[3 * tf[k + 1]] - pf[3 * tf[k]], uz = pf[3 * tf[k + 1] + 2] - pf[3 * tf[k] + 2], vx = pf[3 * tf[k + 2]] - pf[3 * tf[k]], vz = pf[3 * tf[k + 2] + 2] - pf[3 * tf[k] + 2]; if (Math.Abs(ux * vz - uz * vx) < 1) continue;   // la jupe verticale du bord
            for (int i = 0; i < 3; i++) { int a = 3 * tf[k + i]; x0 = Math.Min(x0, pf[a]); x1 = Math.Max(x1, pf[a]); z0 = Math.Min(z0, pf[a + 2]); z1 = Math.Max(z1, pf[a + 2]); garde.Add(tf[k + i]); }
        }
        if (garde.Count == 0) return; int w = (int)((x1 - x0) / K) + 1, h = (int)((z1 - z0) / K) + 1; var plein = new bool[w * h]; var ps = sol.P;
        foreach (var (t, _) in sol.Listes) for (int k = 0; k + 2 < t.Length; k += 3)
        {
            double ax = ps[3 * t[k]], az = ps[3 * t[k] + 2], bx = ps[3 * t[k + 1]], bz = ps[3 * t[k + 1] + 2], cx = ps[3 * t[k + 2]], cz = ps[3 * t[k + 2] + 2]; int n = 1 + (int)(Math.Max(Math.Abs(ax - bx) + Math.Abs(az - bz), Math.Max(Math.Abs(ax - cx) + Math.Abs(az - cz), Math.Abs(cx - bx) + Math.Abs(cz - bz))) / 3);
            for (int i = 0; i <= n; i++) for (int j = 0; i + j <= n; j++) { double u = (double)i / n, v = (double)j / n, q = 1 - u - v; int c = (int)Math.Floor((ax * q + bx * u + cx * v - x0) / K), r = (int)Math.Floor((az * q + bz * u + cz * v - z0) / K); if (c >= 0 && r >= 0 && c < w && r < h) plein[r * w + c] = true; }
        }
        bool Plein(double x, double z) { int c = (int)Math.Floor((x - x0) / K), r = (int)Math.Floor((z - z0) / K); return c >= 0 && r >= 0 && c < w && r < h && plein[r * w + c]; }

        // ---- les triangles de l'horizon que rien ne recouvre deviennent du sol ; sous le bord du sol de l'appli, 1 m plus bas
        var place = new Dictionary<int, int>(); var pts = new List<float>(); var tri = new List<int>(); var tous = new List<int>();
        for (int k = 0; k < garde.Count; k += 3)
        {
            int a = garde[k], b = garde[k + 1], c = garde[k + 2]; double ax = pf[3 * a], az = pf[3 * a + 2], bx = pf[3 * b], bz = pf[3 * b + 2], cx = pf[3 * c], cz = pf[3 * c + 2]; int n = 1 + (int)(Math.Max(Math.Sqrt(Carre(ax - bx) + Carre(az - bz)), Math.Max(Math.Sqrt(Carre(ax - cx) + Carre(az - cz)), Math.Sqrt(Carre(cx - bx) + Carre(cz - bz)))) / K);
            bool couvert = true; for (int i = 0; i <= n && couvert; i++) for (int j = 0; i + j <= n && couvert; j++) { double u = (double)i / n, v = (double)j / n; couvert = Plein(ax * (1 - u - v) + bx * u + cx * v, az * (1 - u - v) + bz * u + cz * v); }
            if ((bz - az) * (cx - ax) - (bx - ax) * (cz - az) < 0) (b, c) = (c, b); if (couvert) continue;   // vu d'en haut, dans le même sens que le sol du jeu
            foreach (int q in new[] { a, b, c }) { if (!place.TryGetValue(q, out int m)) { place[q] = m = pts.Count / 3; pts.Add(pf[3 * q]); pts.Add(pf[3 * q + 1] - (Plein(pf[3 * q], pf[3 * q + 2]) ? 1 : 0)); pts.Add(pf[3 * q + 2]); } tri.Add(m); }
        }
        if (tri.Count == 0) return; var loin = new Sol(pf, garde, 24);

        // ---- près de la route (cases de 8 m), et la carte des sols agrandie
        const double B = 8; int bw = (int)((x1 - x0) / B) + 1, bh = (int)((z1 - z0) / B) + 1; bool[] Autour(double rayon) { var pres = new bool[bw * bh]; int ray = (int)(rayon / B);
        foreach (var g in portes) { int c = (int)((g.C[0] - x0) / B), r = (int)((g.C[2] - z0) / B); for (int j = -ray; j <= ray; j++) { int l = (int)Math.Sqrt(ray * ray - j * j); if (r + j < 0 || r + j >= bh) continue; for (int i = Math.Max(0, c - l); i <= Math.Min(bw - 1, c + l); i++) pres[(r + j) * bw + i] = true; } } return pres; }
        var pres = Autour(Pres); bool PresRoute(double x, double z) { int c = (int)((x - x0) / B), r = (int)((z - z0) / B); return c < 0 || r < 0 || c >= bw || r >= bh || pres[r * bw + c]; }
        string cache = Path.Combine(Path.GetDirectoryName(Path.GetDirectoryName(Path.GetDirectoryName(dir.TrimEnd('/', '\\')))), "_cache", "paysage");
        var carres = new HashSet<(int, int)>(); for (int k = 0; k < tri.Count; k += 3) carres.Add(((int)Math.Floor((pts[3 * tri[k]] + ox) / 2000), (int)Math.Floor((oy - pts[3 * tri[k] + 2]) / 2000)));
        var recus = new System.Collections.Concurrent.ConcurrentBag<(string C, JsonArray V)>(); int rates = 0; string raison = ""; const string Bois = "BDTOPO_V3:zone_de_vegetation", Champs = "RPG.LATEST:parcelles_graphiques";
        Parallel.ForEach(carres.SelectMany(c => new[] { (Bois, "nature", c.Item1, c.Item2), (Champs, "code_cultu", c.Item1, c.Item2) }), new ParallelOptions { MaxDegreeOfParallelism = 4 }, c => { if (rates > 6) return; try { recus.Add((c.Item1, Demander(cache, c.Item1, c.Item2, c.Item3, c.Item4))); } catch (Exception e) { System.Threading.Interlocked.Increment(ref rates); raison = e.Message; } });
        if (rates > 0) dit.Add($"détails : l'IGN n'a pas tout donné ({raison}). Réinstallez plus tard : seul ce qui manque sera redemandé");
        var vus = new HashSet<string>(); var formes = new List<(string C, string Q, string Id, List<double[]> T)>();
        foreach (var (c, v) in recus) foreach (var f in v) if (vus.Add((string)f["id"])) formes.Add((c, (string)f["q"], (string)f["id"], f["t"].AsArray().Select(t => { var q = P(t); for (int i = 0; i + 1 < q.Length; i += 2) { q[i] -= ox; q[i + 1] = oy - q[i + 1]; } return q; }).ToList()));

        string carte = Path.Combine(dir, "render", "land_cover"), fm = Path.Combine(carte, "manifest.json"), fg = Path.Combine(carte, "cover.u8.gz"); double ha = 0;
        if (File.Exists(fm) && File.Exists(fg) && formes.Count > 0)
        {
            var m = JsonNode.Parse(File.ReadAllText(fm)); var noms = m["classes"].AsArray().Select(c => (string)c).ToList(); double pas = D(m["cell_m"]), mx = D(m["min_x"]), mz = D(m["min_z"]); int aw = I(m["width"]), ah = I(m["height"]); byte Classe(string n) => (byte)Math.Max(0, noms.IndexOf(n));
            int gx = (int)Math.Ceiling(Math.Max(0, mx - x0) / pas), gz = (int)Math.Ceiling(Math.Max(0, mz - z0) / pas), nw = Math.Max(aw + gx, (int)Math.Ceiling((x1 - mx) / pas) + gx), nh = Math.Max(ah + gz, (int)Math.Ceiling((z1 - mz) / pas) + gz); double nx = mx - gx * pas, nz = mz - gz * pas;
            if ((long)nw * nh < 400_000_000)
            {
                var vieux = new byte[aw * ah]; using (var z = new GZipStream(File.OpenRead(fg), CompressionMode.Decompress)) { int lu = 0, n; while (lu < vieux.Length && (n = z.Read(vieux, lu, vieux.Length - lu)) > 0) lu += n; }
                var neuf = new byte[nw * nh]; int Rang((string C, string Q, string Id, List<double[]> T) f) => f.C == Champs ? (Culture(f.Q) == "field" ? 3 : 1) : f.Q == "Bois" ? 4 : 2;
                foreach (var f in formes.OrderBy(Rang).ThenBy(f => f.Id, StringComparer.Ordinal))
                {
                    string c = f.C == Champs ? Culture(f.Q) : f.Q switch { "Forêt fermée de conifères" => "forest_conifer", "Forêt ouverte" or "Lande ligneuse" => "scrub", "Verger" or "Vigne" or "Lande herbacée" => "meadow", "Haie" => "", _ => f.Q.StartsWith("Forêt") || f.Q is "Bois" or "Peupleraie" ? "forest" : "" };
                    if (c == "field") { double r = Hasard(f.T[0][0], f.T[0][1], 5); c = r < 0.4 ? "crop" : r < 0.72 ? "straw" : r < 0.82 ? "soil" : "meadow"; }   // chaque parcelle sa culture
                    if (c != "") Remplir(neuf, nw, nh, nx, nz, pas, f.T, Classe(c));
                }
                Parallel.For(0, nh, j => { for (int i = 0; i < nw; i++) { int a = i - gx, b = j - gz; byte v = a >= 0 && b >= 0 && a < aw && b < ah ? vieux[b * aw + a] : (byte)0; if (v != 0 || PresRoute(nx + (i + 0.5) * pas, nz + (j + 0.5) * pas)) neuf[j * nw + i] = v; } });
                File.Move(fm, Path.Combine(carte, "avant_manifest.json"), true); File.Move(fg, Path.Combine(carte, "avant_cover.u8.gz"), true);
                using (var z = new GZipStream(File.Create(fg), CompressionLevel.Fastest)) z.Write(neuf, 0, neuf.Length); m["width"] = nw; m["height"] = nh; m["min_x"] = nx; m["min_z"] = nz; File.WriteAllText(fm, m.ToJsonString());
            }
        }

        // ---- le sol ajouté, à la suite dans collision.glb ; de quoi le retirer est noté d'abord
        {
            var t = sol.Tete; int lj = BitConverter.ToInt32(sol.O, 12), bin = sol.O.Length - sol.Debut; string avant = t.ToJsonString(); var mats = t["materials"].AsArray(); int mat = Enumerable.Range(0, mats.Count).FirstOrDefault(i => (string)mats[i]["name"] == "GRS+", -1);
            if (mat < 0) throw new Exception("pas d'herbe dans le sol du jeu"); var suite = new MemoryStream(); int b0 = (bin + 3) / 4 * 4; var pa = pts.ToArray(); var ta = tri.ToArray(); var u = new byte[4 * pa.Length]; Buffer.BlockCopy(pa, 0, u, 0, u.Length); suite.Write(u); u = new byte[4 * ta.Length]; Buffer.BlockCopy(ta, 0, u, 0, u.Length); suite.Write(u);
            var vues = t["bufferViews"].AsArray(); var acc = t["accessors"].AsArray(); vues.Add(new JsonObject { ["buffer"] = 0, ["byteOffset"] = b0, ["byteLength"] = 4 * pa.Length, ["target"] = 34962 }); vues.Add(new JsonObject { ["buffer"] = 0, ["byteOffset"] = b0 + 4 * pa.Length, ["byteLength"] = 4 * ta.Length, ["target"] = 34963 });
            float Ex(int k, bool grand) { float e = pa[k]; for (int i = k; i < pa.Length; i += 3) e = grand ? Math.Max(e, pa[i]) : Math.Min(e, pa[i]); return e; }
            acc.Add(new JsonObject { ["bufferView"] = vues.Count - 2, ["componentType"] = 5126, ["count"] = pa.Length / 3, ["type"] = "VEC3", ["min"] = new JsonArray(Ex(0, false), Ex(1, false), Ex(2, false)), ["max"] = new JsonArray(Ex(0, true), Ex(1, true), Ex(2, true)) }); acc.Add(new JsonObject { ["bufferView"] = vues.Count - 1, ["componentType"] = 5125, ["count"] = ta.Length, ["type"] = "SCALAR" });
            t["meshes"][0]["primitives"].AsArray().Add(new JsonObject { ["attributes"] = new JsonObject { ["POSITION"] = acc.Count - 2 }, ["indices"] = acc.Count - 1, ["material"] = mat }); t["buffers"][0]["byteLength"] = b0 + (int)suite.Length; var j = Encoding.UTF8.GetBytes(t.ToJsonString());
            int taille = 28 + (j.Length + 3) / 4 * 4 + b0 + (int)suite.Length; File.WriteAllText(Path.Combine(dir, "details_sol.json"), new JsonObject { ["bin"] = bin, ["taille"] = taille, ["tete"] = avant }.ToJsonString()); Ecrire(glb_(dir), j, sol.O, sol.Debut, bin, suite.ToArray());
            for (int k = 0; k + 2 < ta.Length; k += 3) { int a = 3 * ta[k], b = 3 * ta[k + 1], c = 3 * ta[k + 2]; ha += Math.Abs((pa[b] - pa[a]) * (pa[c + 2] - pa[a + 2]) - (pa[c] - pa[a]) * (pa[b + 2] - pa[a + 2])) / 20000; }
        }

        // ---- les bois : une essence par case de 4 m (1 feuillus, 2 conifères, 3 mélangé, 4 clairsemé, 5 haie), sans les maisons ni les routes
        var bois = new byte[w * h]; foreach (var f in formes.Where(f => f.C == Bois).OrderBy(f => f.Q == "Forêt ouverte" || f.Q == "Lande ligneuse" ? 0 : 1).ThenBy(f => f.Id, StringComparer.Ordinal))
        { byte e = f.Q switch { "Forêt fermée de conifères" => 2, "Forêt fermée mixte" => 3, "Forêt ouverte" or "Lande ligneuse" => 4, "Haie" => 5, "Verger" => 4, _ => f.Q.StartsWith("Forêt") || f.Q is "Bois" or "Peupleraie" ? (byte)1 : (byte)0 }; if (e > 0) Remplir(bois, w, h, x0, z0, K, f.T, e); }
        void Vider(double x, double z, double r) { int c = (int)((x - x0) / K), l = (int)((z - z0) / K), n = (int)Math.Ceiling(r / K); for (int j = -n; j <= n; j++) for (int i = -n; i <= n; i++) if (c + i >= 0 && l + j >= 0 && c + i < w && l + j < h && Carre(i * K) + Carre(j * K) <= r * r) bois[(l + j) * w + c + i] = 0; }
        if (Directory.Exists(cache)) foreach (var f in Directory.GetFiles(cache, "*.json"))
        {
            string n = Path.GetFileName(f); bool bati = n.StartsWith("batiment_"); if (!bati && !n.StartsWith("troncon_de_route_")) continue; var ne = n[..^5].Split('_'); if (!int.TryParse(ne[^2], out int ke) || !int.TryParse(ne[^1], out int kn) || ke * 1000 - ox > x1 || ke * 1000 + 1000 - ox < x0 || oy - kn * 1000 < z0 || oy - kn * 1000 - 1000 > z1) continue;
            foreach (var b in JsonNode.Parse(File.ReadAllText(f)).AsArray()) foreach (var tour in b["tours"].AsArray()) { double px = 0, pz = 0; bool a = false; foreach (var q in tour.AsArray()) { double x = D(q[0]) - ox, z = oy - D(q[1]); if (a) { double l = Math.Sqrt(Carre(x - px) + Carre(z - pz)); for (double s = 0; s <= l; s += 5) Vider(px + (x - px) * s / Math.Max(l, 0.1), pz + (z - pz) * s / Math.Max(l, 0.1), bati ? 9 : 6); } px = x; pz = z; a = true; } }
        }
        foreach (var a in fiche.Poses) if (a.Id.StartsWith("tree_") || a.Id.StartsWith("far_tree_")) Vider(a.X, a.Z, 5);

        // les arbres de l'appli s'arrêtent parfois bien avant son sol : les nôtres reprennent là où les siens finissent
        var jusqu = new List<double>(); foreach (var a in fiche.Poses.Where((a, i) => i % 7 == 0 && (a.Id.StartsWith("tree_") || a.Id.StartsWith("far_tree_")))) { double m = 1e18; for (int i = 0; i < portes.Length; i += 3) m = Math.Min(m, Carre(portes[i].C[0] - a.X) + Carre(portes[i].C[2] - a.Z)); jusqu.Add(Math.Sqrt(m)); }
        jusqu.Sort(); double debutA = jusqu.Count < 20 ? 60 : Math.Clamp(jusqu[(int)(jusqu.Count * 0.97)], 60, Pres); var presA = debutA > Pres - 15 ? pres : Autour(debutA); Sol entre = null;
        bool PresArbre(double x, double z) { int c = (int)((x - x0) / B), r = (int)((z - z0) / B); return c < 0 || r < 0 || c >= bw || r >= bh || presA[r * bw + c]; }
        if (presA != pres) { var l = new List<int>(); foreach (var (t, mat) in sol.Listes) if (mat != "RoadLine" && !mat.StartsWith("TSD")) for (int k = 0; k + 2 < t.Length; k += 3) if (!PresArbre(ps[3 * t[k]], ps[3 * t[k] + 2])) { l.Add(t[k]); l.Add(t[k + 1]); l.Add(t[k + 2]); } entre = new Sol(ps, l, 6); }

        // ---- ce qu'on voit de la route : des rayons depuis elle, par blocs de 32 m
        const double V = 32, H = 16; int vw = (int)((x1 - x0) / V) + 1, vh = (int)((z1 - z0) / V) + 1, rw = (int)((x1 - x0) / H) + 1, rh = (int)((z1 - z0) / H) + 1; var relief = new float[rw * rh]; Parallel.For(0, rh, j => { for (int i = 0; i < rw; i++) { double y = loin.Haut(x0 + (i + 0.5) * H, z0 + (j + 0.5) * H); relief[j * rw + i] = double.IsNaN(y) ? -1e6f : (float)y; } });
        var yeux = portes.Where((_, i) => i % 5 == 0).Select(g => g.C).ToArray(); var vu = new bool[vw * vh]; var dist = new float[vw * vh]; double porte = niveau > 1 ? 2200 : 1600;
        Parallel.For(0, vh, r => { for (int c = 0; c < vw; c++)
        {
            double x = x0 + (c + 0.5) * V, z = z0 + (r + 0.5) * V; int q0 = Math.Clamp((int)((z - z0) / H), 0, rh - 1) * rw + Math.Clamp((int)((x - x0) / H), 0, rw - 1); double y = relief[q0] + 13, m = 1e18; if (y < -1e5) { dist[r * vw + c] = 1e9f; continue; }
            foreach (var o in yeux) m = Math.Min(m, Carre(o[0] - x) + Carre(o[2] - z)); dist[r * vw + c] = (float)Math.Sqrt(m); if (m > porte * porte) continue;
            foreach (var o in yeux)
            {
                double d = Math.Sqrt(Carre(o[0] - x) + Carre(o[2] - z)); if (d > porte) continue; double yo = o[1] + 1.4; bool libre = true;
                for (double s = 70; s < d - 40; s += 14) { double t = s / d; int i = (int)((o[0] + (x - o[0]) * t - x0) / H), j = (int)((o[2] + (z - o[2]) * t - z0) / H); if (i < 0 || j < 0 || i >= rw || j >= rh) continue; if (relief[j * rw + i] > yo + (y - yo) * t) { libre = false; break; } }
                if (libre) { vu[r * vw + c] = true; break; }
            }
        } });

        double pasA = niveau > 1 ? 9.5 : 12.5; int max = niveau > 1 ? 65000 : 30000; bool sud = oy < 6350000; var choix = new List<(double Note, double X, double Y, double Z, byte E)>(); int nx_ = (int)((x1 - x0) / pasA), nz_ = (int)((z1 - z0) / pasA);
        for (int j = 0; j < nz_; j++) for (int i = 0; i < nx_; i++)
        {
            double x = x0 + (i + 0.5 + 0.8 * (Hasard(i, j, 1) - 0.5)) * pasA, z = z0 + (j + 0.5 + 0.8 * (Hasard(i, j, 2) - 0.5)) * pasA; int c = (int)((x - x0) / K), r = (int)((z - z0) / K); if (c >= w || r >= h) continue; byte e = bois[r * w + c]; double sort = Hasard(i, j, 3);
            if (e == 0) { if (sort > 0.006 || PresArbre(x, z)) continue; e = 6; }   // un arbre seul dans un champ, de temps en temps
            else if (PresArbre(x, z) || e == 4 && sort > 0.3) continue;
            int b = (int)((z - z0) / V) * vw + (int)((x - x0) / V); if (!vu[b]) continue; double d = dist[b]; if (d > 700 && Hasard(i, j, 4) > 0.75) continue;
            bool ici = Plein(x, z); if (ici && entre == null) continue; double y = ici ? entre.Haut(x, z) : loin.Haut(x, z); if (double.IsNaN(y) || !monde.Dedans(x, y + 3, z, 15)) continue; choix.Add((d * (0.7 + 0.6 * Hasard(i, j, 5)), x, y, z, e));
        }
        string[] feuillus = sud ? new[] { "BlackmapleMonteCarlo02", "BlackmapleMonteCarlo01", "Smoketree06", "Smoketree01" } : new[] { "Blackmaple01", "Blackmaple02", "Blackmaple03", "Blackmaple06", "Blackmaple02", "Silverbirch14", "Silverbirch01" }, epines = sud ? new[] { "AleppoPine02", "AleppoPine04", "AleppoPine11" } : new[] { "Spruce01", "Spruce02", "Spruce05" }; int arbres = 0;
        foreach (var a in choix.OrderBy(a => a.Note).Take(max))
        {
            bool pin = a.E == 2 || a.E == 3 && Doux(a.X, a.Z, 60, 8) < 0.45; var lot = pin ? epines : feuillus; string n = lot[(int)(Hasard(a.X, a.Z, 6) * lot.Length)]; double v = a.E == 5 ? 7 : a.E is 4 or 6 ? 10 : 13.5 + 6 * Doux(a.X, a.Z, 90, 7); v *= 0.82 + 0.36 * Hasard(a.X, a.Z, 9); if (sud) v *= 0.75;
            at.Poser(n, a.X, a.Y - 0.35, a.Z, Hasard(a.X, a.Z, 10) * 2 * Math.PI, Math.Clamp(v / Jeu[n].H, 0.45, 1.7)); arbres++;
        }
        dit.Add($"collines : {ha:0} ha de vrai sol (forêts, prés, champs) à la place de l'horizon, {arbres} arbres dans les bois visibles de la route" + (choix.Count > max ? $" (les plus proches sur {choix.Count})" : ""));
    }
    static string glb_(string dir) => Path.Combine(dir, "collision.glb");
    static readonly HashSet<string> Herbes = new HashSet<string>("PPH SPH JAC JNO BOR BTA BFS PTR MLG LUZ TRE SAI LOT MLF MLC VES GRA AGR CBT PFR PRU PVT PWT VRG NOS NOX OLI TRU VRC".Split(' ')), Rien = new HashSet<string>("SNE CSS MRS ACP ANA BCA BEF CAC".Split(' '));
    static string Culture(string code) => Herbes.Contains(code) ? "meadow" : code is "SPL" or "SIN" ? "scrub" : code is "CAE" or "CEE" or "CTG" or "SBO" or "TCR" ? "forest" : Rien.Contains(code) || code == "" ? "" : "field";

    // ---- le bord de la route, selon l'endroit
    static void Bord(string dir, int niveau, Fiche fiche, (double[] C, double[] L, double[] R)[] portes, Maillage sol, Atelier at, List<string> dit)
    {
        // les deux bords tous les mètres, et par cases de 8 m
        var bords = new List<(double X, double Z, double Nx, double Nz, int S)>[2]; var cases = new Dictionary<(int, int), List<(double X, double Z, double Nx, double Nz, int S)>>(); double long_ = 0; int st = 0; bords[0] = new(); bords[1] = new();
        for (int i = 0; i + 1 < portes.Length; i++)
        {
            var a = portes[i]; var b = portes[i + 1]; int n = Math.Max(1, (int)Math.Round(Math.Sqrt(Carre(b.C[0] - a.C[0]) + Carre(b.C[2] - a.C[2])))); long_ += n;
            for (int k = 0; k < n; k++, st++) { double u = (double)k / n; double lx = a.L[0] + u * (b.L[0] - a.L[0]), lz = a.L[2] + u * (b.L[2] - a.L[2]), rx = a.R[0] + u * (b.R[0] - a.R[0]), rz = a.R[2] + u * (b.R[2] - a.R[2]), dx = rx - lx, dz = rz - lz, l = Math.Max(0.1, Math.Sqrt(dx * dx + dz * dz)); dx /= l; dz /= l;
                foreach (var (c, q) in new[] { (0, (lx, lz, -dx, -dz, st)), (1, (rx, rz, dx, dz, st)) }) { bords[c].Add(q); var g = ((int)Math.Floor(q.Item1 / 8), (int)Math.Floor(q.Item2 / 8)); if (!cases.TryGetValue(g, out var v)) cases[g] = v = new(); v.Add(q); } }
        }
        double Hors(double x, double z, int portee)
        { double m = 1e18; (double X, double Z, double Nx, double Nz, int S) p = default; int a = (int)Math.Floor(x / 8), b = (int)Math.Floor(z / 8); for (int i = -portee; i <= portee; i++) for (int j = -portee; j <= portee; j++) if (cases.TryGetValue((a + i, b + j), out var v)) foreach (var q in v) { double d = Carre(q.X - x) + Carre(q.Z - z); if (d < m) { m = d; p = q; } } if (m > 1e17) return 99; return (x - p.X) * p.Nx + (z - p.Z) * p.Nz >= 0 ? Math.Sqrt(m) : -Math.Sqrt(m); }
        // le sol à moins de 30 m, et les chaussées à part : rien n'y est posé
        var proche = new HashSet<(int, int)>(); foreach (var g in cases.Keys) for (int i = -4; i <= 4; i++) for (int j = -4; j <= 4; j++) proche.Add((g.Item1 + i, g.Item2 + j));
        var routes = new HashSet<string>(fiche.Morceau("surface_segments").AsArray().Select(s => (string)s["code"]).Where(s => s != null)) { "RoadLine", "TSD+" }; var nus = new List<int>(); var chaussees = new List<int>(); var p_ = sol.P;
        foreach (var (t, mat) in sol.Listes) { var vers = routes.Contains(mat) ? chaussees : nus; for (int k = 0; k + 2 < t.Length; k += 3) if (proche.Contains(((int)Math.Floor(p_[3 * t[k]] / 8), (int)Math.Floor(p_[3 * t[k] + 2] / 8)))) { vers.Add(t[k]); vers.Add(t[k + 1]); vers.Add(t[k + 2]); } }
        var terre = new Sol(p_, nus, 3); var bitume = new Sol(p_, chaussees, 3);
        // ce qui est déjà là : murs, glissières, panneaux, maisons ; les arbres disent où est la forêt
        var pris = new HashSet<(int, int)>(); var arbres = new Dictionary<(int, int), int>(); var maisons = new List<double[]>(); var tpl = fiche.Modeles();
        foreach (var q in fiche.Poses)
        {
            if (q.Id.StartsWith("grass_") || q.Id.StartsWith("low_") || q.Id.StartsWith("loose_") || q.Id.StartsWith("acloin_") || q.Id.StartsWith("stone_") || q.Id.StartsWith("shrub_")) continue; if (!proche.Contains(((int)Math.Floor(q.X / 8), (int)Math.Floor(q.Z / 8)))) continue;
            if (q.Id.StartsWith("tree_") || q.Id.StartsWith("far_tree_")) { var g = ((int)Math.Floor(q.X / 6), (int)Math.Floor(q.Z / 6)); arbres[g] = arbres.GetValueOrDefault(g) + 1; continue; }
            if (q.Id.StartsWith("house_") || q.Id.StartsWith("building_")) { var o = fiche.Lire(q.A, q.B); var tr = o["transform"]; var dim = tpl[(string)o["template"]]?["bodies"]?[0]?["shapes"]?[0]?["dimensions"]; if (dim == null) continue; var e = tr["scale"] == null ? new[] { 1.0, 1, 1 } : P(tr["scale"]); var r = P(tr["rotation"]); double a = 2 * Math.Atan2(r[1], r[3]); maisons.Add(new[] { q.X, q.Z, Math.Cos(a), Math.Sin(a), D(dim["width"]) * e[0] / 2 + 0.8, D(dim["length"]) * e[2] / 2 + 0.8 }); continue; }
            pris.Add(((int)Math.Floor(q.X), (int)Math.Floor(q.Z)));
        }
        bool Libre(double x, double z, int r)
        { int a = (int)Math.Floor(x), b = (int)Math.Floor(z); for (int i = -r; i <= r; i++) for (int j = -r; j <= r; j++) if (pris.Contains((a + i, b + j))) return false; foreach (var m in maisons) { double dx = x - m[0], dz = z - m[1]; if (Math.Abs(dx) + Math.Abs(dz) < 60 && Math.Abs(dx * m[2] - dz * m[3]) < m[4] && Math.Abs(dx * m[3] + dz * m[2]) < m[5]) return false; } return true; }
        int Foret(double x, double z) { int a = (int)Math.Floor(x / 6), b = (int)Math.Floor(z / 6), n = 0; for (int i = -1; i <= 1; i++) for (int j = -1; j <= 1; j++) n += arbres.GetValueOrDefault((a + i, b + j)); return n; }

        int feuilles = 0, plantes = 0, rochers = 0, buissons = 0, pierres = 0; double force = niveau > 1 ? 1.8 : 1;
        string[] litiere = { "Dead_Leaves_01", "Dead_Leaves_02", "Dead_Leaves_01", "PlantDebri_01", "BranchDebri_01" }, sousbois = { "Starwort_01", "Sorrel_01", "Starwort_01" }, pre = { "Flowerplant01", "WildGrass02", "Willow_01", "WildGrass02", "WillowFlower_01" },
            gros = { "ForestBoulderVecsch2qx", "ForestBoulderWe2rbgvaw", "ForestBoulderWgosajs", "ForestBoulderWgprbiq", "ForestBoulderWgprbjf", "ForestRockWjxqcct", "RockWjwvac3", "ForestBoulderWfstchwaw" }, petits = { "GreElaSmallLimestoneB", "GreElaSmallLimestoneC", "GreElaSmallLimestoneE", "ForestRockWgqrfdi" };
        for (int cote = 0; cote < 2; cote++) foreach (var b in bords[cote])
            for (int essai = 0; essai < 14; essai++)
            {   // 14 tirages par mètre, serrés près de la route
                double h1 = Hasard(b.X, b.Z, 20 + essai), h2 = Hasard(b.X, b.Z, 40 + essai), o = 0.75 + 17 * h1 * h1, x = b.X + b.Nx * o + b.Nz * (h2 - 0.5), z = b.Z + b.Nz * o - b.Nx * (h2 - 0.5); if (Hors(x, z, o > 7 ? 2 : 1) < Math.Min(o, 7) - 0.35) continue;   // l'autre bras d'une épingle
                double y = terre.Haut(x, z); if (double.IsNaN(y) || !double.IsNaN(bitume.Haut(x, z))) continue;
                double ya = terre.Haut(x + 0.6, z), yb = terre.Haut(x - 0.6, z), yc = terre.Haut(x, z + 0.6), yd = terre.Haut(x, z - 0.6); if (double.IsNaN(ya + yb + yc + yd)) continue; double gx = (ya - yb) / 1.2, gz = (yc - yd) / 1.2, pente = Math.Atan(Math.Sqrt(gx * gx + gz * gz)) * 180 / Math.PI, l = Math.Sqrt(1 + gx * gx + gz * gz), nx = -gx / l, ny = 1 / l, nz = -gz / l;
                double t = Hasard(x, z, 60), u = Hasard(x, z, 61), v = Hasard(x, z, 62), lacet = Hasard(x, z, 63) * 2 * Math.PI, tache = Doux(x, z, 9, 64); int foret = Foret(x, z);
                if (pente > 34 && pente < 78)
                {   // un talus : des rochers à demi enterrés par groupes, des buissons, de l'herbe qui casse le lisse
                    if (t < 0.030 * force * (tache > 0.55 ? 2.4 : 0.4) && o > 1.5 && Libre(x, z, 2))
                    {
                        string n = o < 2.6 ? petits[(int)(u * petits.Length)] : gros[(int)(u * gros.Length)]; var q = Jeu[n]; double taille = o < 2.6 ? 0.25 + 0.3 * v : 0.5 + 1.3 * v * v + (o > 6 ? 0.4 : 0), s = taille / q.H, k = 0.55, ux = nx * k, uy = ny * k + 1 - k, uz = nz * k, ul = Math.Sqrt(ux * ux + uy * uy + uz * uz), enf = q.Bas * s * 0.38 + 0.25 * taille * Math.Tan(Math.Min(pente, 62) * Math.PI / 180) * 0.45;
                        at.Poser(n, x, y - enf, z, lacet, s, ux / ul, uy / ul, uz / ul); rochers++;
                    }
                    else if (t > 0.90 && t < 0.90 + 0.020 * force * (tache < 0.5 ? 1.8 : 0.5) && o > 3 && pente < 66 && Libre(x, z, 2))
                    { bool jeune = u < 0.45; string n = jeune ? (foret > 0 && v < 0.35 ? "Spruce07" : "Silverbirch08") : u < 0.8 ? "Boxthorn01" : "Boxthorn03"; at.Poser(n, x, y - 0.12, z, lacet, jeune ? 0.45 + 0.5 * v : 0.2 + 0.28 * v); buissons++; }
                    else if (t > 0.4 && t < 0.4 + 0.10 * force && o > 1 && pente < 62 && Libre(x, z, 0)) { bool sec = u < 0.4; at.Poser(sec ? "DryStrawGrass_01" : foret > 1 ? "Starwort_01" : "WildGrass02", x, y - 0.04, z, lacet, sec ? 1.2 + 1.1 * v : foret > 1 ? 0.8 + 0.6 * v : 1.6 + 1.4 * v, nx * 0.6, 1 - 0.6 * (1 - ny), nz * 0.6); plantes++; }
                    continue;
                }
                if (pente >= 34) continue;
                double devant = terre.Haut(x + b.Nx * 1.4, z + b.Nz * 1.4); if (!double.IsNaN(devant) && devant - y > 1.0)
                {   // au pied d'une pente : des pierres tombées
                    if (t < 0.10 * force * (0.5 + tache) && Libre(x, z, 1)) { string n = petits[(int)(u * petits.Length)]; double taille = (o < 1.6 ? 0.10 : 0.16) + (o < 1.6 ? 0.10 : 0.30) * v * v; var q = Jeu[n]; at.Poser(n, x, y - q.Bas * taille / q.H * 0.15, z, lacet, taille / q.H, nx, ny, nz); pierres++; continue; }
                }
                if (foret > 0)
                {
                    if (t < 0.16 * force * (0.4 + 1.2 * tache) && Libre(x, z, 0)) { string n = litiere[(int)(u * litiere.Length)]; at.Poser(n, x, y + 0.02, z, lacet, n.StartsWith("Dead") ? 1.2 + 1.2 * v : n.StartsWith("Plant") ? 2.2 + 1.4 * v : 3 + 2.2 * v, nx, ny, nz); feuilles++; }
                    else if (t > 0.7 && t < 0.7 + 0.05 * force && o > 1.2 && Libre(x, z, 0)) { string n = sousbois[(int)(u * sousbois.Length)]; at.Poser(n, x, y - 0.02, z, lacet, 0.8 + 0.6 * v, nx, ny, nz); plantes++; }
                }
                else if (t < 0.045 * force * (tache > 0.5 ? 2 : 0.4) && o > 1 && Libre(x, z, 0)) { string n = pre[(int)(u * pre.Length)]; at.Poser(n, x, y - 0.02, z, lacet, n == "WildGrass02" ? 1.8 + 1.4 * v : n == "Flowerplant01" ? 1.2 + v : 1 + 0.6 * v, nx, ny, nz); plantes++; }
            }
        dit.Add($"bord de route : {rochers} rochers et {buissons} buissons dans les talus, {pierres} pierres au pied des pentes, {feuilles} tas de feuilles et branches sous les arbres, {plantes} plantes");
    }
}
'@
}
$dossier = (Resolve-Path $Ir).Path
if ($env:ACRSSG_IGN) { [RapideDetails]::Serveur = $env:ACRSSG_IGN }   # pour les essais
if ($Defaire) { [RapideDetails]::Defaire($dossier) | ForEach-Object { Write-Host $_ }; return }
if ('RapideLignes' -as [type]) { $n = @([RapideLignes]::Notes($dossier, 'Paysage (mode simple)')); if ($n.Count -gt 1) { $Niveau = [int]([double[]]$n[1])[0] } }
if (-not (Test-Path (Join-Path $dossier 'details.txt'))) { [RapideDetails]::Appliquer($dossier, $Niveau) | ForEach-Object { Write-Host $_ } }
