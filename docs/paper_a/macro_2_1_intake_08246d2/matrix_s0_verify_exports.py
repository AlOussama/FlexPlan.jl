"""Verify and index one or more completed S0 replay output directories."""
import csv
import hashlib
import itertools
import sys
from collections import Counter, defaultdict
from pathlib import Path

METHODS = ("LOCAL", "G0", "G1", "G2")
PAIRS = tuple(itertools.combinations(METHODS, 2))
PATTERNS = tuple(itertools.product(("False", "True"), repeat=2))
ALPHAS = ("1", "2", "3")


def read_csv(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        return list(csv.DictReader(stream))


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def write_csv(path, records):
    with path.open("x", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, records[0])
        writer.writeheader()
        writer.writerows(records)


def validate(root):
    inventory = root / "S0_ORIGINAL_AFFINE_INVENTORY.csv"
    aggregate = root / "S0_ORIGINAL_AFFINE_CROSS_FEASIBILITY.csv"
    counts = read_csv(aggregate)
    actual = {}
    for row in counts:
        key = tuple(row[k] for k in ("source_run_id", "alpha", "scope_key", "method_first",
                                    "method_second", "first_pass", "second_pass"))
        assert key not in actual
        actual[key] = tuple(int(row[k]) for k in ("count", "joint_eligible_states", "total_saved_states"))
    index = []
    headline = []
    for row in read_csv(inventory):
        state = root / row["derived_file"]
        assert digest(state) == row["derived_sha256"]
        states = read_csv(state)
        identifier = row["source_run_id"]
        groups = defaultdict(list)
        for s in states:
            assert s["source_run_id"] == identifier
            groups[s["alpha"], s["scope_key"]].append(s)
        expected = int(row["saved_hours"])
        scopes = {scope for _, scope in groups}
        assert len(scopes) == int(row["islands"]) + 1
        assert set(groups) == set(itertools.product(ALPHAS, scopes))
        for (alpha, scope), group in sorted(groups.items()):
            assert len(group) == len({s["timestamp"] for s in group}) == expected
            for first, second in PAIRS:
                pair_counts = Counter((s[first], s[second]) for s in group if s[first] and s[second])
                joint = sum(pair_counts.values())
                assert set(pair_counts).issubset(PATTERNS)
                for pattern in PATTERNS:
                    key = (identifier, alpha, scope, first, second, *pattern)
                    assert actual.pop(key) == (pair_counts[pattern], joint, expected), key
            if scope != "system-hour":
                continue
            raw = min(group, key=lambda s: (float(s["eigmin_M_pu"]), s["timestamp"]))
            eligible = [s for s in group if s["gamma_minus_alpha"]]
            normalized = min(eligible, key=lambda s: (float(s["gamma_minus_alpha"]), s["timestamp"])) if eligible else {}
            def binding_island(state, field):
                if not state:
                    return None
                relevant = [s for (a, _), subtotals in groups.items() if a == alpha
                            for s in subtotals if s["scope_key"] != "system-hour"
                            and s["timestamp"] == state["timestamp"]]
                matches = {s["scope_key"] for s in relevant if s[field] == state[field]}
                assert matches, (identifier, state, field)
                return min(matches)
            headline.append({
                "source_run_id": identifier, "alpha": alpha, "system_hours": len(group),
                "normalized_defined_hours": len(eligible),
                "min_gamma_minus_alpha": normalized.get("gamma_minus_alpha"),
                "min_gamma_timestamp": normalized.get("timestamp"),
                "min_gamma_island": binding_island(normalized, "gamma_minus_alpha"),
                "min_raw_M_eigenvalue_pu": raw["eigmin_M_pu"], "min_raw_M_timestamp": raw["timestamp"],
                "min_raw_M_island": binding_island(raw, "eigmin_M_pu"),
            })
        index.append({
            **row, "actual_path": str(state),
            "cross_feasibility_path": str(aggregate), "cross_feasibility_sha256": digest(aggregate),
            "inventory_sha256": digest(inventory), "verified_state_rows": len(states),
        })
    assert not actual
    return index, headline


if __name__ == "__main__":
    destination, *roots = map(Path, sys.argv[1:])
    index = []
    headlines = []
    for root in roots:
        checked, headline = validate(root)
        index.extend(checked)
        headlines.extend(headline)
    assert len({row["source_run_id"] for row in index}) == len(index)
    write_csv(destination / "matrix_s0_manifest.csv", index)
    write_csv(destination / "matrix_s0_worst_system_hours.csv", headlines)
    print(f"Verified {len(index)} runs and {sum(i['verified_state_rows'] for i in index)} state rows")
