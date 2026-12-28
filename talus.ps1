# Le terrain au bord de la route (mode simple, pack français), appelé par lignes.ps1 avant tout ce qui se pose dessus :
# - une tranchée entre la route et la pente d'à côté est comblée (il reste un fossé de 20 cm), et un bas-côté ne tombe plus à pic ;
# - l'asphalte que l'appli croit voir au-delà du bord redevient du sol ; celui des vraies routes de côté reste, aplani ;
# - un panneau du rallye resté sur la chaussée se range au bord.
# Fait une fois par génération : talus.txt le note, et disparaît avec elle.
param([Parameter(Mandatory)][string]$Ir, [switch]$Fin)   # -Fin : le contrôle, après tout ce qui a bougé le sol
$ErrorActionPreference = 'Stop'
if (-not ('RapideTalus' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

public static class RapideTalus
{
    const double Loin = 12, PasO = 0.5;   // m : portée, pas
    const int NO = 25;
    static double D(JsonNode n) => n.GetValue<double>();
    static int I(JsonNode n) => n.GetValue<int>();
    static double[] P(JsonNode n) => n.AsArray().Select(D).ToArray();
    static double Carre(double x) => x * x;

    public static string[] Appliquer(string dir, bool final)
    {
        string glb = Path.Combine(dir, "collision.glb"), json = Path.Combine(dir, "stage.json"), marque = Path.Combine(dir, "talus.txt");
        if (final && File.Exists(Path.Combine(dir, "bosses.json"))) return new string[0];   // les dos d'âne sont voulus
        if (!final && File.Exists(marque)) return new[] { "talus : comme avant" };
        byte[] st = File.ReadAllBytes(json); (int A, int B) gates = (-1, -1), segs = (-1, -1); int ouvre = -1; var lit = new Utf8JsonReader(st); string p1 = null, p2 = null;
        var poses = new List<(int A, int B, double X, double Y, double Z, bool Bouge, bool Panneau, bool Arbre, int Quoi)>(); int ferme = -1; (int A, int B) modeles = (-1, -1);   // Quoi : 1 un bâtiment, 2 une voiture garée
        while (lit.Read())
        {
            if (lit.TokenType == JsonTokenType.PropertyName) { if (lit.CurrentDepth == 1) { p1 = lit.GetString(); p2 = null; } else if (lit.CurrentDepth == 2) p2 = lit.GetString(); continue; }
            if (lit.CurrentDepth == 1 && lit.TokenType == JsonTokenType.StartArray && p1 is "gates" or "surface_segments" && lit.CurrentDepth == 1) { int a = (int)lit.TokenStartIndex; if (lit.TokenType != JsonTokenType.StartArray) continue; lit.Skip(); if (p1 == "gates") gates = (a, (int)lit.BytesConsumed); else segs = (a, (int)lit.BytesConsumed); }
            else if (lit.CurrentDepth == 2 && p1 == "objects" && p2 == "templates" && lit.TokenType == JsonTokenType.StartObject) { int a = (int)lit.TokenStartIndex; lit.Skip(); modeles = (a, (int)lit.BytesConsumed); }
            else if (lit.CurrentDepth == 2 && p1 == "objects" && p2 == "instances" && lit.TokenType == JsonTokenType.StartArray)
            {
                ouvre = (int)lit.TokenStartIndex;
                while (lit.Read() && lit.TokenType != JsonTokenType.EndArray)
                {
                    int a = (int)lit.TokenStartIndex, d = lit.CurrentDepth; string id = ""; double x = 0, y = 0, z = 0;
                    while (lit.Read() && !(lit.TokenType == JsonTokenType.EndObject && lit.CurrentDepth == d))
                        if (lit.TokenType == JsonTokenType.PropertyName)
                        {
                            if (lit.CurrentDepth == d + 1 && lit.ValueTextEquals("id")) { lit.Read(); id = lit.GetString(); }
                            else if (lit.CurrentDepth == d + 2 && lit.ValueTextEquals("position")) { lit.Read(); lit.Read(); x = lit.GetDouble(); lit.Read(); y = lit.GetDouble(); lit.Read(); z = lit.GetDouble(); }
                        }
                    bool fixe = id.StartsWith("wall_") || id.StartsWith("guardrail_") || id.StartsWith("parapet_") || id.StartsWith("house_") || id.StartsWith("building_") || id.StartsWith("ac");
                    poses.Add((a, (int)lit.BytesConsumed, x, y, z, !fixe, System.Text.RegularExpressions.Regex.IsMatch(id, "^rally_([^_]+_)??(junction_arrow|distance_sign|start|time_control|zone_end|finish|stop|radio|medical|no_public|spectator|ambulance)"), id.StartsWith("tree_"), id.StartsWith("house_") || id.StartsWith("building_") ? 1 : System.Text.RegularExpressions.Regex.IsMatch(id, "^rally_(.*_)?(parked_car|crew_van)_") ? 2 : 0));
                }
                ferme = (int)lit.TokenStartIndex;
            }
        }
        JsonNode Lire((int A, int B) m) => JsonNode.Parse(st.AsSpan(m.A, m.B - m.A));
        var portes = Lire(gates).AsArray().Select(g => (C: P(g["crossing"]), L: P(g["left"]), R: P(g["right"]))).ToArray(); if (portes.Length < 3) return new string[0];

        // la route tous les mètres : son milieu, son travers et ses demi-largeurs, en courbe douce entre les portes
        var C = new List<double[]>(); var T = new List<double[]>(); var H = new List<double[]>();
        double[] Courbe(Func<int, double[]> v, int i, double u) { int n = portes.Length; double[] a = v(Math.Max(0, i - 1)), b = v(i), c = v(i + 1), d = v(Math.Min(n - 1, i + 2)); return Enumerable.Range(0, 3).Select(k => 0.5 * (2 * b[k] + (c[k] - a[k]) * u + (2 * a[k] - 5 * b[k] + 4 * c[k] - d[k]) * u * u + (3 * b[k] - a[k] - 3 * c[k] + d[k]) * u * u * u)).ToArray(); }
        for (int i = 0; i + 1 < portes.Length; i++)
        {
            int n = Math.Max(1, (int)Math.Round(Math.Sqrt(Carre(portes[i + 1].C[0] - portes[i].C[0]) + Carre(portes[i + 1].C[2] - portes[i].C[2]))));
            for (int k = 0; k < n; k++)
            {
                double u = (double)k / n; double[] c = Courbe(j => portes[j].C, i, u), l = Courbe(j => portes[j].L, i, u), r = Courbe(j => portes[j].R, i, u); double dx = r[0] - l[0], dz = r[2] - l[2], w = Math.Max(0.1, Math.Sqrt(dx * dx + dz * dz));
                C.Add(c); T.Add(new[] { dx / w, dz / w }); double gl = Math.Max(0, (c[0] - l[0]) * dx / w + (c[2] - l[2]) * dz / w), gr = Math.Max(0, (r[0] - c[0]) * dx / w + (r[2] - c[2]) * dz / w);   // le tracé peut passer pile sur un bord
                // une chaussée ne penche pas de plus de 12 % : au-delà, le relevé a pris la paroi pour la route
                H.Add(new[] { gl, gr, c[1] + Math.Clamp(l[1] - c[1], -0.12 * gl, 0.12 * gl), c[1] + Math.Clamp(r[1] - c[1], -0.12 * gr, 0.12 * gr) });
            }
        }
        int NS = C.Count; var cases = new Dictionary<(int, int), List<int>>(); (int, int) Case(double x, double z) => ((int)Math.Floor(x / 16), (int)Math.Floor(z / 16));
        for (int i = 0; i < NS; i++) { var k = Case(C[i][0], C[i][2]); if (!cases.TryGetValue(k, out var v)) cases[k] = v = new List<int>(); v.Add(i); }
        // où est un point : la station, le côté (0 gauche, 1 droite) et les mètres au-delà du bord (négatif : sur la route)
        bool Ou(double x, double z, out int s, out int cote, out double hors)
        {
            s = -1; cote = 0; hors = 1e9; var (a, b) = Case(x, z);
            for (int i = -1; i <= 1; i++) for (int j = -1; j <= 1; j++) if (cases.TryGetValue((a + i, b + j), out var v)) foreach (int k in v)
            { double dx = x - C[k][0], dz = z - C[k][2], d = Math.Sqrt(dx * dx + dz * dz); int c = dx * T[k][0] + dz * T[k][1] < 0 ? 0 : 1; double o = d - H[k][c]; if (o < hors) { hors = o; s = k; cote = c; } }
            return s >= 0 && hors < Loin;
        }

        // ---- le maillage
        byte[] o_ = File.ReadAllBytes(glb); int lj = BitConverter.ToInt32(o_, 12), debut = 20 + lj + 8; var tete = JsonNode.Parse(Encoding.UTF8.GetString(o_, 20, lj));
        int Vue(int a, out int n) { var x = tete["accessors"][a]; var v = tete["bufferViews"][I(x["bufferView"])]; n = I(x["count"]); if (v["byteStride"] != null && I(v["byteStride"]) != 12) throw new Exception("collision.glb n'a pas la forme attendue"); return debut + (v["byteOffset"] == null ? 0 : I(v["byteOffset"])) + (x["byteOffset"] == null ? 0 : I(x["byteOffset"])); }
        var prims = tete["meshes"][0]["primitives"].AsArray(); int acc = I(prims[0]["attributes"]["POSITION"]), po = Vue(acc, out int np); var pt = new float[3 * np]; Buffer.BlockCopy(o_, po, pt, 0, 12 * np);
        var routes = new HashSet<string>(Lire(segs).AsArray().Select(s => (string)s["code"]).Where(s => s != null)) { "TSD+" };
        var idx = new List<int[]>(); var nom = new List<string>();
        foreach (var q in prims)
        {
            var a = tete["accessors"][I(q["indices"])]; if (I(q["attributes"]["POSITION"]) != acc || I(a["componentType"]) != 5125) throw new Exception("collision.glb n'a pas la forme attendue");
            int io = Vue(I(q["indices"]), out int ni); var t = new int[ni]; Buffer.BlockCopy(o_, io, t, 0, 4 * ni); idx.Add(t); nom.Add(q["material"] == null ? "" : (string)tete["materials"][I(q["material"])]["name"]);
        }
        double Milieu0(int k, double x, double z)
        {   // la hauteur du milieu de la route en face d'un point
            int a = Math.Max(0, k - 1), b = Math.Min(NS - 1, k + 1); double dx = C[b][0] - C[a][0], dz = C[b][2] - C[a][2], l2 = dx * dx + dz * dz; if (l2 < 0.01) return C[k][1];
            return C[k][1] + Math.Clamp(((x - C[k][0]) * dx + (z - C[k][2]) * dz) / l2, -0.5, 0.5) * (C[b][1] - C[a][1]);
        }
        // chaque sommet proche : où il est
        var S = new int[np]; var K = new byte[np]; var O = new float[np];
        System.Threading.Tasks.Parallel.For(0, np, i => { if (Ou(pt[3 * i], pt[3 * i + 2], out int s, out int c, out double h)) { S[i] = s; K[i] = (byte)c; O[i] = (float)h; } else S[i] = -1; });

        // ---- la chaussée reste dans son plan, et rien ne se dresse dans le premier mètre et demi du bas-côté
        var vieux = (float[])pt.Clone(); int droits = 0; double ecartPire = 0;
        var bitume = new bool[np]; for (int p = 0; p < idx.Count; p++) if (nom[p] == "RoadLine" || routes.Contains(nom[p])) foreach (int k in idx[p]) bitume[k] = true;
        for (int i = 0; i < np; i++)
        {
            if (S[i] < 0 || O[i] > 1.55) continue; int s = S[i], c = K[i]; double x = pt[3 * i], y = pt[3 * i + 1], z = pt[3 * i + 2], m = Milieu0(s, x, z), bord = m + H[s][2 + c] - C[s][1], vise;
            if (O[i] <= 0.1) { double d = Math.Clamp((O[i] + H[s][c]) / Math.Max(0.5, H[s][c]), 0, 1), plan = m + (bord - m) * d; if (Math.Abs(y - plan) < 0.2) continue; vise = plan; }
            else { vise = bord + (bitume[i] ? 0.04 : 0.15 + 0.5 * O[i]); if (y <= vise) continue; }
            if (O[i] <= 0.1 || bitume[i]) { droits++; ecartPire = Math.Max(ecartPire, Math.Abs(y - vise)); }
            pt[3 * i + 1] = (float)vise;
        }
        // ---- les profils en travers, lus sur les triangles
        var tri = new Dictionary<(int, int), List<(int, int, int)>>();
        foreach (var t in idx) for (int k = 0; k + 2 < t.Length; k += 3)
        {
            int a = t[k], b = t[k + 1], c = t[k + 2]; if (S[a] < 0 && S[b] < 0 && S[c] < 0) continue;
            int x0 = (int)Math.Floor(Math.Min(pt[3 * a], Math.Min(pt[3 * b], pt[3 * c])) / 2), x1 = (int)Math.Floor(Math.Max(pt[3 * a], Math.Max(pt[3 * b], pt[3 * c])) / 2), z0 = (int)Math.Floor(Math.Min(pt[3 * a + 2], Math.Min(pt[3 * b + 2], pt[3 * c + 2])) / 2), z1 = (int)Math.Floor(Math.Max(pt[3 * a + 2], Math.Max(pt[3 * b + 2], pt[3 * c + 2])) / 2);
            for (int i = x0; i <= x1; i++) for (int j = z0; j <= z1; j++) { if (!tri.TryGetValue((i, j), out var v)) tri[(i, j)] = v = new List<(int, int, int)>(); v.Add((a, b, c)); }
        }
        double Haut(float[] pt, double x, double z)
        {
            double m = double.NaN; if (!tri.TryGetValue(((int)Math.Floor(x / 2), (int)Math.Floor(z / 2)), out var v)) return m;
            foreach (var (a, b, c) in v)
            {
                double cx = pt[3 * c], cz = pt[3 * c + 2], ax = pt[3 * a] - cx, az = pt[3 * a + 2] - cz, bx = pt[3 * b] - cx, bz = pt[3 * b + 2] - cz, q = bz * ax - bx * az; if (Math.Abs(q) < 1e-9) continue;
                double e = (bz * (x - cx) - bx * (z - cz)) / q, f = (ax * (z - cz) - az * (x - cx)) / q; if (e < -1e-4 || f < -1e-4 || e + f > 1.0001) continue;
                double y = e * pt[3 * a + 1] + f * pt[3 * b + 1] + (1 - e - f) * pt[3 * c + 1]; if (double.IsNaN(m) || y > m) m = y;
            }
            return m;
        }
        // l'asphalte d'une vraie route de côté va loin : l'appli ne voit jamais la route elle-même au-delà de 4,5 m de son bord
        double[] Milieu(int a, int b, int c) => new[] { (pt[3 * a] + pt[3 * b] + pt[3 * c]) / 3.0, (pt[3 * a + 1] + pt[3 * b + 1] + pt[3 * c + 1]) / 3.0, (pt[3 * a + 2] + pt[3 * b + 2] + pt[3 * c + 2]) / 3.0 };
        var cote_ = new HashSet<(int, int)>(); (int, int) M1(double x, double z) => ((int)Math.Floor(x), (int)Math.Floor(z));
        for (int p = 0; p < idx.Count; p++) if (routes.Contains(nom[p])) for (int k = 0; k + 2 < idx[p].Length; k += 3)
        {
            var m = Milieu(idx[p][k], idx[p][k + 1], idx[p][k + 2]); if (Ou(m[0], m[2], out _, out _, out double hors) && hors < 5.5 || hors > 40) continue; var (cx, cz) = M1(m[0], m[2]); if (!cote_.Add((cx + 100000, cz))) continue;
            for (int i = -6; i <= 6; i++) for (int j = -6; j <= 6; j++) if (i * i + j * j <= 38) cote_.Add((cx + i, cz + j));   // sa bouche
        }
        // le bas-côté le plus bas permis, en m sous le bord : un accotement, puis une pente à 45 degrés, plus raide au-delà de 6 m
        double Pente(double o) => 0.03 + 0.17 * Math.Min(1, o / 0.6) + Math.Max(0, Math.Min(o, 6) - 1.2) + 3 * Math.Max(0, o - 6);
        var creux = new[] { new double[NS, NO], new double[NS, NO] };
        System.Threading.Tasks.Parallel.For(0, 2 * NS, n =>
        {
            int s = n / 2, c = n % 2; double sg = c == 0 ? -1 : 1, bord = H[s][2 + c]; var h = new double[NO]; int fin = NO, route = NO;
            for (int k = 0; k < NO; k++)
            {
                double l = H[s][c] + k * PasO, x = C[s][0] + T[s][0] * sg * l, z = C[s][2] + T[s][1] * sg * l; h[k] = Haut(pt, x, z);
                if (double.IsNaN(h[k]) || k > 1 && Ou(x, z, out int s2, out _, out double hors) && hors < 0.2 && Math.Abs(s2 - s) > 15) { fin = k; break; }   // le bout du terrain, ou l'autre bras d'une épingle
                if (route == NO && k > 1 && cote_.Contains(M1(x, z))) route = k;
            }
            // en face, le sol remonte-t-il à hauteur de route ? Alors c'est une tranchée, comblée quelle que soit sa profondeur si elle est étroite
            int rive = -1; double fond = 0; for (int k = 1; k < fin; k++) { if (h[k] >= bord - 0.35 && fond > 0.35) { rive = k; break; } fond = Math.Max(fond, bord - h[k]); }
            if (rive * PasO > 8 && fond > 5) rive = -1;
            bool pont = fin > 5 && bord - h[4] > 7;
            for (int k = 0; k < NO; k++)
            {
                double o = k * PasO; creux[c][s, k] = k <= rive ? Math.Min(Pente(o), route < NO ? 0.06 : 0.2) : pont ? 60 : route < NO ? 60 : Pente(o);
            }
        });
        // adouci le long de la route
        for (int c = 0; c < 2; c++) { var v = creux[c]; var w = new double[NS, NO]; for (int s = 0; s < NS; s++) for (int k = 0; k < NO; k++) { double t = 0; int n = 0; for (int j = Math.Max(0, s - 2); j <= Math.Min(NS - 1, s + 2); j++) { t += Math.Min(v[j, k], v[s, k] + 1.5); n++; } w[s, k] = t / n; } creux[c] = w; }
        int leves = 0; double pire = 0;
        for (int i = 0; i < np; i++)
        {
            if (S[i] < 0 || O[i] < 0.05) continue; int s = S[i], c = K[i]; double k = O[i] / PasO; if (k >= NO - 1) continue; int e = (int)k; double u = k - e, bas = H[s][2 + c] - (creux[c][s, e] * (1 - u) + creux[c][s, e + 1] * u), a = bas - pt[3 * i + 1];
            if (a < 0.02) continue; pt[3 * i + 1] = (float)bas; leves++; pire = Math.Max(pire, a);
        }

        // ---- l'asphalte sur un talus
        var mauvais = new Dictionary<(int, int), (int M, int N)>(); int sol = nom.IndexOf("GRS+"); if (sol < 0) sol = Enumerable.Range(0, nom.Count).Where(i => !routes.Contains(nom[i]) && nom[i] != "RoadLine").OrderByDescending(i => idx[i].Length).FirstOrDefault(-1);
        bool Dehors(double[] m, out int s, out int cote, out double hors) => Ou(m[0], m[2], out s, out cote, out hors) && hors > 0.25;
        for (int p = 0; p < idx.Count; p++) if (routes.Contains(nom[p])) for (int k = 0; k + 2 < idx[p].Length; k += 3)
        {
            int a = idx[p][k], b = idx[p][k + 1], c = idx[p][k + 2]; var m = Milieu(a, b, c); if (!Dehors(m, out int s, out int cote, out double hors)) continue;
            double ux = pt[3 * b] - pt[3 * a], uy = pt[3 * b + 1] - pt[3 * a + 1], uz = pt[3 * b + 2] - pt[3 * a + 2], vx = pt[3 * c] - pt[3 * a], vy = pt[3 * c + 1] - pt[3 * a + 1], vz = pt[3 * c + 2] - pt[3 * a + 2];
            double nx = uy * vz - uz * vy, ny = uz * vx - ux * vz, nz = ux * vy - uy * vx, pente = Math.Atan2(Math.Sqrt(nx * nx + nz * nz), Math.Abs(ny)) * 180 / Math.PI;
            bool mal = pente > 10 || Math.Abs(m[1] - H[s][2 + cote]) > 0.25 + 0.1 * hors; var q = ((int)Math.Floor(m[0]), (int)Math.Floor(m[2])); mauvais.TryGetValue(q, out var v); mauvais[q] = (v.M + (mal ? 1 : 0), v.N + 1);
        }
        int rendus = 0;
        if (sol >= 0) for (int p = 0; p < idx.Count; p++)
        {
            if (!routes.Contains(nom[p])) continue; var garde = new List<int>(idx[p].Length); var rend = new List<int>();
            for (int k = 0; k + 2 < idx[p].Length; k += 3)
            {
                int a = idx[p][k], b = idx[p][k + 1], c = idx[p][k + 2]; var m = Milieu(a, b, c); bool enleve = false;
                if (Dehors(m, out _, out _, out _)) { int x = (int)Math.Floor(m[0]), z = (int)Math.Floor(m[2]), M = 0, N = 0; for (int i = -2; i <= 2; i++) for (int j = -2; j <= 2; j++) if (mauvais.TryGetValue((x + i, z + j), out var v)) { M += v.M; N += v.N; } enleve = M > 0.35 * N || !cote_.Contains((x, z)); }
                (enleve ? rend : garde).AddRange(new[] { a, b, c });
            }
            if (rend.Count == 0 || garde.Count == 0) continue; rendus += rend.Count / 3; idx[p] = garde.ToArray(); idx[sol] = idx[sol].Concat(rend).ToArray();
        }

        // ---- une voiture garée dans une maison, ou de travers sur un talus : elle s'en va
        int voitures = 0; var otees = new HashSet<int>();
        if (!final && poses.Any(m => m.Quoi == 2))
        {
            var tpl = modeles.A >= 0 ? Lire(modeles).AsObject() : new JsonObject(); var murs = new List<double[]>();   // x, z, cos, sin, demi-longueur, demi-largeur
            foreach (var m in poses.Where(m => m.Quoi == 1))
            {
                var o = Lire((m.A, m.B)); var tr = o["transform"]; var q = P(tr["rotation"]); var e = tr["scale"] != null ? P(tr["scale"]) : new[] { 1.0, 1, 1 }; double l = e[0], w = e[2], a = 2 * Math.Atan2(q[1], q[3]);
                if (((string)o["template"]).StartsWith("acrmg_house_")) { var f = tpl[(string)o["template"]]?["bodies"]?[0]?["shapes"]?[0]?["dimensions"]; if (f?["width"] == null || f["length"] == null) continue; l *= D(f["width"]); w *= D(f["length"]); }
                murs.Add(new[] { m.X, m.Z, Math.Cos(a), Math.Sin(a), l / 2 + 0.6, w / 2 + 0.6 });
            }
            foreach (var m in poses.Where(m => m.Quoi == 2))
            {
                var q = P(Lire((m.A, m.B))["transform"]["rotation"]); double a = 2 * Math.Atan2(q[1], q[3]), c = Math.Cos(a), s = Math.Sin(a); bool ote = 1 - 2 * (q[0] * q[0] + q[2] * q[2]) < 0.975;   // plus de 13 degrés
                for (int i = -4; i <= 4 && !ote; i++) for (int k = -1; k <= 1 && !ote; k++)
                { double u = i * 0.6, v = k * 1.05, x = m.X + u * c + v * s, z = m.Z - u * s + v * c; ote = murs.Any(h => { double dx = x - h[0], dz = z - h[1]; return Math.Abs(dx * h[2] - dz * h[3]) < h[4] && Math.Abs(dx * h[3] + dz * h[2]) < h[5]; }); }
                if (ote) { otees.Add(m.A); voitures++; }
            }
        }

        // ---- ce qui était posé dans la tranchée remonte avec elle
        int montes = 0, ranges = 0, arbres = 0; if (ouvre >= 0)
        {
            using var w = new FileStream(json + ".tmp", FileMode.Create); int fait = 0;
            foreach (var m in poses)
            {
                bool ote = otees.Contains(m.A); if (ote || m.Arbre && Ou(m.X, m.Z, out _, out _, out double tronc) && tronc < 1.5)
                {   // un tronc collé à la route : il s'en va, avec la virgule qui le suit
                    int v = m.B; while (v < st.Length && st[v] <= 32) v++; if (st[v] == ',') { w.Write(st, fait, m.A - fait); fait = v + 1; if (!ote) arbres++; continue; }
                    if (ote)
                    {   // la dernière de la liste : c'est la virgule d'avant qui part
                        int u = m.A - 1; while (u > 0 && st[u] <= 32) u--; if (st[u] == ',') { w.Write(st, fait, m.A - fait); w.Position -= m.A - u; w.SetLength(w.Position); fait = m.B; continue; } voitures--;
                    }
                }
                if (m.Panneau && Ou(m.X, m.Z, out int sp, out int cp, out double dans) && dans < 0.5)
                {   // au bord : 0,9 m au-delà, à la même hauteur sur la route
                    double d = 0.9 - dans, sg = cp == 0 ? -1 : 1; var q = Lire((m.A, m.B)); var t0 = q["transform"]["position"]; t0[0] = Math.Round(m.X + T[sp][0] * sg * d, 3); t0[2] = Math.Round(m.Z + T[sp][1] * sg * d, 3);
                    double sol0 = Haut(pt, m.X + T[sp][0] * sg * d, m.Z + T[sp][1] * sg * d), avant = Haut(vieux, m.X, m.Z); if (!double.IsNaN(sol0) && !double.IsNaN(avant)) t0[1] = Math.Round(m.Y + sol0 - avant, 3);
                    w.Write(st, fait, m.A - fait); var u = Encoding.UTF8.GetBytes(q.ToJsonString()); w.Write(u, 0, u.Length); fait = m.B; ranges++; continue;
                }
                if (!m.Bouge || !Ou(m.X, m.Z, out _, out _, out double hors) || hors < 0.05) continue; double y0 = Haut(vieux, m.X, m.Z), a = Haut(pt, m.X, m.Z) - y0;
                if (double.IsNaN(a) || Math.Abs(a) < 0.05 || m.Y > y0 + 0.7 || m.Y < y0 - 1.5) continue;   // pas posé sur ce sol-là
                var n = Lire((m.A, m.B)); n["transform"]["position"][1] = Math.Round(m.Y + a, 3); w.Write(st, fait, m.A - fait); var t = Encoding.UTF8.GetBytes(n.ToJsonString()); w.Write(t, 0, t.Length); fait = m.B; montes++;
            }
            w.Write(st, fait, st.Length - fait);
        }
        bool bouge = false; for (int i = 0; i < 3 * np && !bouge; i++) bouge = pt[i] != vieux[i];
        if (bouge || rendus > 0)
        {   // les sommets à leur place, les listes changées à la suite
            Buffer.BlockCopy(pt, 0, o_, po, 12 * np); int bin = o_.Length - debut; var suite = new MemoryStream(); suite.Write(o_, debut, bin); while (suite.Length % 4 != 0) suite.WriteByte(0);
            if (rendus > 0) for (int p = 0; p < idx.Count; p++)
            {
                if (p != sol && !routes.Contains(nom[p])) continue; var b = new byte[4 * idx[p].Length]; Buffer.BlockCopy(idx[p], 0, b, 0, b.Length);
                tete["bufferViews"].AsArray().Add(new JsonObject { ["buffer"] = 0, ["byteOffset"] = (int)suite.Length, ["byteLength"] = b.Length, ["target"] = 34963 });
                tete["accessors"].AsArray().Add(new JsonObject { ["bufferView"] = tete["bufferViews"].AsArray().Count - 1, ["componentType"] = 5125, ["count"] = idx[p].Length, ["type"] = "SCALAR", ["min"] = new JsonArray(idx[p].Min()), ["max"] = new JsonArray(idx[p].Max()) });
                prims[p]["indices"] = tete["accessors"].AsArray().Count - 1; suite.Write(b, 0, b.Length);
            }
            var pa = tete["accessors"][acc]; foreach (var (cle, f) in new (string, Func<IEnumerable<float>, float>)[] { ("min", x => x.Min()), ("max", x => x.Max()) }) if (pa[cle] != null) pa[cle] = new JsonArray(Enumerable.Range(0, 3).Select(k => (JsonNode)f(Enumerable.Range(0, np).Select(i => pt[3 * i + k]))).ToArray());
            tete["buffers"][0]["byteLength"] = (int)suite.Length; var j = Encoding.UTF8.GetBytes(tete.ToJsonString()); int nj = (j.Length + 3) / 4 * 4;
            using (var w = new BinaryWriter(new FileStream(glb + ".tmp", FileMode.Create))) { w.Write(0x46546C67); w.Write(2); w.Write((int)(28 + nj + suite.Length)); w.Write(nj); w.Write(0x4E4F534A); w.Write(j); for (int k = j.Length; k < nj; k++) w.Write((byte)' '); w.Write((int)suite.Length); w.Write(0x4E4942); w.Write(suite.ToArray()); }
        }
        File.WriteAllText(marque, "fait"); if (File.Exists(glb + ".tmp")) File.Move(glb + ".tmp", glb, true); if (File.Exists(json + ".tmp")) File.Move(json + ".tmp", json, true);
        string route_ = $"{droits} points de la chaussée remis à plat ({ecartPire:0.0} m au plus)"; if (final) return new[] { "contrôle : " + route_ + $", {leves} points du bas-côté repris ({pire:0.0} m)" };
        return new[] { $"talus : {route_}, tranchées comblées ({leves} points, {pire:0.0} m au plus, {montes} objets remontés), asphalte en trop retiré ({rendus} triangles), {ranges} panneaux ou personnes rangés au bord, {arbres} arbres collés à la route enlevés, {voitures} voitures garées dans un mur ou de travers enlevées" };
    }
}
'@
}
[RapideTalus]::Appliquer((Resolve-Path $Ir).Path, [bool]$Fin) | ForEach-Object { Write-Host $_ }
