// FoxBatch: bake every gani in an MGSV .mtar onto a model's skeleton and write one FBX per clip,
// using FoxBrowser's own libraries (same call chain as FoxBrowser's GUI "Rip for blender" export).
// Only calls FoxBrowser's public classes; contains no FoxBrowser code. See README.md.
using System.Globalization;
using System.Text;
using FoxBrowser.Interop;
using FoxBrowser.Models.Anim;
using FoxBrowser.Models.Export;
using FoxBrowser.Models.Export.Fbx;
using FoxBrowser.Models.Fmdl;

static class FoxBatch
{
    static int Main(string[] argv)
    {
        var a = ParseArgs(argv);
        if (!a.ContainsKey("model") || !a.ContainsKey("mtar"))
        {
            Console.Error.WriteLine("usage: FoxBatch --model <x.fmdl> --mtar <x.mtar> [--frig <x.frig>] [--frdv <x.frdv>] [--out <dir>]\n" +
                                    "                [--probe] [--no-mesh] [--skip-existing] [--from N] [--to M] [--only <name-substring>]");
            return 2;
        }
        try { FoxDictionaries.UseDefault(); }
        catch (Exception e) { Console.Error.WriteLine("warning: dictionaries not loaded: " + e.Message); }

        var model = FmdlFile.Parse(File.ReadAllBytes(a["model"]));
        var boneNameIndex = model.Bones.Select(b => b.NameIndex).ToList();
        var boneHashes = model.Bones.Where(b => b.NameIndex >= 0 && b.NameIndex < model.Names.Count)
                                    .Select(b => (uint)(model.Names[b.NameIndex] & 0xFFFFFFFFu)).ToHashSet();
        FrigFile? frig = a.TryGetValue("frig", out var fp) ? FrigFile.TryParse(File.ReadAllBytes(fp)) : null;
        IReadOnlyList<FrdvFile.Op>? help = a.TryGetValue("frdv", out var hp) ? FrdvFile.TryParse(File.ReadAllBytes(hp))?.Operators : null;
        var set = MtarAnimSet.Load(File.ReadAllBytes(a["mtar"]));
        string mtarName = Path.GetFileNameWithoutExtension(a["mtar"]);

        Console.WriteLine($"model: {model.Bones.Count} bones, {model.Meshes.Count} meshes");
        Console.WriteLine(frig == null ? "frig: none" :
            $"frig: {frig.RigUnitCount} units, {frig.Bones.Count} bones, {frig.Bones.Count(b => boneHashes.Contains(b.NameHash32))} match this skeleton");
        Console.WriteLine($"help bones: {help?.Count ?? 0} ops");
        Console.WriteLine($"mtar {mtarName}: {set.Entries.Count} ganis (v2={set.IsV2})");

        if (a.TryGetValue("dumptracks", out var dt))
        {
            var g = set.Entries[int.Parse(dt)].Animation.Value;
            Console.WriteLine($"gani {set.Entries[int.Parse(dt)].Name}: {g.Tracks.Count} tracks, {g.FrameCount} frames");
            var drv = frig?.ResolveBoneDrives(model.Names, boneNameIndex, g.Tracks.Count, out _);
            if (drv != null) foreach (var kv in drv.Take(6)) Console.WriteLine($"  drive bone {kv.Key} -> {kv.Value}");
            for (int ti = 0; ti < g.Tracks.Count; ti++)
            {
                var tr = g.Tracks[ti];
                string pos = "";
                if (tr.TrySamplePos(0, out var p0) && tr.TrySamplePos(g.FrameCount - 1, out var p1)) pos = $" pos0={p0} posEnd={p1} d={(p1 - p0).Length():0.###}";
                string ch = string.Join(" ", tr.Channels.Select(c => (c.IsRot ? "R" : "V") + (c.IsRot ? "" : $"[{c.SampleVec(0)}->{c.SampleVec(g.FrameCount - 1)}]")));
                Console.WriteLine($"  t{ti} hash={tr.NameHash32:x8} static={tr.IsStatic} rotKeys={tr.Rot.Count} posKeys={tr.Pos.Count}{pos} ch: {ch}");
            }
            return 0;
        }

        bool probe = a.ContainsKey("probe"), noMesh = a.ContainsKey("no-mesh"), skip = a.ContainsKey("skip-existing");
        int from = a.TryGetValue("from", out var f) ? int.Parse(f) : 0;
        int to = a.TryGetValue("to", out var t) ? int.Parse(t) : set.Entries.Count - 1;
        string? only = a.TryGetValue("only", out var o) ? o : null;
        string outRoot = a.TryGetValue("out", out var od) ? od : Path.Combine(Environment.CurrentDirectory, "out");
        string fbxDir = Path.Combine(outRoot, "fbx", mtarName);
        string manifest = Path.Combine(outRoot, "manifest.csv");
        if (!probe)
        {
            Directory.CreateDirectory(fbxDir);
            if (!File.Exists(manifest))
                File.WriteAllText(manifest, "mtar,index,gani_name,gani_hash,frames,fps,direct_match,rig_match,bones_moved,root_travel_m,static_posed_bones,fbx_path,status,error\n");
        }

        int ok = 0, bad = 0, skipped = 0;
        for (int i = Math.Max(0, from); i <= Math.Min(to, set.Entries.Count - 1); i++)
        {
            var entry = set.Entries[i];
            string name = Path.GetFileNameWithoutExtension(entry.Name ?? "");
            if (string.IsNullOrEmpty(name)) name = $"{entry.Hash:x16}";
            if (only != null && !name.Contains(only, StringComparison.OrdinalIgnoreCase)) continue;
            string fbxPath = Path.Combine(fbxDir, $"{i:D4}_{Safe(name)}.fbx");
            if (!probe && skip && File.Exists(fbxPath)) { skipped++; continue; }

            int direct = 0, viaRig = 0, moved = 0, frames = 0, staticPosed = 0; float fps = 0, rootTravel = -1;
            string status = "ok", err = "";
            try
            {
                GaniAnimation g = entry.Animation.Value;
                g.ResolveToBones(model.Names, boneNameIndex, out direct);
                IReadOnlyDictionary<int, FrigFile.BoneDrive>? drives = null;
                IReadOnlyList<FrigFile.IkJob>? ik = null;
                if (frig != null)
                {
                    var jobs = frig.ResolveIkJobs(model.Names, boneNameIndex, g.Tracks.Count);
                    if (jobs.Count > 0) ik = jobs;
                    var d = frig.ResolveBoneDrives(model.Names, boneNameIndex, g.Tracks.Count, out viaRig);
                    if (viaRig > direct) drives = d;
                }
                if (Math.Max(direct, viaRig) == 0) { status = "skipped_incompatible"; err = "no bone matches"; }
                else if (!probe)
                {
                    // Single-frame clips are static poses. Blender's FBX importer drops a one-key animation,
                    // so bake them as two identical frames (a held pose). The manifest keeps the real count in 'frames'.
                    int realFrames = g.FrameCount;
                    if (g.FrameCount < 2) g.FrameCount = 2;
                    var scene = ExportScene.Build(model, name);
                    if (noMesh) scene.Meshes.Clear();
                    scene.Clip = ExportBake.FromGani(model, g, "take", drives, ik, frig, help);
                    frames = scene.Clip.FrameCount; fps = scene.Clip.Fps;
                    moved = CountMoved(scene.Clip);
                    staticPosed = ForceStaticKeys(scene);
                    File.WriteAllBytes(fbxPath, FbxExporter.Export(scene));
                    // Root motion: FoxBrowser's bake leaves out the gani's root trajectory track (it drives no model bone).
                    // Write it beside the FBX (relative to frame 0, Fox Y-up metres) for the Blender step to key onto [Root].
                    rootTravel = WriteRootMotion(g, drives, frames, Path.ChangeExtension(fbxPath, ".root.json"));
                    frames = realFrames;
                }
                else frames = g.FrameCount;
            }
            catch (Exception e) { status = "error"; err = e.GetType().Name + ": " + e.Message; }

            if (status == "ok") ok++; else bad++;
            string line = string.Join(",", Q(mtarName), i, Q(name), $"0x{entry.Hash:x16}", frames,
                fps.ToString("0.###", CultureInfo.InvariantCulture), direct, viaRig, moved,
                rootTravel.ToString("0.###", CultureInfo.InvariantCulture), staticPosed,
                Q(status == "ok" && !probe ? fbxPath : ""), Q(status), Q(err));
            if (probe) Console.WriteLine(line);
            else File.AppendAllText(manifest, line + "\n");
            if (!probe && (ok + bad) % 25 == 0) Console.WriteLine($"  {ok + bad} done ({ok} ok, {bad} not)");
        }
        Console.WriteLine($"finished: {ok} ok, {bad} skipped/error, {skipped} already existed");
        return 0;
    }

