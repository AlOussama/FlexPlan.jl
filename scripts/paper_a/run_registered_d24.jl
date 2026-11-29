include("probe_registered_d24_native.jl")
include("RegisteredD24Evidence.jl")

const D24_POSITION = r"\AD24-(C|I)-(BASE|(LOCAL|G0|G1|G2)-A[123]|(SRC|EXP)-(G0|G2)-A1|COST-(BASE|(G0|G2)-A1))\z"

function read_d24_freeze(gate_path, gate_sha, position)
    occursin(D24_POSITION,position) || throw(ArgumentError("Unregistered D24 position identifier"))
    gate_bytes = read(gate_path)
    bytes2hex(sha256(gate_bytes)) == gate_sha || error("T-FREEZE SHA-256 differs")
    gate = JSON.parse(String(gate_bytes))
    gate["status"]=="T_FREEZE_PASS" && gate["independent_reviewer"]!="" ||
        error("Independent T-FREEZE is required")
    gate["review_commit"]==REVIEW_PIN || error("T-FREEZE scientific authority differs")
    repository = normpath(joinpath(@__DIR__,"..",".."))
    readchomp(`git -C $repository rev-parse HEAD`) == gate["consumer_commit"] ||
        error("Frozen consumer commit differs")
    for (relative,digest) in gate["source_file_hashes"]
        native_sha(joinpath(repository,relative))==digest || error("Frozen source differs: $relative")
    end
    gate["position_order"] isa Vector && position in gate["position_order"] ||
        error("Position is outside the frozen execution order")
    cell = gate["cells"][position]
    cell["disposition"]=="READY_VERIFIED_MISSING_ONLY" ||
        error("Position is not a verified missing target")
    return gate,cell
end

"""Run one already frozen D24 position. Caller supplies the independent freeze SHA."""
function run_frozen_d24(root, gate_path, gate_sha, case_path, inputs, cost_bridge, position)
    gate,cell = read_d24_freeze(gate_path,gate_sha,position)
    root = realpath(root)
    Sys.iswindows() && startswith(uppercase(replace(root,'\\'=>'/')),"E:/") &&
        root==realpath(gate["canonical_production_root"]) ||
        error("Expected the frozen canonical E: production root")
    manifest = joinpath(@__DIR__,"..","..","Manifest-v1.11.toml")
    string(VERSION)==gate["julia_version"] &&
        native_sha(manifest)==gate["julia_manifest_sha256"] ||
        error("Julia executable version or environment lock differs")
    source_sha = cell["source_case_sha256"]
    specs = cell["specification"]
    built = build_prepared_d24(case_path,source_sha,inputs,cost_bridge,
        specs["target"],specs["build_alpha"],specs["integer"];scenario=specs["scenario"])
    built.profile==cell["profile_sha256"] && built.source_hashes==cell["source_hashes"] ||
        error("Frozen profile or original input hashes differ")
    delta = hasproperty(built,:scenario_delta) ? built.scenario_delta["delta_sha256"] : nothing
    delta==cell["scenario_delta_sha256"] || error("Frozen cost delta differs")

    lock = joinpath(root,"production_active")
    mkdir(lock)
    try
        attempts = joinpath(root,"attempts")
        mkpath(attempts)
        ispath(joinpath(attempts,position)) && error("Production attempt already recorded")
        earlier = gate["position_order"][1:findfirst(==(position),gate["position_order"])-1]
        all(id -> gate["cells"][id]["disposition"]!="READY_VERIFIED_MISSING_ONLY" ||
            isfile(joinpath(attempts,id,"termination.json")),earlier) ||
            error("Earlier frozen targets are pending")
        used = 0.0
        for id in readdir(attempts)
            reservation = joinpath(attempts,id,"attempt.json")
            isfile(reservation) || continue
            termination = joinpath(attempts,id,"termination.json")
            used += isfile(termination) ? JSON.parsefile(termination)["elapsed_s"] :
                JSON.parsefile(reservation)["seconds_limit"]
        end
        0<cell["seconds_limit"]<=(built.integer ? 7200 : 1800) ||
            error("Frozen per-position cap is outside the registered cap")
        seconds = min(cell["seconds_limit"],86400-used)
        seconds>0 || error("Cumulative production solver budget exhausted")
        audit_dir = mktempdir(root;prefix="native_check_",cleanup=false)
        receipt = probe_d24_native!(built,joinpath(audit_dir,"native");case_sha256=source_sha)
        receipt["native_model_sha256"]==cell["native_model_sha256"] &&
            receipt["column_map_sha256"]==cell["column_map_sha256"] &&
            receipt["backend"]==cell["backend"] && receipt["solver_version"]==cell["solver_version"] ||
            error("Fresh native model or original coordinate mapping differs")
        model = built.pm.model
        for (setting,value) in cell["production_solver_settings"]
            JuMP.set_optimizer_attribute(model,setting,value)
            JuMP.get_optimizer_attribute(model,setting)==value ||
                error("Frozen solver setting differs: $setting")
        end
        JuMP.set_time_limit_sec(model,seconds)
        attempt = joinpath(attempts,position)
        mkdir(attempt)
        native_json(joinpath(attempt,"attempt.json"),Dict("position"=>position,
            "freeze_sha256"=>gate_sha,"seconds_limit"=>seconds,"native_readback"=>audit_dir,
            "effective_solver_settings"=>cell["production_solver_settings"],
            "native_model_sha256"=>receipt["native_model_sha256"],"status"=>"RESERVED_ONE_ATTEMPT"))
        started = time_ns()
        try
            JuMP.optimize!(model)
        finally
            native_json(joinpath(attempt,"termination.json"),Dict(
                "elapsed_s"=>(time_ns()-started)/1e9,
                "termination_status"=>string(JuMP.termination_status(model)),
                "primal_status"=>string(JuMP.primal_status(model)),
                "dual_status"=>string(JuMP.dual_status(model)),
                "solver_evidence_status"=>"UNQUALIFIED_PENDING_ORIGINAL_REPLAY"))
        end
        numeric_bound = try JuMP.objective_bound(model) catch; nothing end
        native_json(joinpath(attempt,"bound_point.json"),Dict(
            "target_id"=>position,
            "native_numeric_bound"=>numeric_bound isa Real && isfinite(numeric_bound) ? numeric_bound : nothing,
            "native_point_objective"=>JuMP.has_values(model) ? JuMP.objective_value(model) : nothing,
            "qualification"=>"PENDING_ORIGINAL_REPLAY_AND_BOUND_PROOF",
            "exact_lower_bound"=>nothing,"exact_upper_bound"=>nothing))
        JuMP.has_values(model) && RegisteredD24Evidence.export_point!(attempt,built,position)
    finally
        rm(lock)
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS)==7 || error("Usage: run_registered_d24.jl E_ROOT FREEZE FREEZE_SHA CASE_NATIVE_INPUTS NATIVE_CSV COST_BRIDGE POSITION")
    run_frozen_d24(ARGS...)
end
