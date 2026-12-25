module ResearchIntegration

include("ResearchWorkflow.jl")
using TOML
using .ResearchWorkflow: checked_file, pinned_json, read_phase
using .ResearchWorkflow.T01ProductionContract: JSON, digest, integer, object, require, sha,
    valid_time

const W = ResearchWorkflow
const ROOTS = ("01_Input", "02_Intermediate", "03_Results", "scratch")
const PHASES = (:preflight, :terminal, :acceptance, :preservation)
const HOST_SCHEMA = "paper_a.resolved_research_host.v1"
const BUDGET_SCHEMA = "paper_a.study_envelope.v1"

mount_name(s) = replace(s, r"\\[0-7]{3}" => m -> string(Char(parse(Int, m[2:end]; base=8))))

function linux_mounts(lines)
    map(lines) do line
        left, right = split(line, " - "; limit=2)
        a, b = split(left), split(right)
        (; id=a[1], device=a[3], path=mount_name(a[5]), options=split(a[6], ','),
            filesystem=b[1])
    end
end

function enclosing_mount(path, mounts)
    candidates = filter(m -> m.path == "/" || path == m.path || startswith(path, m.path * "/"), mounts)
    longest = maximum(length(m.path) for m in candidates)
    return only(filter(m -> length(m.path) == longest, candidates))
end

function linux_root(ref, mounts; writable)
    require(object(ref, ("path", "mount_id", "device", "filesystem")) &&
        ref["path"] isa String && isabspath(ref["path"]), "Expected a resolved absolute root")
    path = ref["path"]
    require(isdir(path) && realpath(path) == path, "Missing or noncanonical root")
    mount = enclosing_mount(path, mounts)
    require(mount.id == ref["mount_id"] && mount.device == ref["device"] &&
        mount.filesystem == ref["filesystem"], "Root mount identity differs")
    require(mount.filesystem in ("ext4", "xfs", "btrfs"), "Expected an ordinary Linux disk filesystem")
    flags = writable ? 0x07 : 0x05
    require((!writable || "rw" in mount.options) &&
        ccall(:access, Cint, (Cstring, Cint), path, flags) == 0, "Root permissions differ")
    return (; path, mount)
end

function exact_file(path, expected)
    require(path isa String && isabspath(path) && isfile(path) && realpath(path) == path &&
        digest(expected) && sha(path) == expected, "Pinned file path or bytes differ")
    return path
end

function exact_sources(source, root)
    require(object(source, ("commit", "tree", "manifest", "manifest_sha256")), "Invalid source freeze")
    git(args...) = Cmd(["git", "-C", root, args...])
    require(source["commit"] == readchomp(git("rev-parse", "HEAD")) &&
        source["tree"] == readchomp(git("rev-parse", "HEAD^{tree}")) &&
        isempty(read(git("diff", "--binary", "HEAD", "--"))), "Checkout differs from source freeze")
    manifest = pinned_json(exact_file(source["manifest"], source["manifest_sha256"]),
        source["manifest_sha256"])
    require(object(manifest, ("schema", "files")) &&
        manifest["schema"] == "paper_a.research_execution_sources.v1", "Expected an exact execution inventory")
    names = [entry["path"] for entry in manifest["files"]]
    required = ("scripts/paper_a/ResearchIntegration.jl", "scripts/paper_a/ResearchWorkflow.jl",
        "scripts/paper_a/T01ResearchAdmission.jl", "scripts/paper_a/T01ProductionContract.jl",
        "scripts/paper_a/research_platforms.json")
    require(issorted(names) && allunique(names) && all(name -> name in names, required),
        "Incomplete or ambiguous execution inventory")
    for entry in manifest["files"]
        require(object(entry, ("path", "sha256")) &&
            sha(checked_file(root, entry["path"])) == entry["sha256"], "Execution inventory differs")
    end
    return length(names)
end

function exact_environment(env, profile)
    fields = ("project", "project_sha256", "lock", "lock_sha256", "julia_sha256",
        "native_library", "native_library_sha256")
    require(object(env, fields), "Incomplete runtime binding")
    options = Base.JLOptions()
    require(options.startupfile == 2 && options.use_compiled_modules == 2 &&
        string(VERSION) == profile["julia"], "Julia version or startup mode differs")
    exact_file(joinpath(Sys.BINDIR, Base.julia_exename()), env["julia_sha256"])
    project = exact_file(env["project"], env["project_sha256"])
    lock = exact_file(env["lock"], env["lock_sha256"])
    require(Base.active_project() == project && Base.project_file_manifest_path(project) == lock,
        "Active Julia project or effective lock differs")
    locked = only(TOML.parsefile(lock)["deps"]["Gurobi"])
    require(locked["version"] == split(profile["wrapper"])[end], "Locked Gurobi wrapper differs")
    exact_file(env["native_library"], env["native_library_sha256"])