    // The root trajectory is the gani track no model bone is driven from (track 0 in player clips).
    // Output per frame: [tx,ty,tz, qx,qy,qz,qw] of the root relative to frame 0: Rrel = R0^-1 * R(f), Trel = R0^-1 * (P(f) - P0).
    static float WriteRootMotion(GaniAnimation g, IReadOnlyDictionary<int, FrigFile.BoneDrive>? drives, int frames, string path)
    {
        var used = drives?.Values.Select(d => d.Track).ToHashSet() ?? new HashSet<int>();
        int rt = Enumerable.Range(0, g.Tracks.Count).FirstOrDefault(t => !used.Contains(t) && g.Tracks[t].HasPos, -1);
        if (rt < 0) { File.WriteAllText(path, "{\"track\":-1,\"frames\":[]}"); return 0; }
        var tr = g.Tracks[rt];
        System.Numerics.Vector3 P(int f) => tr.TrySamplePos(f, out var p) ? p : System.Numerics.Vector3.Zero;
        System.Numerics.Quaternion R(int f) => tr.HasRot ? System.Numerics.Quaternion.Normalize(tr.SampleRot(f)) : System.Numerics.Quaternion.Identity;
        var p0 = P(0); var r0inv = System.Numerics.Quaternion.Inverse(R(0));
        var sb = new StringBuilder();
        sb.Append($"{{\"track\":{rt},\"hash32\":\"{tr.NameHash32:x8}\",\"space\":\"fox_yup_metres_relative_to_frame0\",\"frames\":[");
        float travel = 0;
        for (int f = 0; f < frames; f++)
        {
            var t = System.Numerics.Vector3.Transform(P(f) - p0, r0inv);
            var q = System.Numerics.Quaternion.Normalize(r0inv * R(f));
            travel = t.Length();
            if (f > 0) sb.Append(',');
            sb.Append(string.Format(CultureInfo.InvariantCulture, "[{0:R},{1:R},{2:R},{3:R},{4:R},{5:R},{6:R}]", t.X, t.Y, t.Z, q.X, q.Y, q.Z, q.W));
        }
        sb.Append("]}");
        File.WriteAllText(path, sb.ToString());
        return travel;
    }

