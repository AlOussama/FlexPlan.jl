module RegisteredD24Premium

import FlexPlan as FP
import JuMP
import PowerModels as PM

const SCENARIO = "gfm_premium_40"
const SCHEMA = "paper_a_registered_d24_gfm_premium_v1"

function rate_change(device)
    record = device["paper_a_bess_cost"]
    power = record["power_cost_per_mw_year"]
    energy = record["energy_cost_per_mwh_year"]
    duration = record["duration_h"]
    block_mw = device["p_block_max_MW"]
    record["source"] == "frozen_2040_EUR2025_P_plus_E" &&
        power == 19758.59100216229 && energy == 10128.316776565933 &&
        record["gfm_premium"] == 0.2 && duration == 4 && block_mw == 25 &&
        device["source_class"] == "GFM" && device["n0"] == 0 ||
        error("D24 premium requires the original frozen 25 MW / 100 MWh GFM candidate")
    base_cost = power + duration * energy
    old = device["cost_inv_per_mw"]
    old == record["cost_per_mw_year"] &&
        isapprox(old, (1 + 0.2) * base_cost; rtol=1e-15, atol=0) ||
        error("D24 nominal GFM tariff differs from the registered 20% premium")
    new = (1 + 0.4) * base_cost
    return (; old, new, old_block=block_mw * old, new_block=block_mw * new)
end

"""Apply the registered CAPEX-only S3 contrast to a built nominal D24 model."""
function apply!(built)
    built.scenario == "nominal" && !built.integer &&
        built.target in ("BASE", "G0", "G2") && built.model_formulation == built.target &&
        (built.target == "BASE" ? built.alpha === nothing : built.alpha == 1) ||
        error("D24 premium requires continuous nominal BASE, G0-A1 or G2-A1")
    pm = built.pm
    FP._paper_a_registered_d24(pm.data) || error("D24 chronology is required")
    !haskey(pm.ext, :paper_a_d24_cost_delta) || error("D24 premium was already applied")
    JuMP.objective_sense(pm.model) == JuMP.MOI.MIN_SENSE || error("Expected a cost minimization model")
    objective = JuMP.objective_function(pm.model)
    investment = copy(built.expansion.investment)
    installed = PM.var(pm, 1, :n_block)
    adjustments = NamedTuple[]
    rows = Dict{String,Any}[]
    for table in (:storage, :ne_storage), id in sort!(collect(keys(get(PM.ref(pm, 1), table, Dict()))))
        device = PM.ref(pm, 1, table, id)
        device["carrier"] == "BESS-GFM" || continue
        rates = rate_change(device)
        variable = installed[(table,id)]
        JuMP.coefficient(investment, variable) == rates.old_block ==
            JuMP.coefficient(objective, variable) || error("Unexpected nominal installed GFM coefficient")
        push!(adjustments, (; variable, rates))
        push!(rows, Dict("table" => String(table), "id" => id, "asset" => device["name"],
            "nominal_EUR2025_per_block_year" => rates.old_block,
            "registered_EUR2025_per_block_year" => rates.new_block))
    end
    length(rows) == 37 && length(Set(row["asset"] for row in rows)) == 37 ||
        error("Expected all 37 distinct frozen D24 GFM candidate assets")
    receipt = Dict{String,Any}(
        "schema" => SCHEMA,
        "scenario" => SCENARIO,
        "nominal_profile_sha256" => built.profile,
        "position_id" => (built.target == "BASE" ? "D24-C-COST-BASE" : "D24-C-COST-$(built.target)-A1"),
        "nominal_premium" => 0.2,
        "registered_premium" => 0.4,
        "objective_terms" => rows,
        "objective_terms_sha256" => FP._paper_a_canonical_digest(rows),
    )
    receipt["delta_sha256"] = FP._paper_a_canonical_digest(receipt)
    for adjustment in adjustments
        (; variable, rates) = adjustment
        delta = rates.new_block - rates.old_block
        JuMP.add_to_expression!(investment, delta, variable)
        JuMP.set_objective_coefficient(pm.model, variable, rates.new_block)
    end
    pm.ext[:paper_a_d24_cost_delta] = receipt
    return merge(built, (; scenario=SCENARIO, scenario_delta=receipt,
        expansion=merge(built.expansion, (; investment))))
end

end
