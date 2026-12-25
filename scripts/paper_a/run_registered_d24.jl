if abspath(PROGRAM_FILE)==abspath(@__FILE__) && !isempty(ARGS) &&
    first(ARGS) in ("--t01-check","--t01-claim","--t01-production",
        "--t01-v2-check","--t01-v2-claim","--t01-v2-production")
    include("T01ProductionRun.jl")
    t01_entry(ARGS)
    exit()
end

if abspath(PROGRAM_FILE)==abspath(@__FILE__) && !isempty(ARGS) && first(ARGS)=="--t01-technical"
    length(ARGS)==7 || error("Expected --t01-technical MANIFEST SHA CONFIG CASE ARCHIVED_READBACK OUTPUT")
    include("qualify_macro2_d24.jl")
    qualify_t01_technical(ARGS[2:end]...)
    exit()
end

include("probe_registered_d24_native.jl")
include("RegisteredD24Evidence.jl")
import Libdl

const D24_ROOT = "E:/ResearchResults/FlexPlan_UC_GSCR/MACRO_2_1_08246D2"
const D24_METHODS = ("LOCAL","G0","G1","G2")
const D24_ORDER = [
    ["D24-C-BASE"];
    ["D24-C-$method-A1" for method in D24_METHODS];
    ["D24-I-BASE"];
    ["D24-I-$method-A1" for method in D24_METHODS];
    ["D24-C-$method-A$alpha" for alpha in (2,3) for method in D24_METHODS];
    ["D24-C-SRC-G0-A1","D24-C-SRC-G2-A1","D24-C-EXP-G0-A1","D24-C-EXP-G2-A1",
     "D24-C-COST-BASE","D24-C-COST-G0-A1","D24-C-COST-G2-A1"]
]
const D24_READY = "READY_VERIFIED"

function check_d24_register(gate)
    gate["position_order"]==D24_ORDER && Set(keys(gate["cells"]))==Set(D24_ORDER) ||
        error("Frozen D24 register or execution order differs")
    for (id,cell) in gate["cells"]
        disposition = cell["disposition"]
        disposition in (D24_READY,"REUSE_QUALIFIED","BLOCKED","OUT_OF_SCOPE") ||
            error("Unknown disposition for $id")
        if occursin("-EXP-",id)
            disposition=="BLOCKED" && cell["reason"]=="BLOCKED_MISSING_CONNECTION_EVIDENCE" ||
                error("EXP requires the recorded connection-evidence block")
        end
        disposition==D24_READY || continue
        m = match(r"\AD24-(C|I)-(?:(SRC|COST)-)?(BASE|LOCAL|G0|G1|G2)(?:-A([123]))?\z",id)
        integer,variant,target,threshold = m.captures
        scenario = variant=="SRC" ? "gfm_x_025" : variant=="COST" ? "gfm_premium_40" : "nominal"
        alpha = isnothing(threshold) ? 1 : parse(Int,threshold)
        spec = cell["specification"]
        spec["integer"]== (integer=="I") && spec["integer"] isa Bool &&
            spec["target"]==target && spec["build_alpha"]==alpha && spec["scenario"]==scenario ||
            error("Frozen cell definition differs for $id")
    end
end

function d24_budget(attempts, position, gate)
    ispath(joinpath(attempts,position)) && error("Production attempt already recorded")
    for id in gate["position_order"]
        id==position && break
        gate["cells"][id]["disposition"]==D24_READY || continue
        isfile(joinpath(attempts,id,"termination.json")) || error("Earlier frozen target pending: $id")
    end
    used = 0.0
    for id in readdir(attempts)
        reservation = JSON.parsefile(joinpath(attempts,id,"attempt.json"))
        id in D24_ORDER && reservation["position"]==id ||
            error("Unrecognized production ledger entry")
        termination = joinpath(attempts,id,"termination.json")
        elapsed = isfile(termination) ? JSON.parsefile(termination)["elapsed_s"] : reservation["seconds_limit"]
        elapsed isa Real && !(elapsed isa Bool) && isfinite(elapsed) && elapsed>=0 ||
            error("Invalid production time record for $id")
        used += elapsed
    end
    cell = gate["cells"][position]
    seconds = cell["seconds_limit"]
    seconds isa Real && !(seconds isa Bool) && 0<seconds<=(cell["specification"]["integer"] ? 7200 : 1800) ||
        error("Frozen per-position cap is outside the registered cap")
    used+seconds<=86400 || error("Frozen solver limit exceeds the remaining cumulative budget")
    return seconds
end

