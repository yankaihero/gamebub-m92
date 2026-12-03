@echo off
chcp 65001 >nul
set "SCRIPT_PATH=%~f0"
set "OUT_EXT=.m92"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$c=[IO.File]::ReadAllText($env:SCRIPT_PATH,[Text.Encoding]::UTF8); Invoke-Expression $c.Substring($c.IndexOf('#'+'PS_START#'))"
echo.
pause
exit /b %errorlevel%
#PS_START#
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem, System.Xml

Add-Type -ReferencedAssemblies System.IO.Compression, System.IO.Compression.FileSystem, System.Xml -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Text;
using System.Xml;

public static class MraConverter {
    private static readonly uint[] CrcTable = new uint[256];
    static MraConverter() {
        for (uint i = 0; i < 256; i++) {
            uint c = i;
            for (int k = 0; k < 8; k++) c = ((c & 1) != 0) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1);
            CrcTable[i] = c;
        }
    }
    private static string Crc32Hex(byte[] data) {
        uint c = 0xFFFFFFFFu;
        for (int i = 0; i < data.Length; i++) c = CrcTable[(c ^ data[i]) & 0xFF] ^ (c >> 8);
        return (c ^ 0xFFFFFFFFu).ToString("x8");
    }
    private static int ParseInt(string s) {
        string t = s.Trim();
        if (t.StartsWith("0x", StringComparison.OrdinalIgnoreCase)) return Convert.ToInt32(t.Substring(2), 16);
        return int.Parse(t);
    }
    private static byte[] ParseHexBytes(string text) {
        if (string.IsNullOrWhiteSpace(text)) return new byte[0];
        StringBuilder sb = new StringBuilder(text.Length);
        for (int i = 0; i < text.Length; i++) if (!char.IsWhiteSpace(text[i])) sb.Append(text[i]);
        string clean = sb.ToString();
        byte[] res = new byte[clean.Length / 2];
        for (int i = 0; i < res.Length; i++) res[i] = Convert.ToByte(clean.Substring(i * 2, 2), 16);
        return res;
    }
    private static byte[] ReadPart(XmlElement elem, Dictionary<string, byte[]> byCrc, Dictionary<string, byte[]> byName) {
        string name = elem.GetAttribute("name");
        string crc  = elem.GetAttribute("crc");
        byte[] data = null;
        if (!string.IsNullOrEmpty(crc)) {
            string c = crc.Trim().ToLowerInvariant().PadLeft(8, '0');
            byCrc.TryGetValue(c, out data);
        }
        if (data == null && !string.IsNullOrEmpty(name)) {
            string b = Path.GetFileName(name.Trim()).ToLowerInvariant();
            byName.TryGetValue(b, out data);
        }
        if (data == null) {
            if (!string.IsNullOrEmpty(name) || !string.IsNullOrEmpty(crc))
                throw new FileNotFoundException("ROM not found in zips (name=" + name + ", crc=" + crc + ")");
            data = ParseHexBytes(elem.InnerText);
        }
        if (elem.HasAttribute("offset")) {
            int off = ParseInt(elem.GetAttribute("offset"));
            int nlen = Math.Max(0, data.Length - off);
            byte[] tmp = new byte[nlen];
            Array.Copy(data, off, tmp, 0, nlen);
            data = tmp;
        }
        if (elem.HasAttribute("length")) {
            int len = Math.Min(ParseInt(elem.GetAttribute("length")), data.Length);
            byte[] tmp = new byte[len];
            Array.Copy(data, 0, tmp, 0, len);
            data = tmp;
        }
        if (elem.HasAttribute("repeat")) {
            int rep = ParseInt(elem.GetAttribute("repeat"));
            byte[] tmp = new byte[data.Length * rep];
            for (int r = 0; r < rep; r++) Array.Copy(data, 0, tmp, r * data.Length, data.Length);
            data = tmp;
        }
        return data;
    }
    private static byte[] ReadInterleave(XmlElement inter, Dictionary<string, byte[]> byCrc, Dictionary<string, byte[]> byName) {
        int outBits = inter.HasAttribute("output") ? ParseInt(inter.GetAttribute("output")) : 16;
        int width = outBits / 8;
        var parts = new List<Tuple<byte[], int[], int>>();
        int maxWords = 0;
        foreach (XmlNode node in inter.ChildNodes) {
            XmlElement child = node as XmlElement;
            if (child == null || child.Name != "part") continue;
            byte[] raw = ReadPart(child, byCrc, byName);
            string mapStr = child.GetAttribute("map").Trim();
            int[] lanes = new int[width];
            for (int b = 0; b < width; b++) lanes[b] = -1;
            int maxLane = 0;
            for (int b = 0; b < mapStr.Length && b < width; b++) {
                char ch = mapStr[mapStr.Length - 1 - b];
                if (ch != '0') {
                    int idx = Convert.ToInt32(ch.ToString(), 16) - 1;
                    lanes[b] = idx;
                    if (idx + 1 > maxLane) maxLane = idx + 1;
                }
            }
            int step = maxLane > 0 ? maxLane : 1;
            int words = raw.Length / step;
            if (words > maxWords) maxWords = words;
            parts.Add(Tuple.Create(raw, lanes, step));
        }
        byte[] outBuf = new byte[maxWords * width];
        foreach (var p in parts) {
            byte[] raw = p.Item1; int[] lanes = p.Item2; int step = p.Item3;
            int words = raw.Length / step;
            for (int w = 0; w < words; w++) {
                int baseIn = w * step, baseOut = w * width;
                for (int b = 0; b < width; b++) if (lanes[b] >= 0) outBuf[baseOut + b] = raw[baseIn + lanes[b]];
            }
        }
        return outBuf;
    }
    public static void Run(string workDir, string ext) {
        string[] mraFiles = Directory.GetFiles(workDir, "*.mra");
        Array.Sort(mraFiles, StringComparer.OrdinalIgnoreCase);
        if (mraFiles.Length == 0) {
            Console.WriteLine("[!] No .mra files found in: " + workDir);
            return;
        }
        string outDir = Path.Combine(workDir, "rom");
        Directory.CreateDirectory(outDir);
        int ok = 0;
        foreach (string mf in mraFiles) {
            string fname = Path.GetFileName(mf);
            try {
                XmlDocument doc = new XmlDocument();
                doc.Load(mf);
                var romNodes = new List<XmlElement>();
                foreach (XmlNode n in doc.DocumentElement.ChildNodes) {
                    XmlElement e = n as XmlElement;
                    if (e != null && e.Name == "rom") {
                        string idx = e.GetAttribute("index");
                        if (string.IsNullOrEmpty(idx) || idx == "0") romNodes.Add(e);
                    }
                }
                if (romNodes.Count == 0) {
                    Console.WriteLine("[SKIP] " + fname + ": no <rom index='0'> found");
                    continue;
                }
                var buf = new List<byte>();
                foreach (XmlElement rn in romNodes) {
                    var byCrc = new Dictionary<string, byte[]>();
                    var byName = new Dictionary<string, byte[]>();
                    string zipAttr = rn.GetAttribute("zip");
                    if (!string.IsNullOrEmpty(zipAttr)) {
                        foreach (string z in zipAttr.Split('|')) {
                            string zn = z.Trim();
                            if (string.IsNullOrEmpty(zn)) continue;
                            string zp = Path.Combine(workDir, zn);
                            if (!File.Exists(zp)) continue;
                            using (ZipArchive za = ZipFile.OpenRead(zp)) {
                                foreach (ZipArchiveEntry entry in za.Entries) {
                                    if (string.IsNullOrEmpty(entry.Name)) continue;
                                    using (Stream s = entry.Open())
                                    using (MemoryStream ms = new MemoryStream()) {
                                        s.CopyTo(ms);
                                        byte[] bytes = ms.ToArray();
                                        string crcHex = Crc32Hex(bytes);
                                        string bn = entry.Name.ToLowerInvariant();
                                        if (!byCrc.ContainsKey(crcHex)) byCrc[crcHex] = bytes;
                                        if (!byName.ContainsKey(bn)) byName[bn] = bytes;
                                    }
                                }
                            }
                        }
                    }
                    foreach (XmlNode cn in rn.ChildNodes) {
                        XmlElement ce = cn as XmlElement;
                        if (ce == null) continue;
                        if (ce.Name == "part") buf.AddRange(ReadPart(ce, byCrc, byName));
                        else if (ce.Name == "interleave") buf.AddRange(ReadInterleave(ce, byCrc, byName));
                        else if (ce.Name == "patch") {
                            int off = ParseInt(ce.GetAttribute("offset"));
                            byte[] pd = ParseHexBytes(ce.InnerText);
                            for (int i = 0; i < pd.Length; i++) buf[off + i] = pd[i];
                        }
                    }
                }
                string outName = Path.GetFileNameWithoutExtension(mf) + ext;
                File.WriteAllBytes(Path.Combine(outDir, outName), buf.ToArray());
                Console.WriteLine("[OK]   " + fname + " -> rom\\" + outName + " (" + buf.Count + " bytes)");
                ok++;
            } catch (Exception ex) {
                Console.WriteLine("[ERR]  " + fname + ": " + ex.Message);
            }
        }
        Console.WriteLine("\nDone: " + ok + "/" + mraFiles.Length + " converted -> " + outDir);
    }
}
"@

[MraConverter]::Run((Split-Path -Parent $env:SCRIPT_PATH), $env:OUT_EXT)
