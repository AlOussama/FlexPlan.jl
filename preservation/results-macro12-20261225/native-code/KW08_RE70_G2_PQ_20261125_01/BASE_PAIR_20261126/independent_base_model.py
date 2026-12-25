"""Verify the BASE deletion directly against the G2 source-coordinate expressions.

Usage: python independent_base_model.py LPAC  (or SOC-WR).
All inputs are read-only. The sole output is the independent review receipt.
"""
from collections import Counter, defaultdict
import csv
import hashlib
import json
import math
from pathlib import Path
import struct
import sys

ROOT = Path(__file__).resolve().parent
ORIGINAL = ROOT.parent / "CONFIRMED_QBOX"
FORMULATIONS = {
    "LPAC": "804ab7dffa9fe1d6cc32f275d4dc26319e650a63cdf538f0c432c9212b1422c8",
    "SOC-WR": "ed6784c5fc46648eafd7baa3ce2cad38f0f3ea8367de256ce43a8a5dd236d8f1",
}


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def csv_rows(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        yield from csv.DictReader(stream)


def from_original_expressions(source):
    positions = {int(row["index"]): int(row["native"])
                 for row in csv_rows(source / "native_columns.csv")}
    assert len(positions) == len(set(positions.values()))
    groups = defaultdict(dict)
    for row in csv_rows(source / "audit_terms.csv"):
        if row["metric"] == "G2":
            key = int(row["hour"]), int(row["id"])
            local = int(row["index"])
            column = positions[local] if local else -1
            assert column not in groups[key]
            groups[key][column] = float(row["coefficient"])
    assert set(groups) == {(h, region) for h in range(1, 169) for region in range(1, 38)}
    return groups


def find_native_matches(mps, expected):
    # A quantized index only narrows candidate rows. Every surviving vector is
    # subsequently checked term-by-term, with its sign and original RHS.
    possible_by_term = defaultdict(set)
    for key, terms in expected.items():
        assert -1 in terms
        for column, value in terms.items():
            if column >= 0 and value:
                possible_by_term[column, round(value, 10)].add(key)
    senses = {}
    candidates = {}
    terms = {}
    right_side = {}
    section = None
    with mps.open("rb") as stream:
        for line in stream:
            if not line.strip() or line.startswith(b"*"):
                continue
            fields = line.split()
            if not line[:1].isspace():
                section = fields[0]
            elif section == b"ROWS":
                sense, row = fields
                senses[row] = sense
            elif section == b"COLUMNS":
                column = int(fields[0][1:])
                for row, token in zip(fields[1::2], fields[2::2]):
                    if senses[row] not in (b"G", b"L"):
                        continue
                    if row in candidates and not candidates[row]:
                        continue
                    value = float(token) * (1 if senses[row] == b"G" else -1)
                    if not value:
                        continue
                    supported = possible_by_term.get((column, round(value, 10)), set())
                    candidates[row] = candidates.get(row, supported) & supported
                    if candidates[row]:
                        terms.setdefault(row, {})[column] = value
                    else:
                        terms.pop(row, None)
            elif section == b"RHS":
                for row, token in zip(fields[1::2], fields[2::2]):
                    if candidates.get(row):
                        right_side[row] = float(token) * (1 if senses[row] == b"G" else -1)

    verified = {}
    close = lambda a, b: math.isclose(a, b, rel_tol=1e-11, abs_tol=1e-12)
    for row, allowed in candidates.items():
        for key in allowed:
            wanted = {col: v for col, v in expected[key].items() if col >= 0 and v}
            if wanted.keys() != terms[row].keys():
                continue
            if not close(right_side.get(row, 0.), -expected[key][-1]):
                continue
            if all(close(v, terms[row][col]) for col, v in wanted.items()):
                assert key not in verified
                verified[key] = row
    assert verified.keys() == expected.keys()
    assert len(set(verified.values())) == len(expected)
    return verified


def digest_mps(path, excluded):
    # Canonicalize whitespace, decimal float spellings and legal two-pair MPS
    # packing. Every section header, objective, row sense, A/RHS coefficient,
    # bound, QCMATRIX value and zero is included in original record order.
    sha_by_section = defaultdict(hashlib.sha256)
    counts = Counter()
    exclusions = Counter()
    section = None
    vars_seen = set()
    rows_seen = set()

    def record(key, *items):
        digest = sha_by_section[key]
        for item in items:
            token = struct.pack("<d", item) if isinstance(item, float) else item
            digest.update(struct.pack("<I", len(token)))
            digest.update(token)
        counts[key] += 1

    with path.open("rb") as stream:
        for line in stream:
            if not line.strip() or line.startswith(b"*"):
                continue
            fields = line.split()
            if not line[:1].isspace():
                section = fields[0]
                record(b"HEADERS", *fields)
                continue
            if section == b"ROWS":
                sense, row = fields
                assert row not in rows_seen
                rows_seen.add(row)
                if row in excluded:
                    assert sense in (b"L", b"G")
                    exclusions[b"ROWS"] += 1
                else:
                    record(section, sense, row)
            elif section in (b"COLUMNS", b"RHS", b"RANGES"):
                assert len(fields) in (3, 5)
                header = fields[0]
                if section == b"COLUMNS":
                    vars_seen.add(header)
                for row, token in zip(fields[1::2], fields[2::2]):
                    if row in excluded:
                        exclusions[section] += 1
                    else:
                        record(section, header, row, float(token))
            elif section == b"BOUNDS":
                kind, boundset, column = fields[:3]
                record(section, kind, boundset, column, *(float(i) for i in fields[3:]))
            elif section == b"QCMATRIX":
                for column, token in zip(fields[1::2], fields[2::2]):
                    record(section, fields[0], column, float(token))
            else:
                record(section, *fields)
    return ({key.decode(): h.hexdigest() for key, h in sha_by_section.items()},
            {k.decode(): v for k, v in counts.items()},
            {k.decode(): v for k, v in exclusions.items()}, rows_seen, vars_seen)


def review(formulation):
    assert formulation in FORMULATIONS
    source = ORIGINAL / (formulation + "_native")
    target = ROOT / formulation
    old = source / "native.mps"
    new = target / "native.mps"
    assert sha(old) == FORMULATIONS[formulation]
    export = json.loads((source / "export.json").read_bytes())
    assert sha(source / "native_columns.csv") == export["native_columns_sha256"]
    coordinate_map_equal = sha(source / "native_columns.csv") == sha(target / "native_columns.csv")
    assert coordinate_map_equal
    matches = find_native_matches(old, from_original_expressions(source))
    dropped = set(matches.values())
    before, source_counts, omitted, all_rows, original_vars = digest_mps(old, dropped)
    after, base_counts, ignored, base_rows, base_vars = digest_mps(new, set())
    assert all_rows - base_rows == dropped and not base_rows - all_rows
    assert original_vars == base_vars and not ignored
    assert before == after, ("MPS retained record mismatch", {k for k in before if before[k] != after.get(k)})
    assert source_counts == base_counts and omitted["ROWS"] == 6216
    ledger_path = target / "removed_g2_rows.csv"
    ledger = list(csv_rows(ledger_path))
    assert len(ledger) == 6216
    possible_columns = [c for c in ledger[0] if {r[c].encode() for r in ledger} == dropped]
    assert len(possible_columns) == 1, (ledger[0].keys(), possible_columns)
    row_column = possible_columns[0]
    # The writer can use different column headings for the 168x37 identifiers.
    hour_column = next((c for c in ledger[0] if c.lower() in ("hour", "t", "snapshot")), None)
    region_column = next((c for c in ledger[0] if c.lower() in ("id","region","region_ordinal","certificate_row")), None)
    if hour_column and region_column:
        assert all(matches[int(r[hour_column]),int(r[region_column])].decode()==r[row_column] for r in ledger)
    receipt = {
        "status": "PASS_EXACT_6216_SOURCE_G2_DELETIONS_ONLY",
        "reviewer": "/root/qa_week",
        "formulation": formulation,
        "source_case_sha256": export["case_sha256"],
        "original_mps_sha256": sha(old),
        "base_mps_sha256": sha(new),
        "source_audit_terms_sha256": sha(source / "audit_terms.csv"),
        "native_column_map_sha256": sha(target / "native_columns.csv"),
        "writer_removed_row_ledger_sha256": sha(ledger_path),
        "review_code_sha256": sha(Path(__file__).resolve()),
        "independent_matched_G2_rows": len(matches),
        "rowsets_and_all_named_columns_match": True,
        "matched_native_variable_count": len(base_vars),
        "canonical_retained_section_sha256": after,
        "canonical_retained_record_counts": base_counts,
        "removed_record_counts": omitted,
        "identification": "Full signed native coefficient vector and RHS matched to independently recovered source G2 expressions for 37 certificate rows in each of 168 hours.",
        "scope": "Independent row-difference and retained section comparison. Solver completion and primal metrics have separate receipts."
    }
    dest = target / "independent_base_model_review.json"
    with dest.open("x", encoding="utf-8") as out:
        json.dump(receipt, out, indent=2)
        out.write("\n")
    print(dest, sha(dest), receipt["base_mps_sha256"])


if __name__ == "__main__":
    review(sys.argv[1])
