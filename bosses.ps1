# Dos d'âne, bosses et sauts posés dans le mode simple (pack français). Appelé par gen-ir-spec.ps1, juste avant la
# fabrication du mod : soulève la route dans collision.glb (le sol physique, qui est aussi celui qu'on voit) et les
# hauteurs de stage.json qui doivent la suivre. Les endroits viennent des notes : « bump caution », « over bump caution »
# et « jump caution », dans cet ordre de mots que seul le mode simple écrit. L'appli refait ces fichiers à chaque génération.
param([Parameter(Mandatory)][string]$Ir)
$ErrorActionPreference = 'Stop'
if (-not ('RapideBosses' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

public static class RapideBosses
{
    class Bosse { public string Nom; public double X, Y, Z, Tx, Tz, Haut, Long, Demi, Fondu; }

    static double D(JsonNode n) => n.GetValue<double>();
    static double[] P(JsonNode n) => n.AsArray().Select(D).ToArray();

    static double Haut(List<Bosse> bosses, double x, double y, double z)
    {
        double h = 0;
        foreach (var b in bosses)
        {
            double dx = x - b.X, dz = z - b.Z;
            double a = Math.Abs(dx * b.Tx + dz * b.Tz), c = Math.Abs(dx * b.Tz - dz * b.Tx);
            // pas l'autre branche d'une épingle, plus haut ou plus bas
            if (a >= b.Long / 2 || c >= b.Demi + b.Fondu || Math.Abs(y - b.Y) > 3) continue;
            double bord = c <= b.Demi ? 1 : 0.5 + 0.5 * Math.Cos(Math.PI * (c - b.Demi) / b.Fondu);
            h = Math.Max(h, b.Haut * (0.5 + 0.5 * Math.Cos(2 * Math.PI * a / b.Long)) * bord);
        }
        return h;
    }

    static List<Bosse> Lire(JsonNode stage)
    {
        var bosses = new List<Bosse>();
        var tokens = stage["pacenotes"]?["tokens"]?.AsArray();
        if (tokens == null) return bosses;
        var gates = stage["gates"].AsArray();
        var dist = gates.Select(g => D(g["distance"])).ToArray();
        var pos = gates.Select(g => P(g["crossing"])).ToArray();
        var ligne = stage["road_line"]?.AsArray().Select(P).ToArray();
        foreach (var t in tokens)
        {
            if ((string)t["kind"] != "note" || t["extras"] == null || t["corner_start_gate"] == null) continue;
            var b = new Bosse();
            switch (string.Join(" ", t["extras"].AsArray().Select(w => (string)w)))
            {
                case "Bump Caution": b.Nom = "dos d'âne"; b.Haut = 0.10; b.Long = 4; b.Fondu = 1; break;
                case "OverBump Caution": b.Nom = "grosse bosse"; b.Haut = 0.30; b.Long = 10; b.Fondu = 2; break;
                case "Jump Caution": b.Nom = "saut"; b.Haut = 0.70; b.Long = 20; b.Fondu = 3.5; break;
                default: continue;
            }
            double m = (D(t["corner_start_gate"]) + D(t["corner_end_gate"])) / 2;
            int i = Array.FindIndex(dist, v => v >= m);
            if (i < 0) i = dist.Length - 1;
            if (i == 0) i = 1;
            double u = Math.Clamp((m - dist[i - 1]) / Math.Max(1e-6, dist[i] - dist[i - 1]), 0, 1);
            double[] p = pos[i - 1], q = pos[i];
            b.X = p[0] + u * (q[0] - p[0]); b.Y = p[1] + u * (q[1] - p[1]); b.Z = p[2] + u * (q[2] - p[2]);
            double tx = q[0] - p[0], tz = q[2] - p[2], large = D(gates[i]["width"]);
            if (ligne != null && ligne.Length > 2)
            {   // la ligne fine de la route : entre deux portes, un virage n'est pas une corde
                int k = 0; double mieux = double.MaxValue;
                for (int n = 0; n < ligne.Length; n++)
                {
                    double d = Math.Pow(ligne[n][0] - b.X, 2) + Math.Pow(ligne[n][2] - b.Z, 2) + Math.Pow(ligne[n][1] - b.Y, 2);
                    if (d < mieux) { mieux = d; k = n; }
                }
                double[] r = ligne[Math.Max(0, k - 2)], s = ligne[Math.Min(ligne.Length - 1, k + 2)];
                b.X = ligne[k][0]; b.Y = ligne[k][1]; b.Z = ligne[k][2];
                tx = s[0] - r[0]; tz = s[2] - r[2];
                if (ligne[k].Length > 3) large = ligne[k][3];
            }
            double l = Math.Max(1e-6, Math.Sqrt(tx * tx + tz * tz));
            b.Tx = tx / l; b.Tz = tz / l; b.Demi = large / 2 + 0.2;
            bosses.Add(b);
        }
        return bosses;
    }

    static void Lever(List<Bosse> bosses, JsonNode point)
    {
        if (point is not JsonArray a || a.Count < 3) return;
        double y = D(a[1]), h = Haut(bosses, D(a[0]), y, D(a[2]));
        if (h > 0) a[1] = Math.Round(y + h, 3);
    }

    static void LeverStage(List<Bosse> bosses, JsonNode s)
    {
        foreach (var liste in new[] { "centreline", "road_line" })
            if (s[liste] is JsonArray pts) foreach (var p in pts) Lever(bosses, p);
        if (s["gates"] is JsonArray gates)
            foreach (var g in gates) foreach (var k in new[] { "crossing", "left", "right" }) Lever(bosses, g[k]);
        if (s["timing"] is JsonArray timing) foreach (var t in timing) Lever(bosses, t["position"]);
    }

    static void Ecrire(string chemin, byte[] octets) { File.WriteAllBytes(chemin + ".tmp", octets); }

    public static string[] Appliquer(string dir)
    {
        string marque = Path.Combine(dir, "bosses.json"), glb = Path.Combine(dir, "collision.glb"), json = Path.Combine(dir, "stage.json");
        if (File.Exists(marque))
        {   // déjà fait sur cette génération ; interrompu en route : ces fichiers ne sont plus sûrs
            if (File.ReadAllText(marque).Contains("\"en cours\"")) throw new Exception("les bosses ont été interrompues en cours d'écriture : cochez Refaire toutes les étapes dans 6 · Générer, puis recommencez");
            return new[] { "bosses : déjà dans cette génération" };
        }
        var stage = JsonNode.Parse(File.ReadAllText(json));
        var bosses = Lire(stage);
        if (bosses.Count == 0) return new string[0];

        // le maillage : un seul tableau de positions (x, y, z en float), partagé par tous les revêtements
        var octets = File.ReadAllBytes(glb);
        if (BitConverter.ToUInt32(octets, 0) != 0x46546C67) throw new Exception("collision.glb illisible");
        int lj = (int)BitConverter.ToUInt32(octets, 12), debut = 20 + lj + 8;
        var tete = JsonNode.Parse(Encoding.UTF8.GetString(octets, 20, lj));
        var acces = new HashSet<int>();
        foreach (var mesh in tete["meshes"].AsArray()) foreach (var prim in mesh["primitives"].AsArray()) acces.Add(prim["attributes"]["POSITION"].GetValue<int>());
        var touches = new int[bosses.Count];
        double sommet = double.MinValue;
        foreach (int a in acces)
        {
            var acc = tete["accessors"][a];
            var vue = tete["bufferViews"][acc["bufferView"].GetValue<int>()];
            int pas = vue["byteStride"]?.GetValue<int>() ?? 12, n = acc["count"].GetValue<int>();
            int o = debut + (vue["byteOffset"]?.GetValue<int>() ?? 0) + (acc["byteOffset"]?.GetValue<int>() ?? 0);
            double max = double.MinValue;
            for (int i = 0; i < n; i++, o += pas)
            {
                float x = BitConverter.ToSingle(octets, o), y = BitConverter.ToSingle(octets, o + 4), z = BitConverter.ToSingle(octets, o + 8);
                double h = Haut(bosses, x, y, z);
                if (h > 0)
                {
                    BitConverter.TryWriteBytes(new Span<byte>(octets, o + 4, 4), (float)(y + h));
                    for (int k = 0; k < bosses.Count; k++)
                        if (Math.Pow(x - bosses[k].X, 2) + Math.Pow(z - bosses[k].Z, 2) < bosses[k].Long * bosses[k].Long) touches[k]++;
                }
                max = Math.Max(max, y + h);
            }
            acc["max"].AsArray()[1] = max;
            sommet = Math.Max(sommet, max);
        }
        for (int k = 0; k < bosses.Count; k++)
            if (touches[k] < 6) throw new Exception($"{bosses[k].Nom} : la route n'a pas été trouvée à cet endroit");

        LeverStage(bosses, stage);
        if (stage["collision"]?["bounds"]?["max"] is JsonArray bm && D(bm[1]) < sommet) bm[1] = sommet;
        var j = Encoding.UTF8.GetBytes(tete.ToJsonString());
        int plein = (j.Length + 3) / 4 * 4;
        using var sortie = new MemoryStream(octets.Length + 64);
        using (var w = new BinaryWriter(sortie, Encoding.UTF8, true))
        {
            int bin = octets.Length - (20 + lj);
            w.Write(0x46546C67u); w.Write(2u); w.Write((uint)(20 + plein + bin));
            w.Write((uint)plein); w.Write(0x4E4F534Au); w.Write(j);
            for (int i = j.Length; i < plein; i++) w.Write((byte)0x20);
            w.Write(octets, 20 + lj, bin);
        }
        var fichiers = new List<string> { glb, json };
        Ecrire(glb, sortie.ToArray());
        Ecrire(json, Encoding.UTF8.GetBytes(stage.ToJsonString()));
        string dv = Path.Combine(dir, "variants");
        if (Directory.Exists(dv))
            foreach (var f in Directory.GetFiles(dv, "stage.json", SearchOption.AllDirectories))
            {
                var v = JsonNode.Parse(File.ReadAllText(f));
                LeverStage(bosses, v);
                Ecrire(f, Encoding.UTF8.GetBytes(v.ToJsonString()));
                fichiers.Add(f);
            }
        File.WriteAllText(marque, "{\"etat\": \"en cours\"}");
        foreach (var f in fichiers) File.Move(f + ".tmp", f, true);
        File.WriteAllText(marque, JsonSerializer.Serialize(new { etat = "fait", bosses = bosses.Select(b => new { b.Nom, b.X, b.Y, b.Z, b.Haut, b.Long }) }));
        return bosses.Select((b, k) => $"bosses : {b.Nom} de {b.Haut * 100:0} cm sur {b.Long:0} m ({touches[k]} points)").ToArray();
    }
}
'@
}
[RapideBosses]::Appliquer((Resolve-Path $Ir).Path) | ForEach-Object { Write-Host $_ }
# en tout dernier : les collines, le bord de la route et les talus
try { & (Join-Path $PSScriptRoot 'details.ps1') -Ir (Resolve-Path $Ir).Path } catch { Write-Host "détails : laissé tel quel ($($_.Exception.Message))" }
