"""Inspect an existing loose Mario Kart World NSO. Print hook metadata as JSON."""
import argparse
import json
import struct
from pathlib import Path

# Version and scene locations from mkw-recomp runtime/core/boot/version.c,
# commit 6373597e910628d6c7e921213f81198b76bfd4c8 (MIT, see LICENSE.mkw-recomp).
BUILD_ID = "D00E4F399E411D0613AA8D26B1C02FEF"
FRAME_UPDATE = 0x69CBB0
FRAME_SLOT = 0x367AAC0
MODE_LOAD = 0x69CC54
SCENE_NAME_SLOTS = {
    "ReadyRace": 0x353F5C0, "StartIntroMovie": 0x35448C0,
    "WaitIntroMovie": 0x354A5D8, "IsSequenceFlag": 0x353B3A0,
    "RaceFinishFaderOpenCheck": 0x353F180, "GrandprixEndMovie": 0x3539C68,
    "GrandprixListup": 0x3539DB8, "TitleMenuMain": 0x3547698,
    "VSCourseSelect": 0x35492E8, "MenuTimeAttackMain": 0x353CE78,
    "ReturnToTitleMenu": 0x35409C8, "PartsSelectEx": 0x353DF10,
    "ChatUIReady": 0x3534D90, "ReadyFreeRun": 0x353F420, "IntoRace2": 0x353AA58,
}
MAX_SEGMENT_SIZE = 128 * 1024 * 1024
R_AARCH64_RELATIVE = 1027
DT_RELA, DT_RELASZ, DT_RELAENT = 7, 8, 9
DT_RELRSZ, DT_RELR, DT_RELRENT = 35, 36, 37
GUEST_PAGE_SIZE = 4096
STUB_SIZE = 16  # call landing pad, SVC, direct branch to original, padding



