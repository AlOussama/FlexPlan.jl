module T01ResearchAdmission

import ..T01ProductionContract as C
using Sockets: gethostname

const SCHEMA = "paper_a.research_admission.v2"
const APPROVAL_SCHEMA = "paper_a.documented_research_approval.v1"
const EVIDENCE_SCHEMA = "paper_a.research_approval_evidence.v1"
const APPROVAL_ACTIONS = ("sgov_decision", "owner_consent")
const DECISION_REPO = "AlOussama/research-map"
const OWNER_APPROVER = "AlOussama"
const WHOAMI = raw"C:\Windows\System32\whoami.exe"
const ROOT = C.HISTORICAL_ROOT
research_root(gate) = gate["attempt_id"]==C.FOLLOWUP_KEY ? C.FOLLOWUP_ROOT : ROOT
wall_cap_ms(gate) = gate["attempt_id"]==C.FOLLOWUP_KEY ? C.FOLLOWUP_WALL_MS : C.HISTORICAL_WALL_MS
const OMIT_V1 = ("schema", "status", "custody_proposal_sha256", "evidence")

function document(gate_bytes, now; remaining_ms=nothing, historical=false)
    gate = C.json(gate_bytes)
    legacy = C.manifest_schema()
    common = setdiff(legacy["required"], collect(OMIT_V1))
    approval_field = historical ? "approval_pr" : "decision_file"
    additions = ("schema", "status", approval_field, "execution_freeze", "history",
        "workspace_rights", "host_id", "writer_sid", "available_account_ms", "host_reserve_bytes",
        "k03_backup_budget_ms", "no_repeat_001")
    C.require(C.object(gate, (common..., additions...)), "Unexpected or missing research-admission fields")
    for key in common
        rule = legacy["properties"][key]
        if key == "resources" && !historical && gate["attempt_id"]==C.FOLLOWUP_KEY
            # Keep the frozen v1 schema and its ceiling for all other decisions.
            properties = copy(rule["properties"])
            properties["external_wall_ms"] = merge(properties["external_wall_ms"],
                Dict("maximum"=>wall_cap_ms(gate)))
            rule = merge(rule, Dict("properties"=>properties))
        end
        C.check_schema(gate[key], rule, legacy["\$defs"], key)
    end
    C.require(gate["schema"] == SCHEMA && gate["status"] == "AUTHORIZED" &&
        gate["no_repeat_001"] === true && occursin(C.POSITIVE_ID, gate["attempt_id"]),
        "Missing exact T01 decision or #001 exception")
    defs = legacy["\$defs"]
    for key in ("execution_freeze", "history", "workspace_rights")
        C.check_schema(gate[key], defs["ref"], defs, key)
    end
    for key in ("available_account_ms", "host_reserve_bytes", "k03_backup_budget_ms")
        C.check_schema(gate[key], defs["positiveInt"], defs, key)
    end
    if historical
        C.check_schema(gate["approval_pr"], defs["positiveInt"], defs, "approval_pr")
    else
        C.windows_path(gate["decision_file"])
    end
    for key in ("host_id", "writer_sid")
        C.check_schema(gate[key], defs["id"], defs, key)
    end
    C.require(occursin(r"^S-1-[0-9]+(?:-[0-9]+)+$", gate["writer_sid"]),
        "Expected an exact Windows writer SID")
    resources = gate["resources"]
    C.valid_time(gate, now; remaining_ms=something(remaining_ms, resources["external_wall_ms"]))
    C.time_budget(resources; wall_cap_ms=historical ? C.HISTORICAL_WALL_MS : wall_cap_ms(gate))
    C.invocation(gate)
    C.check_paths(gate, historical ? ROOT : research_root(gate))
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

"""Verify an archived review under the former approval contract."""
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

