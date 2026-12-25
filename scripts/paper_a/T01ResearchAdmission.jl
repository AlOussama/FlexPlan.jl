module T01ResearchAdmission

import ..T01ProductionContract as C
using Sockets: gethostname

const SCHEMA = "paper_a.research_admission.v2"
const DECISION_REPO = "AlOussama/research-map"
const OWNER_APPROVER = "AlOussama"
const GH = raw"C:\Program Files\GitHub CLI\gh.exe"
const WHOAMI = raw"C:\Windows\System32\whoami.exe"
const ROOT = joinpath(dirname(C.STOCK[end]), "T01_PRODUCTION")
const OMIT_V1 = ("schema", "status", "custody_proposal_sha256", "evidence")

function document(gate_bytes, now)
    gate = C.json(gate_bytes)
    legacy = C.manifest_schema()
    common = setdiff(legacy["required"], collect(OMIT_V1))
    additions = ("schema", "status", "approval_pr", "execution_freeze", "history",
        "workspace_rights", "host_id", "writer_sid", "available_account_ms", "host_reserve_bytes",
        "k03_backup_budget_ms", "no_repeat_001")
    C.require(C.object(gate, (common..., additions...)), "Unexpected or missing research-admission fields")
    for key in common
        C.check_schema(gate[key], legacy["properties"][key], legacy["\$defs"], key)
    end
    C.require(gate["schema"] == SCHEMA && gate["status"] == "AUTHORIZED" &&
        gate["no_repeat_001"] === true && occursin(C.POSITIVE_ID, gate["attempt_id"]),
        "Missing exact T01 decision or #001 exception")
    defs = legacy["\$defs"]
    for key in ("execution_freeze", "history", "workspace_rights")
        C.check_schema(gate[key], defs["ref"], defs, key)
    end
    for key in ("approval_pr", "available_account_ms", "host_reserve_bytes", "k03_backup_budget_ms")
        C.check_schema(gate[key], defs["positiveInt"], defs, key)
    end
    for key in ("host_id", "writer_sid")
        C.check_schema(gate[key], defs["id"], defs, key)
    end
    C.require(occursin(r"^S-1-[0-9]+(?:-[0-9]+)+$", gate["writer_sid"]),
        "Expected an exact Windows writer SID")
    resources = gate["resources"]
    C.valid_time(gate, now; remaining_ms=resources["external_wall_ms"])
    C.time_budget(resources)
    C.invocation(gate)
    C.check_paths(gate, ROOT)
    C.require(gate["available_account_ms"] >= resources["external_wall_ms"] &&
        resources["resource_account"] == gate["resource_account"] &&
        resources["solver_limit_s"] == gate["production_solver_settings"]["TimeLimit"] &&
        Int128(resources["process_tree_memory_budget_bytes"]) + gate["host_reserve_bytes"] <=
            resources["minimum_available_ram_bytes"] &&
        maximum(values(resources["stage_peak_budget_bytes"])) <=
            resources["retained_stock_cap_bytes"] - resources["additional_margin_bytes"],
        "Insufficient account, host reserve or mismatched profile/resource envelope")
    return gate
end

function service(endpoint; pages=false)
    flags = pages ? ["--paginate", "--slurp"] : String[]
    return C.json(read(Cmd([GH, "api", "--hostname", "github.com", "--method", "GET",
        flags..., endpoint])))
end

function verify_review(producer, pr, reviews, decision_sha)
    C.require(C.id(producer) && lowercase(producer) != lowercase(OWNER_APPROVER),
        "GitHub Owner and producer authenticate as the same principal")
    C.require(pr["state"] == "open" && pr["draft"] === false &&
        lowercase(pr["base"]["repo"]["full_name"]) == lowercase(DECISION_REPO),
        "Review PR is closed, draft or outside the decision repository")
    eligible = [r for page in reviews for r in page
        if lowercase(r["user"]["login"]) == lowercase(OWNER_APPROVER) &&
            r["state"] in ("APPROVED", "CHANGES_REQUESTED", "DISMISSED")]
    C.require(!isempty(eligible), "No independent Owner approval")
    current = last(sort!(eligible; by=r -> r["id"]))
    C.require(current["state"] == "APPROVED" && current["commit_id"] == pr["head"]["sha"] &&
        C.digest(decision_sha) && current["body"] isa AbstractString &&
        strip(current["body"]) == "T01-RESEARCH-ADMISSION-V2 " * decision_sha,
        "Approval is revoked, stale or not bound to these decision bytes")
    return (; repository=DECISION_REPO, pr=pr["number"], review=current["id"],
        approving_principal=OWNER_APPROVER, reviewed_commit=current["commit_id"])
