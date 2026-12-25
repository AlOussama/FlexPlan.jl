module ResearchWorkflow

include("T01ProductionContract.jl")
include("T01ResearchAdmission.jl")
using .T01ProductionContract: JSON, atomic_record, clock_utc, digest, integer, json,
    no_reparse, object, require, sha

const ROOT = dirname(dirname(@__DIR__))
const SCHEMA = "paper_a.research_run_manifest.v1"
const PLATFORM_PLAN = joinpath(@__DIR__, "research_platforms.json")
const PHASE_SECTIONS = (
    preflight=("identity", "authorization", "inputs_model", "execution_freeze", "resources_preflight"),
    terminal=("terminal",),
    acceptance=("scientific_acceptance",),
    preservation=("preservation",),
)

git(args...) = Cmd(["git", "-C", ROOT, args...])

function checked_file(root, relative)
    require(relative isa AbstractString &&
        occursin(r"^[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)*$", relative),
        "Expected a relative, slash-separated artifact path")
    parts = split(relative, '/')
    require(all(p -> !(p in (".", "..")) && !endswith(p, "."), parts), "Unsafe artifact path")
    path = joinpath(root, parts...)
    if Sys.iswindows()
        no_reparse(path)
    else
        require(realpath(path) == path, "Artifact path is noncanonical")
    end
    require(isfile(path), "Artifact is missing or is not a regular file")
    return path
end

function pinned_json(path, expected)
    require(digest(expected), "An exact SHA-256 pin is required")
    bytes = read(path)
    require(sha(bytes) == expected, "Pinned JSON differs")
    return json(bytes)
end

"""Read and verify a local checkout, effective lock and sealed base sources without loading JuMP."""
function bootstrap(commit, tree, diff_sha, source_manifest, manifest_sha)
    require(readchomp(git("rev-parse", "HEAD")) == commit &&
        readchomp(git("log", "-1", "--format=%T")) == tree &&
        sha(read(git("diff", "--binary", "HEAD", "--"))) == diff_sha,
        "Checkout or tracked delta differs")
    manifest = pinned_json(source_manifest, manifest_sha)
    require(manifest["schema"] == "paper_a.t01.production_sources.v1",
        "Expected the sealed T01 source manifest")
    entries = manifest["files"]
    names = [entry["path"] for entry in entries]
    require(!isempty(names) && issorted(names) && allunique(uppercase.(names)),
        "Source manifest is empty, unordered or contains duplicates")
    for entry in entries
        require(sha(checked_file(ROOT, entry["path"])) == entry["sha256"],
            "Source file differs: $(entry["path"])")
    end
    project = joinpath(ROOT, "Project.toml")
    lock = joinpath(ROOT, "Manifest-v1.11.toml")
    require(VERSION == v"1.11.5" && Base.active_project() == project &&
        Base.project_file_manifest_path(project) == lock &&
        sha(joinpath(Sys.BINDIR, Base.julia_exename())) == T01ProductionContract.SHA_JULIA &&
        all(name -> name in names, ("Project.toml", "Manifest-v1.11.toml")),
        "Actual Julia binary, project or effective lock differs")
    return (; mode="NO_SOLVE", commit, tree, diff_sha256=diff_sha, manifest_sha256=manifest_sha,
        source_files=length(entries), julia_version=string(VERSION), project_sha256=sha(project),
        lock_sha256=sha(lock), admission="HOLD")
end

"""Inspect local T01 readiness without acquiring a slot, opening a solver or writing evidence."""
function preflight()
    proposal = Dict("external_wall_ms"=>1_800_000, "pre_bound_ms"=>240_000,
        "solver_limit_s"=>1_200, "normal_tail_bound_ms"=>180_000, "termination_reserve_ms"=>180_000)
    T01ProductionContract.time_budget(proposal)
    facts = if Sys.iswindows()
        target = T01ResearchAdmission.ROOT
        parent = dirname(target)
        lock = joinpath(T01ProductionContract.LEGACY, "production_active")
        (; observed_utc=clock_utc(), available_ram_bytes=Int(Sys.free_memory()),
            d_available_bytes=isdir(parent) ? Base.Filesystem.diskstat(parent).available : nothing,
            production_root_present=isdir(target),
            ledger_present=isdir(joinpath(target, "BPLUS_CORE_ATTEMPTS")),
            global_lock_observed_present=isdir(dirname(lock)) ? (ispath(lock) || islink(lock)) : nothing)
    end
    return (; mode="NO_SOLVE", schema="paper_a.research_admission.v2", status="HOLD",
        reason="DOCUMENTED_SGOV_OWNER_APPROVAL_AND_AFFECTED_EXECUTION_FREEZE_REQUIRED",
        candidate_time_budget=proposal, local_observation=facts)
end