function verify_documentary_record(bytes, required_action, attempt_id, payload_sha, issued, approved)
    evidence = C.json(bytes)
    C.require(C.object(evidence, ("schema", "attempt_id", "decision_sha256", "actions")) &&
        evidence["schema"] == EVIDENCE_SCHEMA && evidence["attempt_id"] == attempt_id &&
        evidence["decision_sha256"] == payload_sha && evidence["actions"] isa AbstractDict &&
        haskey(evidence["actions"], required_action), "T01 documentary evidence differs from this decision or action")
    for (role, action) in evidence["actions"]
        C.require(role in APPROVAL_ACTIONS &&
            C.object(action, ("status", "authority", "recorded_utc", "source_ref")) &&
            action["status"] == "APPROVED" &&
            action["authority"] == (role == "owner_consent" ? OWNER_APPROVER : "S-GOV") &&
            action["source_ref"] isa AbstractString && 0 < length(strip(action["source_ref"])) <= 1024,
            "T01 referenced action is withdrawn, missing a source or has the wrong authority")
        time = C.timekey(action["recorded_utc"])
        C.require(role == "owner_consent" ? time == approved : issued <= time <= approved,
            "T01 referenced action time differs from the documented approval")
    end
end

function documented_approval(bytes, path, now; remaining_ms=nothing, read_evidence=C.regular)
    record = C.json(bytes)
    C.require(C.object(record, ("schema", "decision_json", "approval")) &&
        record["schema"] == APPROVAL_SCHEMA && record["decision_json"] isa AbstractString,
        "Expected the documented S-GOV and Owner approval record")
    payload = Vector{UInt8}(codeunits(record["decision_json"]))
    gate = document(payload, now; remaining_ms)
    C.require(C.pathkey(C.windows_path(path)) == C.pathkey(gate["decision_file"]),
        "T01 approval was opened outside its bound decision path")
    consent = record["approval"]
    payload_sha = C.sha(payload)
    C.require(C.object(consent, ("status", "owner", "approved_utc", "decision_sha256",
        "attempt_id", "sgov_decision", "owner_consent")) &&
        consent["status"] == "APPROVED" && consent["owner"] == OWNER_APPROVER &&
        consent["attempt_id"] == gate["attempt_id"] && consent["decision_sha256"] == payload_sha,
        "T01 documented approval is absent, withdrawn or differs from the exact decision")
    issued = C.timekey(gate["issued_utc"])
    approved = C.timekey(consent["approved_utc"])
    C.require(issued <= approved <= now, "T01 documentary approval is outside its decision chronology")
    for role in APPROVAL_ACTIONS
        verify_documentary_record(C.file_ref(consent[role], read_evidence), role, gate["attempt_id"], payload_sha,
            issued, approved)
    end
    # These pins preserve the records of the organizational decision and consent.
    approval = (; mechanism="DOCUMENTED_SGOV_OWNER", owner=consent["owner"],
        approved_utc=consent["approved_utc"], decision_payload_sha256=payload_sha,
        sgov_decision=consent["sgov_decision"], owner_consent=consent["owner_consent"])
    return (; status="DECISION_BYTES_APPROVED", gate, decision_sha256=C.sha(bytes), approval,
        execution_admission="HOLD")
end

"""Check the exact current documentary approval before any productive side effect."""
function check_approval(path; remaining_ms=nothing)
    result = documented_approval(C.regular(C.windows_path(path)), path, C.timekey(C.clock_utc()); remaining_ms)
    C.valid_time(result.gate, C.timekey(C.clock_utc());
        remaining_ms=something(remaining_ms, result.gate["resources"]["external_wall_ms"]))
    return result
end