function check_d24_settings(settings, backend, integer, seconds;allow_mosek_integer=false)
    time_key,threads_key = backend=="mosek" ?
        ("MSK_DPAR_OPTIMIZER_MAX_TIME","MSK_IPAR_NUM_THREADS") : ("TimeLimit","Threads")
    threads = settings[threads_key]
    settings[time_key]==seconds && threads isa Integer && !(threads isa Bool) && 1<=threads<=8 ||
        error("Frozen production time limit or thread count differs")
    bounded(key,cap) = settings[key] isa Real && !(settings[key] isa Bool) && 0<settings[key]<=cap
    if backend=="mosek"
        (!integer || (allow_mosek_integer && bounded("MSK_DPAR_MIO_TOL_FEAS",1e-7) &&
            bounded("MSK_DPAR_MIO_TOL_ABS_RELAX_INT",1e-6) &&
            bounded("MSK_DPAR_MIO_TOL_REL_GAP",0.001))) &&
            bounded("MSK_DPAR_INTPNT_CO_TOL_PFEAS",1e-7) &&
            bounded("MSK_DPAR_INTPNT_CO_TOL_REL_GAP",0.001) ||
            error("Frozen continuous conic settings exceed the registered tolerances")
    else
        settings["NonConvex"]==0 && settings["Seed"] isa Integer && !(settings["Seed"] isa Bool) &&
            settings["Seed"]>=0 && bounded("FeasibilityTol",1e-7) &&
            (!integer || (bounded("IntFeasTol",1e-6) && bounded("MIPGap",0.01))) ||
            error("Frozen Gurobi settings exceed the registered tolerances")
    end
    return nothing
end

function read_d24_freeze(gate_path, gate_sha, position)
    position in D24_ORDER || throw(ArgumentError("Unregistered D24 position identifier"))
    gate_bytes = read(gate_path)
    bytes2hex(sha256(gate_bytes)) == gate_sha || error("T-FREEZE SHA-256 differs")
    gate = JSON.parse(String(gate_bytes))
    gate["status"]=="T_FREEZE_PASS" && gate["independent_reviewer"]!="" ||
        error("Independent T-FREEZE is required")
    gate["review_commit"]==REVIEW_PIN || error("T-FREEZE scientific authority differs")
    repository = normpath(joinpath(@__DIR__,"..",".."))
    readchomp(`git -C $repository rev-parse HEAD`) == gate["consumer_commit"] ||
        error("Frozen consumer commit differs")
    success(`git -C $repository diff --quiet HEAD --`) ||
        error("Tracked consumer source differs from the frozen revision")
    required_sources = ("scripts/paper_a/run_registered_d24.jl", "scripts/paper_a/build_registered_d24.jl",
        "scripts/paper_a/probe_registered_d24_native.jl", "scripts/paper_a/RegisteredD24Evidence.jl")
    all(path -> haskey(gate["source_file_hashes"],path),required_sources) ||
        error("Frozen source register omits an execution entry point")
    for (relative,digest) in gate["source_file_hashes"]
        native_sha(joinpath(repository,relative))==digest || error("Frozen source differs: $relative")
    end
    check_d24_register(gate)
    cell = gate["cells"][position]
    cell["disposition"]==D24_READY ||
        error("Position is not a verified missing target")
    return gate,cell
end

