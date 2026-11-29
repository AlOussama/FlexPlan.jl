include("build_registered_d24.jl")
include("RegisteredD24Replay.jl")
import CSV

function main(args)
    length(args)==8 || error("Usage: replay_registered_d24.jl CASE CASE_SHA CSV_ROOT COST_BRIDGE POSITION_SPEC POINT POINT_SHA OUTPUT_E_DIRECTORY")
    case_path, case_sha, inputs, bridge, spec_path, point_path, point_sha, output = args
    bytes2hex(sha256(read(point_path)))==point_sha || error("Frozen point digest differs")
    spec = JSON.parsefile(spec_path)
    built = build_prepared_d24(case_path,case_sha,inputs,bridge,
        spec["target"],spec["build_alpha"],spec["integer"];scenario=spec["scenario"])
    built.profile==spec["profile_sha256"] && built.source_hashes==spec["source_hashes"] ||
        error("Original replay target differs")
    delta = hasproperty(built,:scenario_delta) ? built.scenario_delta["delta_sha256"] : nothing
    delta==spec["scenario_delta_sha256"] || error("Replay objective delta differs")
    point = RegisteredD24Replay.read_point(point_path,built.pm.model)
    result = RegisteredD24Replay.audit(built.pm.model,point)
    spectral = RegisteredD24Replay.spectral_replay(built,point)
    parent = realpath(dirname(abspath(output)))
    Sys.iswindows() && startswith(uppercase(replace(parent,'\\'=>'/')),"E:/") ||
        error("Replay output must resolve to E:")
    out = joinpath(parent,basename(output))
    mkdir(out)
    residual_path = joinpath(out,"original_row_residuals.csv")
    CSV.write(residual_path,result.rows)
    spectrum_path = joinpath(out,"original_spectral_residuals.csv")
    isempty(spectral) || CSV.write(spectrum_path,spectral)
    receipt = Dict("scope"=>"ORIGINAL_JUMP_COORDINATE_REPLAY",
        "status"=>result.passes && all(x->x.passes,spectral) ? "NUMERICAL_ROW_CHECK_PASSED" : "NUMERICAL_ROW_CHECK_FAILED",
        "optimizer_called"=>false,"point_sha256"=>point_sha,"case_sha256"=>case_sha,
        "profile_sha256"=>built.profile,"scenario_delta_sha256"=>delta,
        "position_spec_sha256"=>bytes2hex(sha256(read(spec_path))),
        "residual_sha256"=>bytes2hex(sha256(read(residual_path))),
        "spectral_residual_sha256"=>isempty(spectral) ? nothing : bytes2hex(sha256(read(spectrum_path))),
        "original_objective"=>result.objective,"rows"=>length(result.rows))
    open(io->JSON.print(io,receipt,2),joinpath(out,"replay_receipt.json"),"w")
end

if abspath(PROGRAM_FILE)==@__FILE__
    main(ARGS)
end