function workspace(gate, monitor; lock_mode=:idle)
    Sys.iswindows() || error("T01 requires its qualified local Windows profile")
    C.require(C.pathkey(C.windows_path(monitor)) == C.pathkey(gate["monitor_directory"]),
        "T01 monitor differs from decision")
    root = research_root(gate)
    for path in (root, joinpath(root, "BPLUS_CORE_ATTEMPTS"), joinpath(root, "registrations"), C.LEGACY)
        C.no_reparse(path)
        C.require(isdir(path), "T01 existing workspace directory required")
    end
    writer = readchomp(`$WHOAMI /user /fo csv /nh`)
    sid = match(r"\"(S-1-[0-9]+(?:-[0-9]+)+)\"$", writer)
    serial = Ref{UInt32}()
    filesystem = zeros(UInt16, 16)
    drive = transcode(UInt16, uppercase(root[1:2])*"\\\0")
    ok = ccall((:GetVolumeInformationW, "kernel32"), stdcall, Int32,
        (Ptr{UInt16}, Ptr{UInt16}, UInt32, Ref{UInt32}, Ptr{UInt32}, Ptr{UInt32}, Ptr{UInt16}, UInt32),
        drive, C_NULL, 0, serial, C_NULL, C_NULL, filesystem, length(filesystem))
    C.require(ok != 0 && filesystem[1:5] == transcode(UInt16, "NTFS\0") &&
        "NTFS-" * uppercase(string(serial[]; base=16, pad=8)) ==
        gate["production_volume_id"] && sid !== nothing && sid.captures[1] == gate["writer_sid"] &&
        lowercase(gethostname()) == lowercase(gate["host_id"]), "T01 host, volume or writer differs")
    lock = joinpath(C.LEGACY, "production_active")
    if lock_mode === :idle
        C.require(!ispath(lock) && !islink(lock), "The existing global slot is occupied")
    else
        C.require(lock_mode in (:acquired, :claimed), "Unknown slot state")
        C.no_reparse(lock)
        C.require(isdir(lock), "The existing global slot disappeared")
    end
    lock_mode === :claimed || C.occupancy(gate)
    return nothing
end

function check_effective_profile(g, read_regular=C.regular)
    producer = g["producer"]
    effective = C.json(C.file_ref(g["production_solver_settings"]["effective_settings_receipt"], read_regular))
    archive = C.json(C.file_ref(producer["native_readback_contract"], read_regular))
    archived_settings = get(archive, "native_settings", nothing)
    settings = g["production_solver_settings"]
    C.require(archived_settings isa AbstractDict, "T01 D02 native readback lacks its solver settings")
    inherited_keys = setdiff(keys(archived_settings), ("TimeLimit",))
    expected_keys = setdiff(keys(settings), ("effective_settings_receipt",))
    C.require(C.object(effective, ("schema", "solver_library_sha256", "settings",
            "inherited_settings", "BarQCPConvTol_api_default")) &&
        effective["schema"] == "paper_a.t01.effective_profile.v1" &&
        effective["solver_library_sha256"] == g["producer"]["solver_library_sha256"] &&
        C.object(effective["settings"], expected_keys) &&
        all(k->C.same(effective["settings"][k], settings[k]), expected_keys),
        "T01 effective solver profile is incomplete or differs from the decision")
    C.require(C.object(effective["inherited_settings"], inherited_keys) &&
        all(k->haskey(settings,k) && C.same(effective["inherited_settings"][k], archived_settings[k]) &&
            C.same(archived_settings[k], settings[k]), inherited_keys),
        "T01 inherited settings are incomplete or differ from the D02 native readback")
    C.require(settings["BarQCPConvTol_origin"] ==
            "ACTUAL_VERSION_DEFAULT_VIA_STARTED_ENV_API_NO_LOCAL_PARAM_FILE" &&
        C.same(effective["BarQCPConvTol_api_default"], settings["BarQCPConvTol"]),
        "T01 QCP tolerance differs from its API-default provenance")
    return effective
end

function read_only_preflight(decision, case, inputs, bridge, monitor)
    approved = check_approval(decision)
    gate = approved.gate
    workspace(gate, monitor)
    for key in ("execution_freeze", "history", "workspace_rights")
        C.file_ref(gate[key], C.regular)
    end
    C.file_ref(gate["resources"]["backup_plan"], C.regular)
    check_effective_profile(gate)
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
