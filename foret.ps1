# Les vraies essences d'arbres (mode simple, pack français). Appelé par lignes.ps1 avant la fabrication du mod. L'appli prend
# pour un conifère tout arbre haut et étroit, et la plupart de ses feuillus sont des bouleaux. Ici, chaque arbre prend
# l'essence du bois où il est, d'après la carte des forêts de l'IGN (BD Forêt V2), à la même place et à la même hauteur.
# Ce qui a changé est noté dans foret.txt : relancer sans regénérer repart toujours de l'origine. Les arbres plantés à la
# main ne changent pas. Dimensions des arbres du jeu : ACR Map Generator (icq4ever, licence MIT).
param([Parameter(Mandatory)][string]$Ir, $Edits, [double[]]$Calage, [int]$Niveau = 0)
$ErrorActionPreference = 'Stop'
if (-not ('RapideForet' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

public static class RapideForet
{
    // nom, chemin, hauteur, demi-largeurs
    const string Jeu = @"Blackmaple01 /Game/Foliage/Trees/Blackmaple/SM_Blackmaple01 19.7 7.1 6.5
Blackmaple02 /Game/Foliage/Trees/Blackmaple/SM_Blackmaple02 12.9 6.2 6.6
Blackmaple03 /Game/Foliage/Trees/Blackmaple/SM_Blackmaple03 13.1 7.5 7.0
Blackmaple06 /Game/Foliage/Trees/Blackmaple/SM_Blackmaple06 22.1 9.8 9.9
BlackmapleMonteCarlo01 /Game/Foliage/Trees/BlackmapleMonteCarlo/SM_BlackmapleMonteCarlo01 19.7 7.1 6.5
BlackmapleMonteCarlo02 /Game/Foliage/Trees/BlackmapleMonteCarlo/SM_BlackmapleMonteCarlo02 12.9 6.2 6.6
BlackmapleMonteCarlo03 /Game/Foliage/Trees/BlackmapleMonteCarlo/SM_BlackmapleMonteCarlo03 13.1 7.5 7.0
Blackpine01 /Game/Foliage/Trees/Blackpine/SM_Blackpine01 19.7 4.0 4.4
Blackpine02 /Game/Foliage/Trees/Blackpine/SM_Blackpine02 18.8 4.4 4.4
Blackpine03 /Game/Foliage/Trees/Blackpine/SM_Blackpine03 15.4 5.0 4.7
Blackpine04 /Game/Foliage/Trees/Blackpine/SM_Blackpine04 8.7 3.5 3.7
Blackpine05 /Game/Foliage/Trees/Blackpine/SM_Blackpine05 7.0 4.2 4.0
Blackpine06 /Game/Foliage/Trees/Blackpine/SM_Blackpine06 18.4 3.8 4.1
Blackpine07 /Game/Foliage/Trees/Blackpine/SM_Blackpine07 2.0 1.2 1.1
Blackpine08 /Game/Foliage/Trees/Blackpine/SM_Blackpine08 2.9 1.3 1.5
Blackpine09 /Game/Foliage/Trees/Blackpine/SM_Blackpine09 18.7 3.0 3.0
Blackpine10 /Game/Foliage/Trees/Blackpine/SM_Blackpine10 22.6 2.9 2.6
BlackpineMonteCarlo01 /Game/Foliage/Trees/BlackpineMonteCarlo/SM_BlackpineMonteCarlo01 19.7 4.0 4.4
BlackpineMonteCarlo02 /Game/Foliage/Trees/BlackpineMonteCarlo/SM_BlackpineMonteCarlo02 18.8 4.3 4.3
BlackpineMonteCarlo03 /Game/Foliage/Trees/BlackpineMonteCarlo/SM_BlackpineMonteCarlo03 15.4 5.0 4.7
BlackpineMonteCarlo04 /Game/Foliage/Trees/BlackpineMonteCarlo/SM_BlackpineMonteCarlo04 9.0 3.9 3.7
BlackpineMonteCarlo05 /Game/Foliage/Trees/BlackpineMonteCarlo/SM_BlackpineMonteCarlo05 7.2 4.2 4.0
BlackpineMonteCarlo06 /Game/Foliage/Trees/BlackpineMonteCarlo/SM_BlackpineMonteCarlo06 18.4 3.8 4.1
BlackpineMonteCarlo07 /Game/Foliage/Trees/BlackpineMonteCarlo/SM_BlackpineMonteCarlo07 2.0 1.2 1.1
BlackpineMonteCarlo08 /Game/Foliage/Trees/BlackpineMonteCarlo/SM_BlackpineMonteCarlo08 2.9 1.3 1.5
BlackpineMonteCarlo09 /Game/Foliage/Trees/BlackpineMonteCarlo/SM_BlackpineMonteCarlo09 18.7 3.0 3.0
BlackpineMonteCarlo11 /Game/Foliage/Trees/BlackpineMonteCarlo/SM_BlackpineMonteCarlo11 3.9 1.2 1.3
BlackpineMonteCarlo12 /Game/Foliage/Trees/BlackpineMonteCarlo/SM_BlackpineMonteCarlo12 15.3 4.7 5.1
CypressWildMonteCarlo04 /Game/Foliage/Trees/CypressWildMonteCarlo/SM_CypressWildMonteCarlo04 18.2 3.9 4.0
CypressWildMonteCarlo05 /Game/Foliage/Trees/CypressWildMonteCarlo/SM_CypressWildMonteCarlo05 4.9 2.5 2.8
Larch01 /Game/Foliage/Trees/Larch/SM_Larch01 20.4 6.3 6.0
Larch02 /Game/Foliage/Trees/Larch/SM_Larch02 18.8 3.8 3.8
Larch03 /Game/Foliage/Trees/Larch/SM_Larch03 2.1 0.9 0.9
Larch04 /Game/Foliage/Trees/Larch/SM_Larch04 3.5 1.4 1.6
Larch05 /Game/Foliage/Trees/Larch/SM_Larch05 20.9 4.2 4.3
Larch06 /Game/Foliage/Trees/Larch/SM_Larch06 20.5 4.6 4.2
LarchWales01 /Game/Foliage/Trees/LarchWales/SM_LarchWales01 20.4 6.3 6.0
Silverbirch01 /Game/Foliage/Trees/Silverbirch/SM_Silverbirch01 18.2 5.7 5.3
Silverbirch02 /Game/Foliage/Trees/Silverbirch/SM_Silverbirch02 18.2 8.3 8.6
Silverbirch03 /Game/Foliage/Trees/Silverbirch/SM_Silverbirch03 17.0 6.0 5.7
Silverbirch04 /Game/Foliage/Trees/Silverbirch/SM_Silverbirch04 4.1 2.7 2.7
Silverbirch06 /Game/Foliage/Trees/Silverbirch/SM_Silverbirch06 18.1 8.5 8.6
Silverbirch08 /Game/Foliage/Trees/Silverbirch/SM_Silverbirch08 2.8 1.1 1.1
Silverbirch11 /Game/Foliage/Trees/Silverbirch/SM_Silverbirch11 10.2 2.7 2.3
Silverbirch12 /Game/Foliage/Trees/Silverbirch/SM_Silverbirch12 18.1 3.6 4.1
Silverbirch13 /Game/Foliage/Trees/Silverbirch/SM_Silverbirch13 18.8 6.3 6.1
Silverbirch14 /Game/Foliage/Trees/Silverbirch/SM_Silverbirch14 15.8 6.2 6.9
SilverbirchWales08 /Game/Foliage/Trees/SilverbirchWales/SM_SilverbirchWales08 2.8 1.1 1.1
Spruce01 /Game/Foliage/Trees/Spruce/SM_Spruce01 22.5 4.3 4.6
Spruce02 /Game/Foliage/Trees/Spruce/SM_Spruce02 18.1 3.1 3.1
Spruce04 /Game/Foliage/Trees/Spruce/SM_Spruce04 3.1 1.9 1.6
Spruce05 /Game/Foliage/Trees/Spruce/SM_Spruce05 19.4 5.1 4.8
Spruce06 /Game/Foliage/Trees/Spruce/SM_Spruce06 11.2 3.5 3.4
Spruce07 /Game/Foliage/Trees/Spruce/SM_Spruce07 3.2 1.3 1.2
Spruce08 /Game/Foliage/Trees/Spruce/SM_Spruce08 6.5 2.3 2.1
SpruceMonteCarlo01 /Game/Foliage/Trees/SpruceMonteCarlo/SM_SpruceMonteCarlo01 22.5 4.3 4.6
SpruceMonteCarlo02 /Game/Foliage/Trees/SpruceMonteCarlo/SM_SpruceMonteCarlo02 18.1 3.1 3.1
SpruceMonteCarlo03 /Game/Foliage/Trees/SpruceMonteCarlo/SM_SpruceMonteCarlo03 18.2 2.6 2.9
SpruceMonteCarlo04 /Game/Foliage/Trees/SpruceMonteCarlo/SM_SpruceMonteCarlo04 3.1 1.9 1.6
SpruceMonteCarlo05 /Game/Foliage/Trees/SpruceMonteCarlo/SM_SpruceMonteCarlo05 19.4 5.1 4.8
SpruceMonteCarlo06 /Game/Foliage/Trees/SpruceMonteCarlo/SM_SpruceMonteCarlo06 11.2 3.5 3.4
SpruceMonteCarlo07 /Game/Foliage/Trees/SpruceMonteCarlo/SM_SpruceMonteCarlo07 3.2 1.3 1.2
SpruceMonteCarlo08 /Game/Foliage/Trees/SpruceMonteCarlo/SM_SpruceMonteCarlo08 6.5 2.3 2.1
SpruceSweden01 /Game/Foliage/Trees/SpruceSweden/SM_SpruceSweden01 22.2 4.3 4.5
SpruceSweden02 /Game/Foliage/Trees/SpruceSweden/SM_SpruceSweden02 18.1 2.9 2.9
SpruceSweden04 /Game/Foliage/Trees/SpruceSweden/SM_SpruceSweden04 3.1 1.8 1.6
SpruceSweden06 /Game/Foliage/Trees/SpruceSweden/SM_SpruceSweden06 11.2 3.7 3.6
SpruceSweden07 /Game/Foliage/Trees/SpruceSweden/SM_SpruceSweden07 2.9 1.4 1.1
SpruceSweden08 /Game/Foliage/Trees/SpruceSweden/SM_SpruceSweden08 6.5 2.2 2.1
SpruceSweden09 /Game/Foliage/Trees/SpruceSweden/SM_SpruceSweden09 18.2 3.0 3.0
SpruceWales01 /Game/Foliage/Trees/SpruceWales/SM_SpruceWales01 22.5 4.3 4.6
SpruceWales02 /Game/Foliage/Trees/SpruceWales/SM_SpruceWales02 18.1 3.1 3.1
SpruceWales03 /Game/Foliage/Trees/SpruceWales/SM_SpruceWales03 18.2 3.2 3.6
SpruceWales04 /Game/Foliage/Trees/SpruceWales/SM_SpruceWales04 3.1 1.9 1.6
SpruceWales05 /Game/Foliage/Trees/SpruceWales/SM_SpruceWales05 19.4 5.1 4.8
SpruceWales06 /Game/Foliage/Trees/SpruceWales/SM_SpruceWales06 11.2 3.6 3.4
SpruceWales07 /Game/Foliage/Trees/SpruceWales/SM_SpruceWales07 3.2 1.3 1.2
SpruceWales08 /Game/Foliage/Trees/SpruceWales/SM_SpruceWales08 6.5 2.3 2.1
SpruceWales09 /Game/Foliage/Trees/SpruceWales/SM_SpruceWales09 18.2 3.0 3.0
AleppoPine01 /Game/Foliage/Trees/AleppoPine/SM_AleppoPine01 10.1 3.5 4.1
AleppoPine02 /Game/Foliage/Trees/AleppoPine/SM_AleppoPine02 15.9 5.2 5.6
AleppoPine03 /Game/Foliage/Trees/AleppoPine/SM_AleppoPine03 7.3 3.0 3.0
AleppoPine04 /Game/Foliage/Trees/AleppoPine/SM_AleppoPine04 14.1 4.9 5.3
AleppoPine05 /Game/Foliage/Trees/AleppoPine/SM_AleppoPine05 9.0 6.3 6.0
AleppoPine06 /Game/Foliage/Trees/AleppoPine/SM_AleppoPine06 8.8 6.5 6.5
AleppoPine07 /Game/Foliage/Trees/AleppoPine/SM_AleppoPine07 3.3 1.5 1.6
AleppoPine08 /Game/Foliage/Trees/AleppoPine/SM_AleppoPine08 2.9 1.0 0.9
AleppoPine09 /Game/Foliage/Trees/AleppoPine/SM_AleppoPine09 6.6 4.0 2.7
AleppoPine10 /Game/Foliage/Trees/AleppoPine/SM_AleppoPine10 4.4 2.6 2.9
AleppoPine11 /Game/Foliage/Trees/AleppoPine/SM_AleppoPine11 13.2 3.1 3.3
AleppoPine14 /Game/Foliage/Trees/AleppoPine/SM_AleppoPine14 10.4 3.1 2.9
AleppoPine15 /Game/Foliage/Trees/AleppoPine/SM_AleppoPine15 13.2 3.5 3.7
Boxthorn01 /Game/Foliage/Trees/Boxthorn/SM_Boxthorn01 3.5 2.0 1.9
Boxthorn02 /Game/Foliage/Trees/Boxthorn/SM_Boxthorn02 5.4 2.8 2.5
Boxthorn03 /Game/Foliage/Trees/Boxthorn/SM_Boxthorn03 4.2 4.2 4.3
Cypress01 /Game/Foliage/Trees/Cypress/SM_Cypress01 4.8 0.8 0.8
Cypress02 /Game/Foliage/Trees/Cypress/SM_Cypress02 7.7 0.8 0.8
Cypress03 /Game/Foliage/Trees/Cypress/SM_Cypress03 5.3 2.0 2.0
Cypress04 /Game/Foliage/Trees/Cypress/SM_Cypress04 6.1 2.3 2.5
Fig01 /Game/Foliage/Trees/Fig/SM_Fig01 8.9 5.1 4.6
Fig02 /Game/Foliage/Trees/Fig/SM_Fig02 8.5 4.6 4.6
Olivetree01 /Game/Foliage/Trees/Olivetree/SM_Olivetree01 12.4 7.9 8.2
Olivetree02 /Game/Foliage/Trees/Olivetree/SM_Olivetree02 12.2 7.5 9.3
Olivetree03 /Game/Foliage/Trees/Olivetree/SM_Olivetree03 9.7 5.4 4.8
Smoketree01 /Game/Foliage/Trees/Smoketree/SM_Smoketree01 7.3 3.5 3.3
Smoketree04 /Game/Foliage/Trees/Smoketree/SM_Smoketree04 7.3 3.4 3.3
Smoketree06 /Game/Foliage/Trees/Smoketree/SM_Smoketree06 10.3 4.2 4.3";
    class Arbre { public string Nom, Chemin; public double H, Large; }
    static readonly Dictionary<string, Arbre> Arbres = Jeu.Split('\n').Select(l => l.Trim().Split(' '))
        .Select(v => new Arbre { Nom = v[0], Chemin = v[1], H = N(v[2]), Large = Math.Max(N(v[3]), N(v[4])) }).ToDictionary(a => a.Nom.ToLowerInvariant());
    static double N(string s) => double.Parse(s, CultureInfo.InvariantCulture);
    static double D(JsonNode n) => n.GetValue<double>();
    static double[] P(JsonNode n) => n.AsArray().Select(D).ToArray();
    static Arbre[] Lot(params string[] noms) => noms.Select(n => Arbres[n.ToLowerInvariant()]).ToArray();

    static readonly Arbre[] Feuillus = Lot("Blackmaple01", "Blackmaple02", "Blackmaple03", "Blackmaple06", "Silverbirch04"),
        Bouleaux = Lot("Silverbirch01", "Silverbirch03", "Silverbirch13", "Silverbirch14", "Silverbirch11", "Silverbirch04"),
        FeuillusSud = Lot("BlackmapleMonteCarlo01", "BlackmapleMonteCarlo02", "BlackmapleMonteCarlo03", "Smoketree01", "Smoketree06"),
        Epiceas = Lot("Spruce01", "Spruce02", "Spruce05", "Spruce06", "Spruce08", "SpruceMonteCarlo03"),
        Pins = Lot("Blackpine01", "Blackpine03", "Blackpine04", "Blackpine05", "Blackpine06", "Blackpine08", "Blackpine09", "Blackpine10"),
        Melezes = Lot("Larch01", "Larch02", "Larch04", "Larch05", "Larch06"),
        PinsAlep = Lot("AleppoPine01", "AleppoPine02", "AleppoPine03", "AleppoPine04", "AleppoPine05", "AleppoPine07", "AleppoPine11", "AleppoPine14", "AleppoPine15");

    // un bois : son essence (1 feuillus, 2 sapins et douglas, 3 pins, 4 mélèzes, 5 mélangé, 6 pins du Midi) et ses contours
    class Bois { public int Essence; public List<double[][]> Tours = new List<double[][]>(); public double X0 = 1e9, X1 = -1e9, Z0 = 1e9, Z1 = -1e9;
        public bool Dedans(double x, double z)
        {
            if (x < X0 || x > X1 || z < Z0 || z > Z1) return false;
            bool d = false;
            foreach (var t in Tours)
                for (int i = 0, j = t.Length - 1; i < t.Length; j = i++)
                    if ((t[i][1] > z) != (t[j][1] > z) && x < (t[j][0] - t[i][0]) * (z - t[i][1]) / (t[j][1] - t[i][1]) + t[i][0]) d = !d;
            return d;
        } }

    static double Hasard(double x, double z, double k)
    {   // toujours pareil au même endroit
        double h = Math.Sin(x * 12.9898 + z * 78.233 + k * 37.719) * 43758.5453; return h - Math.Floor(h);
    }
    static double[] Metres(double lon, double lat, double[] c)
    {   // comme lignes.ps1 : lon, lat -> mètres est, nord depuis le départ, puis dans le repère du fichier
        const double A = 6378137, E2 = 0.00669438;
        double f = (lat + c[1]) / 2 * Math.PI / 180, w = 1 - E2 * Math.Sin(f) * Math.Sin(f);
        double e = (lon - c[0]) * Math.PI / 180 * A / Math.Sqrt(w) * Math.Cos(f), n = (lat - c[1]) * Math.PI / 180 * A * (1 - E2) / Math.Pow(w, 1.5);
        return new[] { c[2] + c[5] * (e * Math.Cos(c[4]) - n * Math.Sin(c[4])), c[3] - c[5] * (e * Math.Sin(c[4]) + n * Math.Cos(c[4])) };
    }

    // les arbres plantés à la main ; ceux que le mode simple ajoute pour épaissir (leurs nombres finissent par 3) suivent le bois
    static HashSet<(int, int)> Plantes(string dir, double[] calage)
    {
        var r = new HashSet<(int, int)>(); string sd = Path.GetDirectoryName(Path.GetDirectoryName(dir.TrimEnd('/', '\\'))), toml = Path.Combine(sd, Path.GetFileName(sd) + ".toml");
        if (!File.Exists(toml)) return r;
        var t = System.Text.RegularExpressions.Regex.Match(File.ReadAllText(toml), @"(?ms)^\[planting\](.*?)(^\[|\z)").Groups[1].Value;
        foreach (System.Text.RegularExpressions.Match m in System.Text.RegularExpressions.Regex.Matches(t, @"at = \[(-?[\d.]+), (-?[\d.]+)\][^}]*?height = ([\d.]+)"))
        {
            double lon = N(m.Groups[1].Value), lat = N(m.Groups[2].Value), h = N(m.Groups[3].Value);
            bool Trois(double v) => Math.Abs((long)Math.Round(v)) % 10 == 3;
            if (Trois(lon * 1e7) && Trois(lat * 1e7) && Trois(h * 10)) continue;
            var q = Metres(lon, lat, calage);
            for (int i = -1; i <= 1; i++) for (int k = -1; k <= 1; k++) r.Add(((int)Math.Floor(q[0] / 2) + i, (int)Math.Floor(q[1] / 2) + k));
        }
        return r;
    }

    public static string[] Appliquer(string dir, double[][] choix, double[] calage)
    {
        string json = Path.Combine(dir, "stage.json"), marque = Path.Combine(dir, "foret.txt");
        bool actif = choix.Length > 1 && choix[0][0] > 0 && calage != null;
        if (!actif && !File.Exists(marque)) return new string[0];
        bool sud = actif && choix[0][1] == 2;
        var bois = new List<Bois>();
        if (actif)
            for (int i = 1; i + 1 < choix.Length;)
            {   // [essence, trou], [reste, centaines], puis les points
                int essence = (int)choix[i][0]; bool trou = choix[i][1] > 0; int n = (int)choix[i + 1][0] + 100 * (int)choix[i + 1][1]; i += 2;
                if (i + n > choix.Length) throw new Exception("la carte des forêts notée est incomplète");
                var tour = Enumerable.Range(i, n).Select(k => Metres(choix[k][0], choix[k][1], calage)).ToArray(); i += n;
                var b = trou && bois.Count > 0 ? bois[^1] : new Bois { Essence = essence }; if (!trou) bois.Add(b);
                b.Tours.Add(tour);
                foreach (var p in tour) { b.X0 = Math.Min(b.X0, p[0]); b.X1 = Math.Max(b.X1, p[0]); b.Z0 = Math.Min(b.Z0, p[1]); b.Z1 = Math.Max(b.Z1, p[1]); }
            }
        var plantes = actif ? Plantes(dir, calage) : new HashSet<(int, int)>();
        var avant = new Dictionary<string, (string T, double S)>();
        if (File.Exists(marque)) foreach (var l in File.ReadLines(marque)) { var v = l.Split('\t'); if (v.Length == 3) avant[v[0]] = (v[1], N(v[2])); }

        byte[] o = File.ReadAllBytes(json);
        (int A, int B) modeles = (-1, -1), route = (-1, -1); int ouvre = -1, ferme = -1; var arbres = new List<(int A, int B)>();
        var lit = new Utf8JsonReader(o); string p1 = null, p2 = null;
        while (lit.Read())
        {
            if (lit.TokenType == JsonTokenType.PropertyName) { if (lit.CurrentDepth == 1) { p1 = lit.GetString(); p2 = null; } else if (lit.CurrentDepth == 2) p2 = lit.GetString(); continue; }
            if (lit.CurrentDepth == 1 && p1 == "road_line" && lit.TokenType == JsonTokenType.StartArray) { int a = (int)lit.TokenStartIndex; lit.Skip(); route = (a, (int)lit.BytesConsumed); }
            else if (lit.CurrentDepth == 2 && p1 == "objects" && p2 == "templates" && lit.TokenType == JsonTokenType.StartObject) { int a = (int)lit.TokenStartIndex; lit.Skip(); modeles = (a, (int)lit.BytesConsumed); }
            else if (lit.CurrentDepth == 2 && p1 == "objects" && p2 == "instances" && lit.TokenType == JsonTokenType.StartArray)
            {
                ouvre = (int)lit.TokenStartIndex;
                while (lit.Read() && lit.TokenType != JsonTokenType.EndArray)
                {
                    int a = (int)lit.TokenStartIndex, d = lit.CurrentDepth; bool arbre = false;
                    while (lit.Read() && !(lit.TokenType == JsonTokenType.EndObject && lit.CurrentDepth == d))
                        if (lit.TokenType == JsonTokenType.PropertyName && lit.CurrentDepth == d + 1 && lit.ValueTextEquals("id"))
                        { lit.Read(); string id = lit.GetString(); arbre = id.StartsWith("tree_") || id.StartsWith("far_tree_"); }
                    if (arbre) arbres.Add((a, (int)lit.BytesConsumed));
                }
                ferme = (int)lit.TokenStartIndex;
            }
        }
        if (modeles.A < 0 || ouvre < 0) return new string[0];
        JsonNode Lire((int A, int B) m) => JsonNode.Parse(o.AsSpan(m.A, m.B - m.A));
        var tpl = Lire(modeles).AsObject(); bool neuf = false;

        // la route par cases de 16 m : un arbre tout près ne s'élargit pas
        var cases = new Dictionary<(int, int), List<double[]>>();
        if (route.A >= 0)
            foreach (var q in Lire(route).AsArray().Select(P))
            { var c = ((int)Math.Floor(q[0] / 16), (int)Math.Floor(q[2] / 16)); if (!cases.TryGetValue(c, out var u)) cases[c] = u = new List<double[]>(); u.Add(q); }
        double Route(double x, double z)
        {
            int cx = (int)Math.Floor(x / 16), cz = (int)Math.Floor(z / 16); double m = 16;
            for (int i = -1; i <= 1; i++) for (int k = -1; k <= 1; k++)
                if (cases.TryGetValue((cx + i, cz + k), out var u)) foreach (var q in u) m = Math.Min(m, Math.Sqrt((q[0] - x) * (q[0] - x) + (q[2] - z) * (q[2] - z)));
            return m;
        }

        var notes = new StringBuilder(); var compte = new int[8]; int dansBois = 0;
        string tmp = json + ".tmp";
        using (var w = new FileStream(tmp, FileMode.Create))
        {
            var corps = new MemoryStream(o.Length); int fait = ouvre;
            foreach (var m in arbres)
            {
                var a = Lire(m); string id = (string)a["id"], nom = (string)a["template"]; var tr = a["transform"]; var pos = P(tr["position"]); double s = P(tr["scale"])[0];
                bool change = false;
                if (avant.TryGetValue(id, out var v)) { nom = v.T; s = v.S; change = true; }
                string tete = nom.StartsWith("acrmg_tree_") ? "acrmg_tree_" : nom.StartsWith("acrmg_decor_") ? "acrmg_decor_" : null;
                if (actif && tete != null && Arbres.TryGetValue(nom.Substring(tete.Length), out var ici) && !plantes.Contains(((int)Math.Floor(pos[0] / 2), (int)Math.Floor(pos[2] / 2))))
                {
                    double x = pos[0], z = pos[2], haut = s * ici.H; int e = 0;
                    foreach (var b in bois) if (b.Dedans(x, z)) { e = b.Essence; break; }
                    if (e > 0) dansBois++;
                    string f = ici.Nom; bool pin = f.StartsWith("Blackpine") || f.StartsWith("Spruce") || f.StartsWith("Larch") || f.StartsWith("AleppoPine"), feuillu = f.StartsWith("Silverbirch") || f.StartsWith("Blackmaple");
                    double h1 = Hasard(x, z, 1);
                    if (e == 5) e = pin && h1 < 0.4 ? 2 : 1;
                    Arbre[] lot = null;
                    if (e == 1) lot = pin || !sud ? (sud ? FeuillusSud : h1 < 0.12 ? Bouleaux : Feuillus) : null;
                    else if (e == 2) lot = Epiceas; else if (e == 3) lot = Pins; else if (e == 4) lot = Melezes; else if (e == 6) lot = PinsAlep;
                    else if (pin && !f.StartsWith("AleppoPine") && h1 < 0.9) lot = sud ? FeuillusSud : Feuillus;   // hors des bois, un arbre haut et étroit est presque toujours un feuillu
                    else if (feuillu && !sud) lot = h1 < 0.12 ? Bouleaux : Feuillus;   // haies, champs, jardins
                    if (lot != null)
                    {   // la hauteur la plus proche, une des trois meilleures
                        var c = lot.OrderBy(q => Math.Abs(Math.Log(haut / q.H))).Take(3).ToArray(); int nb = c.Count(q => haut / q.H > 0.5 && haut / q.H < 1.8);
                        var la = nb == 0 ? null : c[Math.Min(nb - 1, (int)(Hasard(x, z, 2) * nb))];
                        if (la != null && la != ici)
                        {
                            double sn = haut / la.H, place = Math.Max(s * ici.Large, Route(x, z) - 5.5);   // 5,5 m : la demi-route la plus large, et de la marge
                            if (la.Large * sn > place) sn = place / la.Large;
                            if (sn * la.H > 0.6 * haut)
                            {
                                string t = tete + la.Nom.ToLowerInvariant();
                                if (!tpl.ContainsKey(t)) { tpl[t] = JsonNode.Parse(tpl[nom].ToJsonString().Replace(nom, t).Replace(ici.Chemin, la.Chemin)); neuf = true; }
                                notes.Append(id).Append('\t').Append(nom).Append('\t').Append(s.ToString("R", CultureInfo.InvariantCulture)).Append('\n');
                                nom = t; s = Math.Round(sn, 4); change = true; compte[lot == Feuillus || lot == FeuillusSud || lot == Bouleaux ? 1 : e]++;
                            }
                        }
                    }
                }
                if (!change) continue;
                a["template"] = nom; tr["scale"] = new JsonArray(s, s, s);
                corps.Write(o, fait, m.A - fait); var oc = Encoding.UTF8.GetBytes(a.ToJsonString()); corps.Write(oc, 0, oc.Length); fait = m.B;
            }
            corps.Write(o, fait, ferme + 1 - fait);
            // les modèles ajoutés restent même quand on revient en arrière : un arbre mis de côté (quantité d'arbres) peut les citer
            var parts = new List<(int A, int B, byte[] T)> { (ouvre, ferme + 1, corps.ToArray()) };
            if (neuf) parts.Add((modeles.A, modeles.B, Encoding.UTF8.GetBytes(tpl.ToJsonString())));
            int la2 = 0; foreach (var (x, y, t) in parts.OrderBy(q => q.A)) { w.Write(o, la2, x - la2); w.Write(t, 0, t.Length); la2 = y; }
            w.Write(o, la2, o.Length - la2);
        }
        if (notes.Length > 0) File.WriteAllText(marque, notes.ToString());
        File.Move(tmp, json, true);
        if (notes.Length == 0) File.Delete(marque);
        if (!actif) return new[] { "arbres : ceux de l'appli" };
        return new[] { $"arbres : {arbres.Count}, dont {dansBois} dans un bois connu de l'IGN ; changés : {compte[1]} feuillus, {compte[2]} sapins et douglas, {compte[3] + compte[6]} pins, {compte[4]} mélèzes" };
    }
}
'@
}
$choix = [double[][]]@(@($Edits) | Where-Object { $_ } | ForEach-Object { , [double[]]$_ })
[RapideForet]::Appliquer((Resolve-Path $Ir).Path, $choix, $Calage) | ForEach-Object { Write-Host $_ }