def expand_lz4(payload, expected_size):
    output = bytearray()
    cursor = 0

    def length(n):
        nonlocal cursor
        if n == 15:
            while True:
                if cursor == len(payload):
                    raise ValueError("Truncated LZ4 length")
                part = payload[cursor]
                cursor += 1
                n += part
                if part != 255:
                    break
        return n

    while cursor < len(payload):
        token = payload[cursor]
        cursor += 1
        literals = length(token >> 4)
        if cursor + literals > len(payload) or len(output) + literals > expected_size:
            raise ValueError("Invalid LZ4 literal range")
        output.extend(payload[cursor:cursor + literals])
        cursor += literals
        if cursor == len(payload):
            break
        if cursor + 2 > len(payload):
            raise ValueError("Truncated LZ4 match")
        offset = struct.unpack_from("<H", payload, cursor)[0]
        cursor += 2
        match = length(token & 15) + 4
        if not 0 < offset <= len(output) or len(output) + match > expected_size:
            raise ValueError("Invalid LZ4 match range")
        pattern = output[-offset:]
        if match <= offset:
            output.extend(pattern[:match])
        else:
            output.extend((pattern * ((match + offset - 1) // offset))[:match])
    if len(output) != expected_size:
        raise ValueError("NSO segment length differs from its header")
    return output


def read_nso(path):
    with path.open("rb") as stream:
        header = stream.read(256)
        if len(header) != 256 or header[:4] != b"NSO0":
            raise ValueError("Expected an existing loose exefs/main in NSO0 format")
        build_id = header[0x40:0x60].hex().upper().rstrip("0")
        if build_id != BUILD_ID:
            return build_id, []
        flags = struct.unpack_from("<I", header, 0xC)[0]
        if flags & 0x80:
            raise ValueError("This checker supports plain and LZ4 NSO segments, not ZBIC")
        segments = []
        for index, header_offset in enumerate((0x10, 0x20, 0x30)):
            offset, address, size = struct.unpack_from("<III", header, header_offset)
            stored_size = struct.unpack_from("<I", header, 0x60 + 4 * index)[0]
            if size > MAX_SEGMENT_SIZE or stored_size > MAX_SEGMENT_SIZE:
                raise ValueError("NSO segment exceeds the inspection size limit")
            stream.seek(offset)
            data = stream.read(stored_size)
            if len(data) != stored_size:
                raise ValueError("Truncated NSO segment")
            if flags & (1 << index):
                data = expand_lz4(data, size)
            if len(data) != size:
                raise ValueError("Invalid NSO segment size")
            segments.append((address, data))
    return build_id, segments


def inspect(path):
    build_id, segments = read_nso(path)
    if not segments:
        return {"build_id": build_id, "status": "build_id_mismatch"}

    def read(address, fmt):
        size = struct.calcsize(fmt)
        for base, data in segments:
            if base <= address and address + size <= base + len(data):
                return struct.unpack_from(fmt, data, address - base)
        raise ValueError(f"Unmapped module offset 0x{address:x}")

    text_base, text = segments[0]

    def executable(address):
        return address % 4 == 0 and text_base <= address < text_base + len(text)

    mod0 = read(text_base + 4, "<I")[0] + text_base
    magic, dynamic_offset = read(mod0, "<4si")
    if magic != b"MOD0":
        raise ValueError("Missing MOD0 dynamic table")
    dynamic = {}
    for i in range(1024):
        tag, value = read(mod0 + dynamic_offset + 16 * i, "<qQ")
        if tag == 0:
            break
        dynamic[tag] = value
    else:
        raise ValueError("Unterminated MOD0 dynamic table")

    wanted = {FRAME_SLOT, *(slot + 80 for slot in SCENE_NAME_SLOTS.values())}
    targets = {}
    kinds = {}

    def add_target(slot, target, kind):
        if slot not in wanted:
            return
        if slot in targets:
            raise ValueError(f"Duplicate relocation for slot 0x{slot:x}")
        targets[slot] = target
        kinds[slot] = kind

    if DT_RELA in dynamic:
        rela, size, stride = (dynamic.get(k, 0) for k in (DT_RELA, DT_RELASZ, DT_RELAENT))
        if stride != 24 or size % stride or size > MAX_SEGMENT_SIZE:
            raise ValueError("Unsupported RELA table layout")
        for offset in range(rela, rela + size, stride):
            address, info, addend = read(offset, "<QQq")
            if info == R_AARCH64_RELATIVE:
                add_target(address, addend, "RELA")

    if DT_RELR in dynamic:
        relr, size, stride = (dynamic.get(k, 0) for k in (DT_RELR, DT_RELRSZ, DT_RELRENT))
        if stride != 8 or size % stride or size > MAX_SEGMENT_SIZE:
            raise ValueError("Unsupported RELR table layout")
        base = None
        for offset in range(relr, relr + size, stride):
            word = read(offset, "<Q")[0]
            if not word & 1:
                if word % 8:
                    raise ValueError("Unaligned RELR address")
                if word in wanted:
                    add_target(word, read(word, "<Q")[0], "RELR")
                base = word + 8
            else:
                if base is None:
                    raise ValueError("RELR bitmap appeared before its base")
                for address in wanted:
                    delta = address - base
                    if 0 <= delta < 63 * 8 and delta % 8 == 0 and word & (2 << (delta // 8)):
                        add_target(address, read(address, "<Q")[0], "RELR")
                base += 63 * 8

    scenes = {}
    for name, slot in SCENE_NAME_SLOTS.items():
        target = targets.get(slot + 80)
        scenes[name] = {
            "module_target": None if target is None else f"0x{target:x}",
            "executable": target is not None and executable(target),
            "relocation": kinds.get(slot + 80),
        }
    groups = {}
    for name, value in scenes.items():
        if value["executable"]:
            groups.setdefault(value["module_target"], []).append(name)
    aliases = [names for names in groups.values() if len(names) > 1]

    mode_word = read(MODE_LOAD, "<I")[0]
    frame_matches = targets.get(FRAME_SLOT) == FRAME_UPDATE and executable(FRAME_UPDATE)
    mode_matches = mode_word == 0xB9421268
    # Report eligibility only. The probe neither writes stubs nor changes the NSO.
    text_end = text_base + len(text)
    first_stub = (text_end + STUB_SIZE - 1) & ~(STUB_SIZE - 1)
    page_end = (text_end + GUEST_PAGE_SIZE - 1) & ~(GUEST_PAGE_SIZE - 1)
    following = min((base for base, _ in segments[1:] if base >= text_end), default=text_end)
    stub_bytes = (1 + len(scenes)) * STUB_SIZE
    available = max(0, min(page_end, following) - first_stub)
    all_packed = wanted == set(targets) and all(kind == "RELR" for kind in kinds.values())
    all_reachable = len(targets) == len(wanted) and all(
        executable(target) and abs(target - first_stub) + stub_bytes < 1 << 27
        for target in targets.values()
    )
    return {
        "build_id": build_id,
        "status": "metadata_checked",
        "frame_update_slot_matches": frame_matches,
        "frame_update_relocation": kinds.get(FRAME_SLOT),
        "callback_plan": {
            "text_page_tail_available_bytes": available,
            "first_stub_module_offset": f"0x{first_stub:x}",
            "stub_bytes_needed": stub_bytes,
            "all_slots_use_packed_relative_relocations": all_packed,
            "eligible_for_slot_specific_tail_stubs": (
                frame_matches and mode_matches and all_packed and all_reachable and available >= stub_bytes
            ),
        },
        "original_mode_load_matches": mode_matches,
        "scene_enter_slots": scenes,
        "scene_targets_shared_by_multiple_nodes": aliases,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("main_nso", type=Path, help="Path to an already available exefs/main")
    args = parser.parse_args()
    try:
        print(json.dumps(inspect(args.main_nso), indent=2))
    except (OSError, ValueError, struct.error) as error:
        parser.exit(1, f"Hook check unavailable: {error}\n")


if __name__ == "__main__":
    main()
