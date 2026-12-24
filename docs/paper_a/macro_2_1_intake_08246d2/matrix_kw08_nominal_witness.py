"""Audit admissible nominal fields on the immutable KW08 G2 staging input."""
import hashlib
import json
import math
import sys
from collections import Counter
from pathlib import Path

case, replay = map(Path, sys.argv[1:])
case_bytes = case.read_bytes()
replay_bytes = replay.read_bytes()
d = json.loads(case_bytes)
p = json.loads(replay_bytes)
case_hash = hashlib.sha256(case_bytes).hexdigest()
assert p["case_sha256"] == case_hash
assert len(d["nw"]) == len(d["paper_a_temporal"]) == 168
owners = d["paper_a_extension"]["owner_scenario"]
spec = d["paper_a_extension"]["full37_specification"]
assert owners["uc_initial_boundary"] == "INITIAL_ACTIVE_ZERO_WITH_FREE_END"
assert owners["uc_shutdown_factor"] == 0.2
assert d["baseMVA"] == 100
assert d["uc_gscr_block_cost_convention"]["capex_basis"] == "annualized_per_mw_year"
assert owners["bess_gfm_premium"] == 0.2 and owners["bess_duration_h"] == 4
assert set(d["snapshot_weights"].values()) == {1.0}
for t in d["paper_a_temporal"]:
    assert t["delta_t_h"] == t["event_weight"] == t["dispatch_weight"] == 1
rates = {"CCGT": 60, "OCGT": 24, "coal": 49, "lignite": 49, "nuclear": 250}
storage_eff = {"BESS-GFM": math.sqrt(.96), "battery": math.sqrt(.96),
               "PHS": math.sqrt(.75), "hydro": .9}
counts = Counter()
max_error = 0.0
gfm_cost_multipliers = set()
for n in d["nw"].values():
    assert n["baseMVA"] == 100
    for g in n["gen"].values():
        if g["carrier"] in rates:
            rate = rates[g["carrier"]]
            assert g["startup_cost_per_mw"] == rate
            assert math.isclose(g["shutdown_cost_per_mw"], rate * .2,
                                rel_tol=1e-15)
            assert g["na0"] == 0
            counts["thermal_uc_rate_asset_hours"] += 1
    bats = {}
    for asset in n["storage"].values():
        carrier = asset["carrier"]
        if carrier in storage_eff:
            assert math.isclose(asset["discharge_efficiency"], storage_eff[carrier],
                                rel_tol=1e-15)
            if carrier != "hydro":
                assert asset["charge_efficiency"] == asset["discharge_efficiency"]
            assert asset["self_discharge_rate"] == 0
            counts["storage_efficiency_asset_hours"] += 1
        if carrier in ("BESS-GFM", "battery"):
            assert asset["p_block_max_MW"] == 25
            assert math.isclose(asset["e_block"], 1.0, rel_tol=1e-15)
            bats.setdefault(asset["storage_bus"], {})[carrier] = asset["cost_inv_per_mw"]
    assert len(bats) == 37
    for capex in bats.values():
        factor = capex["BESS-GFM"] / capex["battery"]
        assert math.isclose(factor, 1.20, rel_tol=1e-14)
        gfm_cost_multipliers.add(factor)
    for asset in (*n["gen"].values(), *n["storage"].values()):
        source = asset.get("source_class")
        if source not in ("GFM", "SYN"):
            continue
        assert asset["S_base_MVA"] == 100
        assert asset["mu_str"] == 1
        assert not asset["fixed_strength_already_in_network"]
        mva = asset["S_block_MVA"]
        bus_base = asset["source_bus_base_kv"]
        native_kv = asset["native_source_kv_referred"]
        x = asset["x_src_block_base"]
        if source == "GFM":
            assert asset["source_model_scope"] == "frozen_E_planning_proxy"
            assert (mva, x, asset["r_src"]) == (25, .15, .0015)
            r = asset["r_src"]
        else:
            assert x == .25
            r = 0.
        expected = mva / 100 * (bus_base / native_kv) ** 2 * x / (r*r + x*x)
        error = abs(asset["b_block"] - expected)
        assert error <= 1e-10
        max_error = max(max_error, error)
        counts[f"{source}_source_asset_hours"] += 1
c = p["cost_replay"]
factor = c["annualized_week_OPEX"] / c["raw_week_OPEX"]
assert math.isclose(factor, 8760 / 168, rel_tol=1e-13)
assert math.isclose(c["annualized_total"], c["CAPEX"] + c["annualized_week_OPEX"],
                    rel_tol=1e-13)
result = {
    "case_sha256": case_hash,
    "existing_independent_cost_replay_sha256": hashlib.sha256(replay_bytes).hexdigest(),
    "checks": dict(counts),
    "max_source_stamp_abs_error": max_error,
    "observed_battery_gfm_capex_multipliers": sorted(gfm_cost_multipliers),
    "staging_variant_hours": spec["variant"]["hours"],
    "staging_metadata_operation_factor": spec["technical_week"]["operation_factor"],
    "historical_replayed_operation_factor": factor,
    "physical_grounding_issue": d["paper_a_network"]["passive_domain_issues"],
    "scope": "Actual archived staging input and previously qualified cost point only."
}
print(json.dumps(result, indent=2, allow_nan=False))
