module T01TechnicalContract

import JSON
using SHA

const POSITION = "P-Q70-D24-DCP-C-G0-A2-PSD-EXACT_PSD"
const TECH_SUFFIX = ":/ResearchResults/FlexPlan_UC_GSCR/M2A_MACRO2_5D2D0AE/T01_TECHNICAL"
const MODE = "T01_ATTACH_UPDATE_READBACK_ONLY"
const FLOOR = 8 * 2^30
const RETENTION = 24 * 2^30
const CASE_SHA = "89d9cab1a8005ba411edfa76ddd5149357caa9dc6ebe63d75001cd92f779c5d3"
const PROFILE_SHA = "51365907275f9506fab0e65715b7547da7450a58b5c8a36b05a8a34130c5f9f9"
const BRIDGE_SHA = "ec344ecd4c191595b054f5d66474b82f8079069ee6fa2ef0c7e1223de436d8e5"
const ARCHIVE_RECEIPT_SHA = "3e31f999dc82573d75cf3b87b095bbd24d8b9b2489c4b87cd5e0d2b36e6e175f"
const RUNTIME = Dict("Project.toml"=>"30efd0627fd65a4ef11944e75b669bed0279c1b10ff72f802c66a0da86ceb25e",
    "Manifest-v1.11.toml"=>"89e4a3323bd8991280d7cac72b9f5fa4941765934201a70fc301b1097d3caa83")
const JULIA_SHA = "93b23a2e6b38fbd179c6ffa4bf80f0a820b3ee0a919ac253bba183f356a1364a"
const GUROBI_SHA = "8cb168a8766f157f9c5cac11764ec35c6dd68cf7fd9d9b5f830d3b8d2f82a9fc"

sha(path) = open(io -> bytes2hex(sha256(io)), path)
pathkey(path) = uppercase(replace(path, '\\'=>'/'))
bytecount(value) = value isa Integer && !(value isa Bool) && 0 <= value <= typemax(Int)

function identity_matches(m)
    get(m,"mode",nothing)==MODE &&
        get(m,"position",nothing)==POSITION && get(m,"route",nothing)=="unscaled_edge" &&
        get(m,"case_sha256",nothing)==CASE_SHA && get(m,"profile_sha256",nothing)==PROFILE_SHA &&
        get(m,"powerflow",nothing)=="DCP" && get(m,"target",nothing)=="G0" &&
        get(m,"alpha",nothing)===2 && get(m,"quota_pct",nothing)===70 && get(m,"hours",nothing)===24 &&
        get(m,"operator",nothing)=="SERIES_V1" && get(m,"source_row",nothing)===4 &&
        get(m,"route_instance",nothing)=="R0972" && get(m,"integer",nothing)===false &&
        get(m,"allow_optimize",nothing)===false && get(m,"allow_presolve",nothing)===false &&
        get(m,"productive_admission",nothing)===false && !haskey(m,"attempt_id") && !haskey(m,"resource_account")
end

function check_headroom(free, peak, margin, retained, ram, minimum_ram)
    all(bytecount,(free,peak,margin,retained,ram,minimum_ram)) && peak>0 && minimum_ram>0 ||
        error("T01 stage resource bounds are missing or invalid")
    free>=FLOOR && peak<=free-FLOOR && margin<=free-FLOOR-peak ||
        error("T01 qualified-volume headroom is below 8 GiB plus the stage peak and margin")
    retained<RETENTION && peak<=RETENTION-retained || error("T01 retained-stock cap exceeded")
    ram>=minimum_ram || error("T01 available RAM is below the bound for this stage")
    return nothing
end

function require_ordinals(keys, count)
    length(keys)==count && Set(keys)==Set(0:count-1) || error("T01 keyed native roster is incomplete or ambiguous")
    return nothing
end

function check_stage(gate, volume, stage)
    resources = gate["resources"]
    budget = resources["stages"][stage]
    free, ram = diskstat(volume).available, Sys.free_memory()
    retained = sum((filesize(joinpath(directory,name)) for root in resources["retention_roots"]
        if isdir(root) for (directory,_,names) in walkdir(root) for name in names);init=0)
    check_headroom(free,budget["peak_additional_bytes"],budget["margin_bytes"],retained,ram,budget["minimum_ram_bytes"])
    return (;stage, free_bytes=free, retained_bytes=retained, free_ram_bytes=ram)
end

