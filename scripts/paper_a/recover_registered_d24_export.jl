include("probe_registered_d24_native.jl")
include("RegisteredD24Replay.jl")
include("RegisteredD24Evidence.jl")

function main(args)
    length(args)==9 || error("Usage: recover_registered_d24_export.jl FREEZE FREEZE_SHA CASE NATIVE_CSV COST_BRIDGE ATTEMPT SPEC_SHA POINT_SHA NEW_E_OUTPUT")
    gate_path,gate_sha,case_path,inputs,bridge,attempt,spec_sha,point_sha,output=args
    native_sha(gate_path)==gate_sha || error("Freeze digest differs")
    gate=JSON.parsefile(gate_path)
    gate["status"]=="T_FREEZE_PASS" || error("No admitted original run")
    spec_path=joinpath(attempt,"position_spec.json")
    point_path=joinpath(attempt,"full_primal.csv")
    native_sha(spec_path)==spec_sha && native_sha(point_path)==point_sha ||
        error("Source point or position spec differs")
    spec=JSON.parsefile(spec_path)
    position=spec["position_id"]
    reservation=JSON.parsefile(joinpath(attempt,"attempt.json"))
    reservation["position"]==position && reservation["freeze_sha256"]==gate_sha ||
        error("Attempt is not bound to the supplied independent freeze")
    cell=gate["cells"][position]
    cell["disposition"]=="READY_VERIFIED" || error("Position was not admitted")
    built=build_prepared_d24(case_path,cell["source_case_sha256"],inputs,bridge,
        spec["target"],spec["build_alpha"],spec["integer"];scenario=spec["scenario"])
    built.profile==cell["profile_sha256"] && built.source_hashes==cell["source_hashes"] ||
        error("Rebuilt original coordinate input identity differs")
    delta=hasproperty(built,:scenario_delta) ? built.scenario_delta["delta_sha256"] : nothing
    delta==cell["scenario_delta_sha256"] || error("Rebuilt objective delta differs")
    parent=realpath(dirname(abspath(output)))
    Sys.iswindows() && startswith(uppercase(replace(parent,'\\'=>'/')),"E:/") ||
        error("Output must resolve to E:")
    out=joinpath(parent,basename(output))
    mkdir(out)
    backend=cell["backend"]=="mosek" ? MosekTools.Optimizer : Gurobi.Optimizer
    optimizer=JuMP.optimizer_with_attributes(backend,cell["production_solver_settings"]...)
    (;receipt)=probe_d24_native!(built,joinpath(out,"native");case_sha256=cell["source_case_sha256"],
        optimizer,objective_divisor=cell["objective_divisor"])
    receipt["native_model_content_sha256"]==cell["native_model_content_sha256"] &&
        receipt["column_map_sha256"]==cell["column_map_sha256"] ||
        error("Rebuilt native content or original-to-native mapping differs")
    point=RegisteredD24Replay.read_point(point_path,built.pm.model)
    evaluate(x)=JuMP.value(v->point[v],x)
    exports=RegisteredD24Evidence.export_point!(out,built,position;evaluate)
    native_json(joinpath(out,"recovery_receipt.json"),Dict(
        "position"=>position,"freeze_sha256"=>gate_sha,"source_spec_sha256"=>spec_sha,
        "source_point_sha256"=>point_sha,"native_model_content_sha256"=>receipt["native_model_content_sha256"],
        "source_attempt_untouched"=>true,"optimizer_called"=>false,
        "exports_sha256"=>Dict(name=>native_sha(path) for (name,path) in exports)))
end

if abspath(PROGRAM_FILE)==@__FILE__
    main(ARGS)
end