end

function study_budget(r; elapsed_ms=0)
    require(r isa AbstractDict && get(r, "schema", nothing) == BUDGET_SCHEMA,
        "Expected the versioned study envelope")
    fields = ("external_wall_ms", "pre_bound_ms", "solver_limit_s", "normal_tail_bound_ms",
        "termination_reserve_ms", "claim_setup_ms", "k03_ms", "archive_ms",
        "memory_bytes", "swap_bytes", "disk_bytes")
    require(object(r, ("schema", fields...)) &&
        all(k -> integer(r[k]) && (k == "swap_bytes" ? r[k] >= 0 : r[k] > 0), fields) &&
        integer(elapsed_ms) && elapsed_ms >= 0, "Invalid study quantities")
    w, p, n, t, reserve, setup, replay, archive = Int128.([r[k] for k in fields[1:8]])
    require(p + 1000n + t + reserve <= w && elapsed_ms <= p &&
        elapsed_ms + 1000n + t + reserve <= w, "Study wall or optimizer-entry budget exceeded")
    charged = setup + w
    occupied = charged + replay + archive
    require(occupied <= typemax(Int64), "Study envelope exceeds accounting range")
    return (; guarded_ms=Int64(w), attempt_reservation_ms=Int64(charged),
        occupied_reservation_ms=Int64(occupied), normal_cutoff_ms=Int64(w-reserve))
end

"""Check measured boundary facts supplied by the existing admission and guard interfaces."""
function check_entry(envelope, decision, now; elapsed_ms, setup_ms, remaining_ms,
        provider_remaining_ms, memory_available, disk_available, guard_armed, slot_matches)
    budget = study_budget(envelope; elapsed_ms)
    require(guard_armed === true && slot_matches === true && integer(setup_ms) &&
        0 <= setup_ms <= envelope["claim_setup_ms"], "Guard, slot or measured setup differs")
    require(integer(memory_available) && memory_available >= envelope["memory_bytes"] &&
        integer(disk_available) && disk_available >= envelope["disk_bytes"],
        "Current memory or disk is insufficient")
    occupied_remaining = budget.occupied_reservation_ms - envelope["claim_setup_ms"] - elapsed_ms
    require(integer(remaining_ms) && remaining_ms >= budget.occupied_reservation_ms &&
        integer(provider_remaining_ms) && provider_remaining_ms >= occupied_remaining,
        "Account or provider lifetime is insufficient")
    valid_time(decision, now; remaining_ms=Int128(budget.guarded_ms)-elapsed_ms)
    return budget
end

function measured_debit(setup_ms, guarded_elapsed_ms)
    require(all(x -> integer(x) && x >= 0, (setup_ms, guarded_elapsed_ms)),
        "Invalid measured setup or terminal elapsed")
    actual = Int128(setup_ms) + guarded_elapsed_ms
    require(actual <= typemax(Int64), "Measured debit exceeds accounting range")
    return Int64(actual)
end

"""Check the evidence boundary for a reserved pre-optimizer recovery, without authorizing one."""
function check_recovery(reservation, terminal; remaining_ms, provider_remaining_ms)
    fields = ("initial", "recovery", "scope_sha256", "changed_executable_sha256",
        "affected_acceptance_sha256", "envelope")
    require(object(reservation, fields), "No exact recovery reservation")
    initial, next = reservation["initial"], reservation["recovery"]
    require(all(W.T01ProductionContract.id, (initial, next)) && uppercase(initial) != uppercase(next) &&
        all(k -> digest(reservation[k]), fields[3:5]), "Invalid recovery identity or acceptance")
    require(object(terminal, ("attempt", "scope_sha256", "executable_sha256", "terminal_sha256",
        "entry_guard_sha256", "optimizer_called", "presolve_called", "tree_empty",
        "settled_actual_ms", "slot_reconciled")) &&
        terminal["attempt"] == initial && terminal["scope_sha256"] == reservation["scope_sha256"] &&
        all(k -> digest(terminal[k]), ("executable_sha256", "terminal_sha256", "entry_guard_sha256")) &&
        terminal["executable_sha256"] != reservation["changed_executable_sha256"] &&
        terminal["optimizer_called"] === false && terminal["presolve_called"] === false &&
        terminal["tree_empty"] === true && terminal["slot_reconciled"] === true &&
        integer(terminal["settled_actual_ms"]) && terminal["settled_actual_ms"] > 0,
        "Recovery requires complete settled pre-entry evidence")
    budget = study_budget(reservation["envelope"])
    require(integer(remaining_ms) && integer(provider_remaining_ms) &&
        remaining_ms >= budget.occupied_reservation_ms &&
        provider_remaining_ms >= budget.occupied_reservation_ms, "Recovery reservation is unavailable")
    return (; mode="NO_SOLVE", recovery=next, budget, admission="HOLD")
