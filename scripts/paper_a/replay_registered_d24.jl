include("build_registered_d24.jl")
include("RegisteredD24Replay.jl")
include("RegisteredD24Evidence.jl")
import CSV

function main(args)
    length(args)==11 || error("Usage: replay_registered_d24.jl CASE CASE_SHA CSV_ROOT COST_BRIDGE POSITION_SPEC SPEC_SHA POINT POINT_SHA COORDINATES COORDINATES_SHA OUTPUT_E_DIRECTORY")
    case_path, case_sha, inputs, bridge, spec_path, spec_sha, point_path, point_sha,
        coords_path, coords_sha, output = args
    bytes2hex(sha256(read(spec_path)))==spec_sha || error("Frozen replay specification digest differs")
    bytes2hex(sha256(read(point_path)))==point_sha || error("Frozen point digest differs")
    bytes2hex(sha256(read(coords_path)))==coords_sha || error("Frozen coordinates digest differs")
    spec = JSON.parsefile(spec_path)
    series = get(spec,"operator",nothing)=="SERIES_V1"
    !series || spec["policy"]=="SERIES_PSD" || error("unsupported original replay policy")
    built = build_prepared_d24(case_path,case_sha,inputs,bridge,
        spec["target"],spec["build_alpha"],spec["integer"];scenario=spec["scenario"],series,bplus_core=series)
    built.profile==spec["profile_sha256"] && built.source_hashes==spec["source_hashes"] ||
        error("Original replay target differs")
    delta = hasproperty(built,:scenario_delta) ? built.scenario_delta["delta_sha256"] : nothing
    delta==spec["scenario_delta_sha256"] || error("Replay objective delta differs")
    coordinates = [(;snapshot=row.snapshot,container=String(row.container),coordinate=String(row.coordinate),
        variable_index=row.variable_index) for row in CSV.File(coords_path;
        types=Dict(:snapshot=>Int,:container=>String,:coordinate=>String,:variable_index=>Int))]
    coordinates==RegisteredD24Evidence.original_coordinates(built) ||
        error("Rebuilt original variable mapping differs")
    point = RegisteredD24Replay.read_point(point_path,built.pm.model)
    result = RegisteredD24Replay.audit(built.pm.model,point)
    raw = series ? JSON.parsefile(case_path) : nothing
    passive_operator = series ? t -> FP.PaperADiagnostics.series_incidence(raw,t) : nothing
    spectral = RegisteredD24Replay.spectral_replay(built,point;passive_operator)
    vector = series && built.target=="M0-ALL" ?
        RegisteredD24Replay.series_vector_replay(built,point,raw,FP.PaperADiagnostics.series_incidence) :
        NamedTuple[]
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
    receipt = Dict("scope"=>"ORIGINAL_JUMP_COORDINATE_REPLAY",
        "status"=>result.passes && all(x->x.passes,spectral) ? "NUMERICAL_ROW_CHECK_PASSED" : "NUMERICAL_ROW_CHECK_FAILED",
        "optimizer_called"=>false,"point_sha256"=>point_sha,"case_sha256"=>case_sha,
        "profile_sha256"=>built.profile,"scenario_delta_sha256"=>delta,
        "position_spec_sha256"=>spec_sha,"coordinate_map_sha256"=>coords_sha,
        "residual_sha256"=>bytes2hex(sha256(read(residual_path))),
        "spectral_residual_sha256"=>isempty(spectral) ? nothing : bytes2hex(sha256(read(spectrum_path))),
        "original_vector_diagnostic_sha256"=>isempty(vector) ? nothing : bytes2hex(sha256(read(vector_path))),
        "original_vector_acceptance"=>isempty(vector) ? nothing : "INDEPENDENT_REVIEW_PENDING",
        "original_objective"=>result.objective,"rows"=>length(result.rows))
    open(io->JSON.print(io,receipt,2),joinpath(out,"replay_receipt.json"),"w")
end

if abspath(PROGRAM_FILE)==@__FILE__
    main(ARGS)
end
