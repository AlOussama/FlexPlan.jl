include("build_registered_d24.jl")
include("RegisteredD24Replay.jl")
include("RegisteredD24Evidence.jl")
import CSV
include("T01ProductionContract.jl")

function t01_k03_payload(rows)
    io=IOBuffer()
    CSV.write(io,rows)
    return take!(io)
end

function write_t01_k03(out,custody,result,spectral,receipt)
    attempt=dirname(out)
    T01ProductionContract.no_reparse(attempt)
    observed=sum(filesize(joinpath(dir,n)) for (dir,_,files) in walkdir(attempt;follow_symlinks=false) for n in files;init=Int128(0))
    files=Dict("original_row_residuals.csv"=>t01_k03_payload(result.rows),
        "original_spectral_residuals.csv"=>t01_k03_payload(spectral))
    receipt["residual_sha256"]=T01ProductionContract.sha(files["original_row_residuals.csv"])
    receipt["spectral_residual_sha256"]=T01ProductionContract.sha(files["original_spectral_residuals.csv"])
    receipt["original_vector_diagnostic_sha256"]=nothing
    receipt["original_vector_acceptance"]=nothing
    files["replay_receipt.json"]=collect(codeunits(JSON.json(receipt)))
    projected=observed+sum(length,values(files))
    budget=custody["resources"]["stage_peak_budget_bytes"]["persistence"]
    projected<=budget || error("T01 K03 needs at least $projected total attempt bytes; signed persistence budget is $budget bytes")
    T01ProductionContract.current_resources(custody,"persistence";active_bytes=observed)
    pending=out*".pending"
    !ispath(out) && !ispath(pending) || error("T01 K03 residual or pending output already exists")
    mkdir(pending)
    for (name,bytes) in files
        write(joinpath(pending,name),bytes)
    end
    T01ProductionContract.promote(pending,out)
    return out
end

function checked_replay_bytes(path, expected_sha, label)
    bytes = read(path)
    bytes2hex(sha256(bytes))==expected_sha || error("Frozen $label digest differs")
    return bytes
end

function t01_k03_same_folder(path, folder)
    T01ProductionContract.no_reparse(path)
    return T01ProductionContract.pathkey(dirname(realpath(path)))==T01ProductionContract.pathkey(folder)
end