end

"""Read-only proof of the decision bytes. It neither claims a slot nor enables optimization."""
function check_approval(path)
    bytes = C.regular(C.windows_path(path))
    gate = document(bytes, C.timekey(C.clock_utc()))
    producer = service("user")["login"]
    C.require(C.id(producer) && lowercase(producer) != lowercase(OWNER_APPROVER),
        "GitHub Owner and producer authenticate as the same principal")
    base = "repos/$DECISION_REPO/pulls/$(gate["approval_pr"])"
    decision_sha = C.sha(bytes)
    approval = verify_review(producer, service(base), service(base * "/reviews"; pages=true), decision_sha)
    return (; status="DECISION_BYTES_APPROVED", gate, decision_sha256=decision_sha, approval,
        execution_admission="HOLD")
end

function workspace(gate, monitor)
    Sys.iswindows() || error("T01 requires its qualified local Windows profile")
    C.require(C.pathkey(C.windows_path(monitor)) == C.pathkey(gate["monitor_directory"]),
        "T01 monitor differs from decision")
    for path in (ROOT, joinpath(ROOT, "BPLUS_CORE_ATTEMPTS"), joinpath(ROOT, "registrations"), C.LEGACY)
        C.no_reparse(path)
        C.require(isdir(path), "T01 existing workspace directory required")
    end
    writer = readchomp(`$WHOAMI /user /fo csv /nh`)
    sid = match(r"\"(S-1-[0-9]+(?:-[0-9]+)+)\"$", writer)
    serial = Ref{UInt32}()
    filesystem = zeros(UInt16, 16)
    drive = transcode(UInt16, "D:\\\0")
    ok = ccall((:GetVolumeInformationW, "kernel32"), stdcall, Int32,
        (Ptr{UInt16}, Ptr{UInt16}, UInt32, Ref{UInt32}, Ptr{UInt32}, Ptr{UInt32}, Ptr{UInt16}, UInt32),
        drive, C_NULL, 0, serial, C_NULL, C_NULL, filesystem, length(filesystem))
    C.require(ok != 0 && filesystem[1:5] == transcode(UInt16, "NTFS\0") &&
        "NTFS-" * uppercase(string(serial[]; base=16, pad=8)) ==
        gate["production_volume_id"] && sid !== nothing && sid.captures[1] == gate["writer_sid"] &&
        lowercase(gethostname()) == lowercase(gate["host_id"]), "T01 host, volume or writer differs")
    C.occupancy(gate)
    lock = joinpath(C.LEGACY, "production_active")
    C.require(!ispath(lock) && !islink(lock), "The existing global slot is occupied")
    return nothing
end

function read_only_preflight(decision, case, inputs, bridge, monitor)
    approved = check_approval(decision)
    gate = approved.gate
    workspace(gate, monitor)
    for key in ("execution_freeze", "history", "workspace_rights")
        C.file_ref(gate[key], C.regular)
    end
    C.file_ref(gate["resources"]["backup_plan"], C.regular)
    C.file_ref(gate["production_solver_settings"]["effective_settings_receipt"], C.regular)
    C.approved_source(gate, case, inputs, bridge)
    for (path, key) in (
        (joinpath(C.LEGACY, "registrations", C.POSITION, "registration.json"), "historical_001_registration_sha256"),
        (joinpath(C.LEGACY, "BPLUS_CORE_ATTEMPTS", C.POSITION, "termination.json"), "historical_001_terminal_sha256"))
        C.require(C.sha(C.regular(path)) == gate[key], "T01 #001 No-Repeat binding differs")
    end
    resources = C.current_resources(gate, "pre")
    return (; approved.status, approved.decision_sha256, approved.approval,
        approved.execution_admission, resources)
end

end