    // FoxBrowser's FBX writer (FbxAnim.Moves) skips any channel whose value never changes by more than 1e-5,
    // and unkeyed bones fall back to bind translation + ZERO rotation. A bone HELD at a non-rest value for a whole
    // clip (e.g. curled fingers, or every bone of a single-frame pose) would be lost. Nudge the last frame of every
    // constant channel by 2e-5 (degrees / metres: invisible) so the writer keys it at its real value.
    // Returns how many bones were held away from the rest pose (the ones that would have been wrong).
    static int ForceStaticKeys(ExportScene s)
    {
        var c = s.Clip!; int posed = 0;
        for (int b = 0; b < c.RotationEuler.Length; b++)
        {
            bool wrong = false;
            var r = c.RotationEuler[b];
            if (r.Length > 1 && !Changes(r)) { wrong |= r[0].Length() > 0.01f; r[^1].X += 2e-5f; }
            var t = b < c.Translation.Length ? c.Translation[b] : null;
            if (t != null && t.Length > 1 && !Changes(t))
            {
                if (b < s.Bones.Count) wrong |= (t[0] - s.Bones[b].Local).Length() > 1e-4f;
                t[^1].X += 2e-5f;
            }
            if (wrong) posed++;
        }
        return posed;
    }

    static bool Changes(System.Numerics.Vector3[] v)
    {
        for (int i = 1; i < v.Length; i++)
            if (Math.Abs(v[i].X - v[0].X) > 1e-5f || Math.Abs(v[i].Y - v[0].Y) > 1e-5f || Math.Abs(v[i].Z - v[0].Z) > 1e-5f) return true;
        return false;
    }

    static int CountMoved(ExportClip c)
    {
        int n = 0;
        for (int b = 0; b < c.RotationEuler.Length; b++)
        {
            var r = c.RotationEuler[b]; var tr = b < c.Translation.Length ? c.Translation[b] : Array.Empty<System.Numerics.Vector3>();
            bool m = false;
            for (int k = 1; k < r.Length && !m; k++) m = (r[k] - r[0]).Length() > 0.001f;
            for (int k = 1; k < tr.Length && !m; k++) m = (tr[k] - tr[0]).Length() > 0.0001f;
            if (m) n++;
        }
        return n;
    }

    static string Safe(string s) { foreach (var ch in Path.GetInvalidFileNameChars()) s = s.Replace(ch, '_'); return s; }
    static string Q(string s) => "\"" + s.Replace("\"", "\"\"") + "\"";

    static Dictionary<string, string> ParseArgs(string[] v)
    {
        var d = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        for (int i = 0; i < v.Length; i++)
        {
            if (!v[i].StartsWith("--")) continue;
            string k = v[i][2..];
            if (i + 1 < v.Length && !v[i + 1].StartsWith("--")) d[k] = v[++i]; else d[k] = "true";
        }
        return d;
    }
}