function verify_gate(path, digest, output, config_path, case_path, archive_path)
    bytes = read(path)
    bytes2hex(sha256(bytes))==digest || error("T01 technical manifest digest mismatch")
    gate = JSON.parse(String(bytes))
    identity_matches(gate) || error("Wrong T01 test-only identity or production fields supplied")
    Sys.iswindows() && VERSION==v"1.11.5" || error("Wrong T01 runtime")
    drive = gate["custody_drive"]
    drive in ("E","D") || error("T01 custody must use an explicitly bound qualified drive")
    tech_root = drive*TECH_SUFFIX
    qualification = dirname(abspath(output))
    node = basename(qualification)
    occursin(r"^QUAL_[A-Z0-9_]+$",node) && basename(output)=="evidence" || error("Wrong T01 review output name")
    pathkey(realpath(qualification))==pathkey(joinpath(tech_root,node)) &&
        pathkey(realpath(dirname(qualification)))==pathkey(tech_root) && !ispath(output) ||
        error("T01 output must be new and resolve under the exact qualified technical root")
    pathkey(abspath(output))==pathkey(gate["output"]) || error("T01 output is not manifest bound")
    rights = gate["custody"]
    sha(rights["receipt_path"])==rights["sha256"] || error("T01 custody receipt digest mismatch")
    receipt = JSON.parsefile(rights["receipt_path"])
    pathkey(receipt["qualification_root"])==pathkey(qualification) &&
        all(k->get(receipt,k,false)===true,("write","reader_access","retention","backup","ssd","slot_isolation")) ||
        error("T01 technical custody/rights are not bound")
    monitor_path = joinpath(qualification,"monitor","monitor_session.json")
    deadline = time_ns()+5_000_000_000
    while !isfile(monitor_path) && time_ns()<deadline
        sleep(0.05)
    end
    monitor = JSON.parsefile(monitor_path)
    monitor["root_pid"]==getpid() && monitor["t01_manifest_sha256"]==digest &&
        sha(joinpath(dirname(monitor_path),"wall_guard_pending.json"))==monitor["wall_guard_checkpoint_sha256"] ||
        error("T01 child lacks a bound external guarded monitor")
    repo = realpath(joinpath(@__DIR__,"..",".."))
    source = gate["source"]
    readchomp(`git -C $repo rev-parse HEAD`)==source["commit"] &&
        readchomp(`git -C $repo log -1 --format=%T`)==source["tree"] || error("T01 producer changed")
    patch = read(`git -C $repo diff --binary HEAD --`)
    bytes2hex(sha256(patch))==source["tracked_diff_sha256"] || error("T01 tracked diff changed")
    hashes = source["files"]
    required = ("T01TechnicalContract.jl","T01NativeEvidence.jl","run_registered_d24.jl","RunSeriesBPlusCore.jl",
        "qualify_macro2_d24.jl","probe_registered_d24_native.jl","G3NativeReadback.jl",
        "build_registered_d24.jl","SeriesBPlusResultEvidence.jl","RegisteredD24Evidence.jl",
        "RegisteredOriginalCoordinates.jl","Measure-SeriesBPlusRun.ps1","SeriesBPlusWallGuard.cs")
    all(n->haskey(hashes,"scripts/paper_a/"*n),required) || error("Incomplete T01 changed-path source manifest")
    for (name,expected) in hashes
        file = realpath(joinpath(repo,name))
        startswith(pathkey(file),pathkey(repo)*"/") && sha(file)==expected || error("T01 source differs: $name")
    end
    all((sha(joinpath(repo,n))==expected for (n,expected) in RUNTIME)) &&
        realpath(Base.active_project())==realpath(joinpath(repo,"Project.toml")) &&
        sha(joinpath(Sys.BINDIR,Base.julia_exename()))==JULIA_SHA || error("T01 runtime bytes differ")
    sha(case_path)==CASE_SHA && sha(config_path)==gate["config_sha256"] &&
        sha(archive_path)==ARCHIVE_RECEIPT_SHA || error("T01 input, config or archive bytes differ")
    config = JSON.parsefile(config_path)
    archive = JSON.parsefile(archive_path)
    for (name,digest) in archive["source_hashes"]
        file = endswith(name,"cost_bridge_candidate.csv") ? config["cost_bridge"] : joinpath(config["native_csv_dir"],name)
        sha(file)==digest || error("T01 input changed: $name")
    end
    sha(config["cost_bridge"])==BRIDGE_SHA || error("T01 cost bridge differs")
    roots = gate["resources"]["retention_roots"]
    account = "ResearchResults/FlexPlan_UC_GSCR/M2A_S3_S4_BPLUS_669D01D_20261205"
    expected_roots = ["E:/"*account,"D:/"*account,
        "E:/ResearchResults/FlexPlan_UC_GSCR/M2A_S3_S4_BPLUS_REDUCED_20261211",tech_root]
    sort(pathkey.(roots))==sort(pathkey.(expected_roots)) || error("T01 retained-stock scope differs")
    return gate
end

end