function artifact_ref(root, relative; role, encoding, rights)
    path = checked_file(root, relative)
    return Dict("path"=>relative, "role"=>role, "bytes"=>filesize(path), "sha256"=>sha(path),
        "encoding"=>encoding, "rights"=>rights)
end

function verify_artifacts(root, artifacts)
    paths = Set{String}()
    require(artifacts isa AbstractVector, "Expected artifact reference list")
    for ref in artifacts
        require(object(ref, ("path", "role", "bytes", "sha256", "encoding", "rights")) &&
            all(k -> ref[k] isa AbstractString && !isempty(strip(ref[k])),
                ("path", "role", "encoding", "rights")) &&
            integer(ref["bytes"]) && ref["bytes"] >= 0 && digest(ref["sha256"]),
            "Invalid artifact reference")
        key = uppercase(ref["path"])
        require(!(key in paths), "Duplicate artifact path")
        push!(paths, key)
        path = checked_file(root, ref["path"])
        require(filesize(path) == ref["bytes"] && sha(path) == ref["sha256"],
            "Artifact size or SHA-256 differs")
    end
end

function validate_sections(value)
    if value isa AbstractDict
        all(k -> k isa AbstractString, keys(value)) || error("Expected string JSON keys")
        foreach(validate_sections, values(value))
    elseif value isa AbstractVector
        foreach(validate_sections, value)
    else
        require(value === nothing || value isa Union{AbstractString,Bool} ||
            (value isa Real && isfinite(value)), "Invalid JSON data")
    end
end

phase_file(phase) = "research_run_manifest_$(phase).json"

function read_phase(root, phase::Symbol, expected_sha)
    doc = pinned_json(checked_file(root, phase_file(phase)), expected_sha)
    check_phase(root, phase, doc)
    return doc
end

function check_phase(root, phase, doc)
    sections = getproperty(PHASE_SECTIONS, phase)
    require(object(doc, ("schema", "phase", "recorded_utc", "links", "sections", "artifacts")) &&
        doc["schema"] == SCHEMA && doc["phase"] == string(phase) &&
        object(doc["sections"], sections) && all(x -> x isa AbstractDict, values(doc["sections"])),
        "Invalid research manifest phase")
    T01ProductionContract.timekey(doc["recorded_utc"])
    validate_sections(doc["sections"])
    keys_required = phase === :preflight ? () :
        phase === :terminal ? ("preflight",) : ("preflight", "terminal")
    links = doc["links"]
    require(object(links, keys_required) && all(digest, values(links)), "Invalid predecessor phase pins")
    if haskey(links, "preflight")
        prior = pinned_json(checked_file(root, phase_file(:preflight)), links["preflight"])
        require(prior["schema"] == SCHEMA && prior["phase"] == "preflight", "Invalid preflight link")
    end
    if haskey(links, "terminal")
        terminal = pinned_json(checked_file(root, phase_file(:terminal)), links["terminal"])
        require(terminal["schema"] == SCHEMA && terminal["phase"] == "terminal" &&
            terminal["links"]["preflight"] == links["preflight"], "Invalid terminal phase link")
    end
    verify_artifacts(root, doc["artifacts"])
end

"""Append one immutable phase beside an existing attempt. The caller owns custody and rights."""
function write_phase!(root, phase::Symbol; sections, artifacts, links=Dict{String,String}())
    canonical = realpath(root)
    require(isdir(canonical), "The existing attempt directory is required")
    if Sys.iswindows()
        no_reparse(abspath(root))
    else
        require(abspath(root) == canonical, "The attempt directory is noncanonical")
    end
    doc = Dict("schema"=>SCHEMA, "phase"=>string(phase), "recorded_utc"=>clock_utc(),
        "links"=>links, "sections"=>sections, "artifacts"=>artifacts)
    check_phase(canonical, phase, doc)
    path = atomic_record(joinpath(canonical, phase_file(phase)), doc)
    return (; path, sha256=sha(path))
end

function cli(args)
    command, parameters... = args
    result = if command == "bootstrap" && length(parameters) == 5
        bootstrap(parameters...)
    elseif command == "preflight" && isempty(parameters)
        preflight()
    elseif command == "platforms" && isempty(parameters)
        json(read(PLATFORM_PLAN))
    elseif command == "check-admission" && length(parameters) == 5
        T01ResearchAdmission.read_only_preflight(parameters...)
    elseif command == "read-phase" && length(parameters) == 3
        read_phase(parameters[1], Symbol(parameters[2]), parameters[3])
    else
        error("Use bootstrap COMMIT TREE DIFF_SHA SOURCE_MANIFEST MANIFEST_SHA, preflight, platforms, check-admission DECISION CASE INPUTS BRIDGE MONITOR, or read-phase ATTEMPT PHASE PHASE_SHA")
    end
    println(JSON.json(result))
end

end

if abspath(PROGRAM_FILE) == @__FILE__
    ResearchWorkflow.cli(ARGS)
end