"""Run one already frozen D24 position. Caller supplies the independent freeze SHA."""
function run_frozen_d24(root, gate_path, gate_sha, case_path, inputs, cost_bridge, position)
    gate,cell = read_d24_freeze(gate_path,gate_sha,position)
    root = realpath(root)
    Sys.iswindows() && startswith(uppercase(replace(root,'\\'=>'/')),"E:/") &&
        root==realpath(gate["canonical_production_root"])==realpath(D24_ROOT) ||
        error("Expected the frozen canonical E: production root")
    project = realpath(joinpath(@__DIR__,"..","..","Project.toml"))
    # Julia prefers a version-specific manifest when both manifests exist.
    manifest = joinpath(dirname(project),"Manifest-v$(VERSION.major).$(VERSION.minor).toml")
    string(VERSION)==gate["julia_version"] &&
        native_sha(joinpath(Sys.BINDIR,Base.julia_exename()))==gate["julia_executable_sha256"] &&
        realpath(Base.active_project())==project &&
        native_sha(Base.active_project())==gate["julia_project_sha256"] &&
        native_sha(manifest)==gate["julia_manifest_sha256"] ||
        error("Julia executable version or environment lock differs")
    lock = joinpath(root,"production_active")
    mkdir(lock)
    try
        attempts = joinpath(root,"attempts")
        mkpath(attempts)
        seconds = d24_budget(attempts,position,gate)
        source_sha = cell["source_case_sha256"]
        specs = cell["specification"]
        built = build_prepared_d24(case_path,source_sha,inputs,cost_bridge,
            specs["target"],specs["build_alpha"],specs["integer"];scenario=specs["scenario"])
        built.profile==cell["profile_sha256"] && built.source_hashes==cell["source_hashes"] ||
            error("Frozen profile or original input hashes differ")
        delta = hasproperty(built,:scenario_delta) ? built.scenario_delta["delta_sha256"] : nothing
        delta==cell["scenario_delta_sha256"] || error("Frozen cost delta differs")
        backend = built.target in ("G0","LOCAL") && !built.integer ? "mosek" : "gurobi"
        backend==cell["backend"] || error("Frozen solver route differs")
        settings = cell["production_solver_settings"]
        check_d24_settings(settings,backend,built.integer,seconds)
        solver = backend=="mosek" ? MosekTools.Optimizer : Gurobi.Optimizer
        optimizer = JuMP.optimizer_with_attributes(solver,settings...)
        objective_divisor = cell["objective_divisor"]
        audit_dir = mktempdir(root;prefix="native_check_",cleanup=false)
        (;model,receipt) = probe_d24_native!(built,joinpath(audit_dir,"native");
            case_sha256=source_sha,optimizer,objective_divisor)
        receipt["native_model_content_sha256"]==cell["native_model_content_sha256"] &&
            receipt["native_model_content_hash_scheme"]==cell["native_model_content_hash_scheme"] &&
            receipt["column_map_sha256"]==cell["column_map_sha256"] &&
            receipt["backend"]==cell["backend"] && receipt["solver_version"]==cell["solver_version"] &&
            receipt["objective_divisor"]==objective_divisor ||
            error("Fresh native model or original coordinate mapping differs")
        libraries = unique(realpath(path) for path in Libdl.dllist() if isfile(path) &&
            occursin(backend=="mosek" ? r"(?i)^mosek64[^/]*\.dll$" : r"(?i)^gurobi\d+\.dll$",basename(path)))
        length(libraries)==1 && native_sha(only(libraries))==cell["solver_library_sha256"] ||
            error("Frozen native solver library differs")
        receipt["native_settings"]==settings || error("Recorded native settings differ")
        for (setting,value) in settings
            JuMP.get_optimizer_attribute(model,setting)==value ||
                error("Frozen solver setting differs: $setting")
        end
        attempt = joinpath(attempts,position)
        mkdir(attempt)
        native_json(joinpath(attempt,"attempt.json"),Dict("position"=>position,
            "freeze_sha256"=>gate_sha,"seconds_limit"=>seconds,"native_readback"=>audit_dir,
            "effective_solver_settings"=>cell["production_solver_settings"],
            "objective_divisor"=>objective_divisor,
            "native_model_content_sha256"=>receipt["native_model_content_sha256"],
            "native_model_sha256"=>receipt["native_model_sha256"],"status"=>"RESERVED_ONE_ATTEMPT"))
        position_spec = joinpath(attempt,"position_spec.json")
        native_json(position_spec,merge(specs,Dict(
            "position_id"=>position,"source_case_sha256"=>source_sha,
            "profile_sha256"=>built.profile,"source_hashes"=>built.source_hashes,
            "scenario_delta_sha256"=>delta)))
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
        point = JuMP.has_values(model) ? JuMP.objective_value(model) : nothing
        backmap(value) = NativeG3Solver.original_currency_bound(value,objective_divisor)
        native_json(joinpath(attempt,"bound_point.json"),Dict(
            "target_id"=>position,
            "native_numeric_bound"=>backmap(numeric_bound)===nothing ? nothing : numeric_bound,
            "native_point_objective"=>backmap(point)===nothing ? nothing : point,
            "numeric_bound_original_currency"=>backmap(numeric_bound),
            "point_objective_original_currency"=>backmap(point),
            "qualification"=>"PENDING_ORIGINAL_REPLAY_AND_BOUND_PROOF",
            "exact_lower_bound"=>nothing,"exact_upper_bound"=>nothing))
        paths = Dict("position_spec.json"=>position_spec)
        if JuMP.has_values(model)
            merge!(paths,RegisteredD24Evidence.export_point!(attempt,built,position))
        end
        native_json(joinpath(attempt,"raw_output_sha256.json"),
            Dict(name=>native_sha(path) for (name,path) in paths))
    finally
        rm(lock)
    end
end

include("RunSeriesBPlusCore.jl")

if abspath(PROGRAM_FILE) == @__FILE__
    if length(ARGS)==8 && ARGS[1]=="--bplus-core"
        run_bplus_core(ARGS[2:end]...)
    elseif length(ARGS)==8 && ARGS[1]=="--t02"
        run_bplus_core(ARGS[2:end]...;t02=true)
    else
        length(ARGS)==7 || error("Usage: run_registered_d24.jl [--bplus-core|--t02] ROOT FREEZE FREEZE_SHA CASE_NATIVE_INPUTS NATIVE_CSV COST_BRIDGE POSITION")
        run_frozen_d24(ARGS...)
    end
end