function main(args)
    length(args)==11 || error("Usage: replay_registered_d24.jl CASE CASE_SHA CSV_ROOT COST_BRIDGE POSITION_SPEC SPEC_SHA POINT POINT_SHA COORDINATES COORDINATES_SHA OUTPUT_DIRECTORY")
    case_path, case_sha, inputs, bridge, spec_path, spec_sha, point_path, point_sha,
        coords_path, coords_sha, output = args
    spec_bytes = checked_replay_bytes(spec_path,spec_sha,"replay specification")
    point_bytes = checked_replay_bytes(point_path,point_sha,"point")
    coords_bytes = checked_replay_bytes(coords_path,coords_sha,"coordinates")
    spec = JSON.parse(String(spec_bytes))
    series = get(spec,"operator",nothing)=="SERIES_V1"
    !series || spec["policy"]=="SERIES_PSD" || error("unsupported original replay policy")
    t01=get(spec,"t01_route",nothing)=="G0-FULL-EDGE/unscaled_edge"
    if t01
        T01ProductionContract.no_reparse(spec_path)
        canonical_spec=realpath(spec_path)
        folder=dirname(canonical_spec)
        attempt=dirname(folder)
        custody=spec["t01_k03_custody"]
        k03_out=T01ProductionContract.k03_target(attempt,output,spec["result_index"],custody["production_root"])
        !ispath(k03_out) && !ispath(k03_out*".pending") || error("T01 K03 output already exists or is pending")
        run=JSON.parsefile(joinpath(attempt,"t01_integrated_terminal.json"))
        claim=JSON.parsefile(joinpath(attempt,"t01_single_claim.json"))
        all(x->t01_k03_same_folder(x,folder),(point_path,coords_path)) &&
            claim["gate_sha256"]==spec["gate_sha256"] && claim["attempt_id"]==spec["attempt_id"]==basename(attempt) &&
            basename(folder)=="original_result_$(spec["result_index"])" &&
            basename(point_path)=="full_primal.csv" && basename(coords_path)=="variable_coordinates.csv" &&
            point_sha==spec["full_primal_sha256"] && coords_sha==spec["variable_coordinates_sha256"] &&
            any(x->x["file"]==relpath(canonical_spec,attempt) && x["sha256"]==spec_sha,run["inventory"]) &&
            bytes2hex(sha256(read(joinpath(folder,"t01_original_cost_reconciliation.json"))))==spec["original_cost_sha256"] &&
            case_sha==spec["case_sha256"] && bytes2hex(sha256(read(bridge)))==spec["cost_bridge_sha256"] &&
            series && spec["target"]=="G0" && spec["build_alpha"]==2 && spec["integer"]===false &&
            spec["objective_divisor"]==1 || error("T01 K03 original terminal identity differs")
    end
    built = build_prepared_d24(case_path,case_sha,inputs,bridge,
        spec["target"],spec["build_alpha"],spec["integer"];scenario=spec["scenario"],series,bplus_core=series,
        macro2_route=t01 ? :unscaled_edge : nothing)
    built.profile==spec["profile_sha256"] && built.source_hashes==spec["source_hashes"] ||
        error("Original replay target differs")
    delta = hasproperty(built,:scenario_delta) ? built.scenario_delta["delta_sha256"] : nothing
    delta==spec["scenario_delta_sha256"] || error("Replay objective delta differs")
    coordinates = [(;snapshot=row.snapshot,container=String(row.container),coordinate=String(row.coordinate),
        variable_index=row.variable_index) for row in CSV.File(IOBuffer(coords_bytes);
        types=Dict(:snapshot=>Int,:container=>String,:coordinate=>String,:variable_index=>Int))]
    coordinates==RegisteredD24Evidence.original_coordinates(built) ||
        error("Rebuilt original variable mapping differs")
    point = RegisteredD24Replay.read_point(IOBuffer(point_bytes),built.pm.model)
    result = RegisteredD24Replay.audit(built.pm.model,point)
    raw = series ? JSON.parsefile(case_path) : nothing
    passive_operator = series ? t -> FP.PaperADiagnostics.series_incidence(raw,t) : nothing
    spectral = RegisteredD24Replay.spectral_replay(built,point;passive_operator)
    t01 && length(spectral)!=24 && error("Incomplete T01 original H-block replay")
    vector = series && built.target=="M0-ALL" ?
        RegisteredD24Replay.series_vector_replay(built,point,raw,FP.PaperADiagnostics.series_incidence) :
        NamedTuple[]
    receipt = Dict("scope"=>"ORIGINAL_JUMP_COORDINATE_REPLAY",
        "status"=>result.passes && all(x->x.passes,spectral) ? "NUMERICAL_ROW_CHECK_PASSED" : "NUMERICAL_ROW_CHECK_FAILED",
        "optimizer_called"=>false,"point_sha256"=>point_sha,"case_sha256"=>case_sha,
        "profile_sha256"=>built.profile,"scenario_delta_sha256"=>delta,
        "position_spec_sha256"=>spec_sha,"coordinate_map_sha256"=>coords_sha,
        "original_objective"=>result.objective,"rows"=>length(result.rows))
    t01 && return write_t01_k03(k03_out,custody,result,spectral,receipt)
    parent = realpath(dirname(abspath(output)))
    Sys.iswindows() && startswith(uppercase(replace(parent,'\\'=>'/')),"E:/") ||
        error("Replay output must resolve to E:")
    out = joinpath(parent,basename(output))
    mkdir(out)
    residual_path = joinpath(out,"original_row_residuals.csv")
    CSV.write(residual_path,result.rows)
    spectrum_path = joinpath(out,"original_spectral_residuals.csv")
    isempty(spectral) || CSV.write(spectrum_path,spectral)
    vector_path = joinpath(out,"original_m0_vector_diagnostics.csv")
    isempty(vector) || CSV.write(vector_path,vector)
    merge!(receipt,Dict("residual_sha256"=>bytes2hex(sha256(read(residual_path))),
        "spectral_residual_sha256"=>isempty(spectral) ? nothing : bytes2hex(sha256(read(spectrum_path))),
        "original_vector_diagnostic_sha256"=>isempty(vector) ? nothing : bytes2hex(sha256(read(vector_path))),
        "original_vector_acceptance"=>isempty(vector) ? nothing : "INDEPENDENT_REVIEW_PENDING"))
    open(io->JSON.print(io,receipt,2),joinpath(out,"replay_receipt.json"),"w")
end

if abspath(PROGRAM_FILE)==@__FILE__
    main(ARGS)
end
