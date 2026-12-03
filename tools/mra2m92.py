#!/usr/bin/env python3
import os
import sys
import zipfile
import zlib
import xml.etree.ElementTree as ET
from pathlib import Path


def parse_int(val: str) -> int:
    return int(val.strip(), 0)


def parse_hex_bytes(text: str) -> bytes:
    if not text:
        return b""
    cleaned = "".join(text.split())
    return bytes.fromhex(cleaned)


class ZipPool:
    def __init__(self, zip_names, search_dirs):
        self.entries_by_crc = {}
        self.entries_by_name = {}
        for zname in zip_names:
            for sdir in search_dirs:
                zpath = Path(sdir) / zname
                if zpath.is_file():
                    with zipfile.ZipFile(zpath, "r") as zf:
                        for info in zf.infolist():
                            if info.is_dir():
                                continue
                            data = zf.read(info.filename)
                            crc_hex = f"{zlib.crc32(data) & 0xffffffff:08x}"
                            base = os.path.basename(info.filename).lower()
                            self.entries_by_crc.setdefault(crc_hex, data)
                            self.entries_by_name.setdefault(base, data)

    def get_rom(self, name: str = None, crc: str = None) -> bytes:
        if crc:
            c = crc.strip().lower().zfill(8)
            if c in self.entries_by_crc:
                return self.entries_by_crc[c]
        if name:
            b = os.path.basename(name.strip()).lower()
            if b in self.entries_by_name:
                return self.entries_by_name[b]
        raise FileNotFoundError(f"ROM not found in zips (name={name}, crc={crc})")


def read_part(part_elem: ET.Element, pool: ZipPool) -> bytes:
    name = part_elem.attrib.get("name")
    crc = part_elem.attrib.get("crc")
    if name or crc:
        data = pool.get_rom(name=name, crc=crc)
    else:
        data = parse_hex_bytes(part_elem.text or "")

    if "offset" in part_elem.attrib:
        off = parse_int(part_elem.attrib["offset"])
        data = data[off:]
    if "length" in part_elem.attrib:
        length = parse_int(part_elem.attrib["length"])
        data = data[:length]
    if "repeat" in part_elem.attrib:
        rep = parse_int(part_elem.attrib["repeat"])
        data = data * rep
    return data


def read_interleave(inter_elem: ET.Element, pool: ZipPool) -> bytes:
    out_bits = parse_int(inter_elem.attrib.get("output", "16"))
    width = out_bits // 8
    parts = []
    max_words = 0

    for child in inter_elem:
        if child.tag != "part":
            continue
        raw = read_part(child, pool)
        map_str = child.attrib.get("map", "").strip()
        # 右起第 b 个字符对应小端字节通道 b (0 = LSB)
        lanes = {}
        max_lane_idx = 0
        for b, ch in enumerate(reversed(map_str)):
            if b >= width:
                break
            if ch != "0":
                idx = int(ch, 16) - 1  # '1' -> 第0字节, '2' -> 第1字节
                lanes[b] = idx
                if idx + 1 > max_lane_idx:
                    max_lane_idx = idx + 1
        step = max(1, max_lane_idx)
        words = len(raw) // step
        if words > max_words:
            max_words = words
        parts.append((raw, lanes, step))

    out = bytearray(max_words * width)
    for raw, lanes, step in parts:
        words = len(raw) // step
        for w in range(words):
            base_in = w * step
            base_out = w * width
            for b, idx in lanes.items():
                out[base_out + b] = raw[base_in + idx]
    return bytes(out)


def convert_mra(mra_path: Path, search_dirs, out_dir: Path):
    xml_text = mra_path.read_text(encoding="utf-8-sig")
    root = ET.fromstring(xml_text)

    rom_nodes = [r for r in root.findall("rom") if r.attrib.get("index", "0") == "0"]
    if not rom_nodes:
        print(f"[SKIP] {mra_path.name}: no <rom index='0'> found")
        return False

    buf = bytearray()
    for rom_node in rom_nodes:
        zip_attr = rom_node.attrib.get("zip", "")
        zip_names = [z.strip() for z in zip_attr.split("|") if z.strip()]
        pool = ZipPool(zip_names, search_dirs)

        for elem in rom_node:
            if elem.tag == "part":
                buf.extend(read_part(elem, pool))
            elif elem.tag == "interleave":
                buf.extend(read_interleave(elem, pool))
            elif elem.tag == "patch":
                off = parse_int(elem.attrib["offset"])
                pdata = parse_hex_bytes(elem.text or "")
                buf[off : off + len(pdata)] = pdata

    out_dir.mkdir(parents=True, exist_ok=True)
    out_file = out_dir / (mra_path.stem + ".m92")
    out_file.write_bytes(buf)
    hdr = " ".join(f"{b:02X}" for b in buf[:8])
    print(f"[OK]   {mra_path.name} -> {out_file.name} ({len(buf)} bytes, hdr: {hdr})")
    return True


def main():
    if len(sys.argv) < 3:
        print("Usage: python3 mra2m92.py <mra_file_or_dir> <mame_zip_dir> [output_dir]")
        sys.exit(1)

    mra_target = Path(sys.argv[1])
    zip_dir = Path(sys.argv[2])
    out_dir = Path(sys.argv[3]) if len(sys.argv) >= 4 else Path("./roms_m92")

    mra_files = sorted(mra_target.glob("*.mra")) if mra_target.is_dir() else [mra_target]
    if not mra_files:
        print(f"No .mra files found in {mra_target}")
        sys.exit(1)

    search_dirs = [zip_dir]
    if mra_target.is_dir() and mra_target != zip_dir:
        search_dirs.append(mra_target)

    ok_cnt = 0
    for mf in mra_files:
        try:
            if convert_mra(mf, search_dirs, out_dir):
                ok_cnt += 1
        except Exception as e:
            print(f"[ERR]  {mf.name}: {e}")

    print(f"\nDone: {ok_cnt}/{len(mra_files)} converted -> {out_dir}")


if __name__ == "__main__":
    main()