end

"""Resolve the selected Linux descriptor without claiming a slot or importing a solver."""
function inspect_host(descriptor, pin)
    require(Sys.islinux(), "The portable candidate requires Linux. Use the existing T01 path on Windows.")
    doc = pinned_json(descriptor, pin)
    fields = ("schema", "profile", "hostname", "uid", "roots", "artifacts", "rights",
        "archive_receipt_sha256", "source", "environment", "case_ref_sha256", "envelope")
    require(object(doc, fields) && doc["schema"] == HOST_SCHEMA, "Invalid host descriptor")
    profile = W.json(read(W.PLATFORM_PLAN))["cloud"]
    require(doc["profile"] == profile["id"] && doc["hostname"] == gethostname() &&
        integer(doc["uid"]) && doc["uid"] == ccall(:getuid, Cuint, ()) ==
        ccall(:geteuid, Cuint, ()), "Host or writer identity differs")
    require(object(doc["roots"], ROOTS) && digest(doc["archive_receipt_sha256"]) &&
        digest(doc["case_ref_sha256"]), "Incomplete root, archive or case binding")
    source_files = exact_sources(doc["source"], W.ROOT)
    exact_environment(doc["environment"], profile)
    mounts = linux_mounts(readlines("/proc/self/mountinfo"))
    roots = Dict(key => linux_root(doc["roots"][key], mounts; writable=key in ("03_Results", "scratch"))
        for key in ROOTS)
    scratch = roots["scratch"].path
    require(all(key -> let path = roots[key].path
            path != scratch && !startswith(path, scratch * "/") && !startswith(scratch, path * "/")
        end, ROOTS[1:3]), "Scratch overlaps a data root")
    rights = doc["rights"]
    require(object(rights, ("path", "sha256")), "Expected exact rights receipt")
    exact_file(rights["path"], rights["sha256"])
    require(doc["artifacts"] isa AbstractVector && !isempty(doc["artifacts"]), "Missing case artifact mapping")
    seen = Set{Tuple{String,String}}()
    case_refs = 0
    for item in doc["artifacts"]
        require(object(item, ("root", "path", "role", "bytes", "sha256", "encoding", "rights")) &&
            item["root"] in ROOTS[1:2], "Invalid input/intermediate locator")
        key = (item["root"], item["path"])
        require(!(key in seen), "Duplicate logical locator")
        push!(seen, key)
        root = roots[item["root"]]
        path = checked_file(root.path, item["path"])
        require(enclosing_mount(path, mounts) == root.mount, "Artifact is on a different mount")
        W.verify_artifacts(root.path, [Dict(k=>v for (k,v) in item if k != "root")])
        if item["role"] == "CASE_ROUTE_REFERENCE"
            require(item["sha256"] == doc["case_ref_sha256"], "Case/route reference differs")
            case_refs += 1
        end
    end
    require(case_refs == 1, "Exactly one case/route reference is required")
    return (; mode="NO_SOLVE", admission="HOLD", descriptor_sha256=pin, source_files,
        case_ref_sha256=doc["case_ref_sha256"], budget=study_budget(doc["envelope"]))
end

"""Recheck all four existing phases together before passing evidence to scientific readers."""
function read_evidence(root, pins)
    require(object(pins, string.(PHASES)) && all(digest, values(pins)), "Four phase pins required")
    docs = Dict(string(phase) => read_phase(root, phase, pins[string(phase)]) for phase in PHASES)
    for phase in ("terminal", "acceptance", "preservation"), (prior, pin) in docs[phase]["links"]
        require(pins[prior] == pin, "Evidence phases do not refer to the same attempt")
    end
    return docs
end

function cli(args)
    require(length(args) == 3, "Use inspect-host DESCRIPTOR SHA256 or read-evidence ATTEMPT PINS_JSON")
    command, first, second = args
    result = if command == "inspect-host"
        inspect_host(first, second)
    elseif command == "read-evidence"
        docs = read_evidence(first, W.json(read(second)))
        (; mode="NO_SOLVE", phases=sort!(collect(keys(docs))), status="BYTE_READBACK_ONLY")
    else
        error("Unknown read-only workflow command")
    end
    println(JSON.json(result))
end

end

if abspath(PROGRAM_FILE) == @__FILE__
    ResearchIntegration.cli(ARGS)
end
