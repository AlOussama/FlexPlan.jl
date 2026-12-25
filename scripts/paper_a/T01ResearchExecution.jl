module T01ResearchExecution

include("ResearchWorkflow.jl")
const W = ResearchWorkflow
const A = W.T01ResearchAdmission
const C = W.T01ProductionContract
const SLOT = joinpath(C.LEGACY, "production_active")
const SOURCE_NAMES = ("T01ResearchExecution.jl", "T01ResearchAdmission.jl", "ResearchWorkflow.jl",
    "RESEARCH_EXECUTION_RULES.md")

function settled_account(attempt, entry, claim, claim_sha)
    message = "Previous T01 v2 claim needs explicit settlement reconciliation"
    C.no_reparse(joinpath(attempt,"monitor"))
    exception = joinpath(attempt,"monitor","t01_deadline_miss.json")
    C.require(!any(p->ispath(p) || islink(p), (exception,exception*".pending")), message)
    bytes = C.regular(joinpath(attempt,"t01_settlement.json"))
    settlement = C.json(bytes)
    closure_bytes = C.regular(joinpath(attempt,"t01_account_close.json"))
    closure = C.json(closure_bytes)
    C.require(settlement["schema"]=="paper_a.t01.research_settlement.v1" &&
        settlement["attempt_id"]==claim["attempt_id"]==entry &&
        settlement["decision_sha256"]==claim["gate_sha256"] &&
        settlement["resource_account"]==claim["resource_account"] &&
        settlement["claim_sha256"]==claim_sha &&
        closure["schema"]=="paper_a.t01.research_account_close.v1" &&
        closure["attempt_id"]==entry && closure["settlement_sha256"]==C.sha(bytes), message)
    terminal = W.read_phase(attempt,:terminal,settlement["terminal_sha256"])
    preflight = W.read_phase(attempt,:preflight,terminal["links"]["preflight"])
    C.require(terminal["sections"]["terminal"]["attempt_id"]==entry &&
        preflight["sections"]["identity"]["attempt_id"]==entry &&
        preflight["sections"]["authorization"]["decision_sha256"]==claim["gate_sha256"] &&
        preflight["sections"]["authorization"]["resource_account"]==claim["resource_account"] &&
        any(a->a["path"]=="t01_single_claim.json" && a["sha256"]==claim_sha, preflight["artifacts"]), message)
    initial = settlement["observation"]
    final = closure["observation"]
    resources = preflight["sections"]["resources_preflight"]
    for observation in (initial,final)
        C.require(all(k->C.integer(observation[k]) && observation[k]>=0,
            ("guarded_elapsed_ms","claim_setup_ms","whole_job_debit_ms","hardwall_ms","available_account_ms",
                "overrun_ms","account_overrun_ms")) &&
            observation["hardwall_ms"]==resources["budget"]["external_wall_ms"] &&
            observation["available_account_ms"]==resources["available_account_ms"] &&
            observation["whole_job_debit_ms"]==Int128(observation["guarded_elapsed_ms"])+observation["claim_setup_ms"] &&
            observation["guarded_elapsed_ms"]<=observation["hardwall_ms"] &&
            observation["whole_job_debit_ms"]<=observation["available_account_ms"] &&
            observation["overrun_ms"]==observation["account_overrun_ms"]==0, message)
    end
    C.require(final["guarded_elapsed_ms"]>=initial["guarded_elapsed_ms"] &&
        final["claim_setup_ms"]==initial["claim_setup_ms"], message)
    return C.sha(closure_bytes)
end

function ledger_rows(gate; claimed=false)
    roots = (C.STOCK[1:3]..., A.ROOT)
    entries = String[]
    for (index,root) in enumerate(roots), name in ("registrations", "BPLUS_CORE_ATTEMPTS")
        directory = joinpath(root,name)
        if ispath(directory) || islink(directory)
            C.no_reparse(directory)
            C.require(isdir(directory), "T01 ledger namespace is not a directory")
            for entry in readdir(directory)
                if claimed && index == length(roots) && name == "BPLUS_CORE_ATTEMPTS" &&
                    entry == gate["attempt_id"]
                    continue
                end
                push!(entries, "$index/$name/$entry")
                if index == length(roots) && name == "BPLUS_CORE_ATTEMPTS"
                    attempt = joinpath(directory,entry)
                    claim_bytes = C.regular(joinpath(attempt,"t01_single_claim.json"))
                    claim = C.json(claim_bytes)
                    if haskey(claim,"resource_account")
                        digest = settled_account(attempt,entry,claim,C.sha(claim_bytes))
                        push!(entries, "$index/$name/$entry/account_close:$digest")
                    end
                end
            end
        end
    end
    return sort!(entries)
end

function evidence_bindings(g, rows, read_regular=C.regular)
    receipt(key, table=g) = C.json(C.file_ref(table[key], read_regular))
    freeze = receipt("execution_freeze")
    history = receipt("history")
    rights = receipt("workspace_rights")
    backup = receipt("backup_plan", g["resources"])
    effective = receipt("effective_settings_receipt", g["production_solver_settings"])
    p = g["producer"]
    C.require(C.object(freeze, ("schema","status","independent_receipt_sha256","producer",
        "candidate_id","route_instance","scope")) &&
        freeze["schema"] == "paper_a.t01.research_execution_freeze.v1" &&
        freeze["status"] == "INDEPENDENT_ACTUAL_V2_FREEZE_ACCEPTED" &&
        C.digest(freeze["independent_receipt_sha256"]) &&
        all(k->C.same(freeze[k],g[k]), ("producer","candidate_id","route_instance","scope")),
        "T01 exact independently accepted executable freeze required")
    C.require(C.object(history, ("schema","resource_account","available_account_ms","claim_setup_budget_ms",
        "full_actual_elapsed_including_overrun","historical_publications","ledger_entries")) &&
        history["schema"] == "paper_a.t01.research_account_history.v1" &&
        history["resource_account"] == g["resource_account"] &&
        C.same(history["available_account_ms"],g["available_account_ms"]) &&
        C.integer(history["claim_setup_budget_ms"]) && 0<history["claim_setup_budget_ms"]<=g["resources"]["pre_bound_ms"] &&
        g["available_account_ms"]>=Int128(g["resources"]["external_wall_ms"])+history["claim_setup_budget_ms"] &&
        history["full_actual_elapsed_including_overrun"] === true &&
        C.object(history["historical_publications"], C.LINEAGE) &&
        all(C.digest, values(history["historical_publications"])) && history["ledger_entries"] == rows,
        "T01 account/history is stale or incomplete")
    C.require(C.object(rights, ("schema","production_root","production_volume_id","host_id",
        "writer_sid","scope","write_and_read_authorized","approved_solver_entitlement","approved_awake_ac")) &&
        rights["schema"] == "paper_a.t01.research_workspace_rights.v1" &&
        all(k->C.same(rights[k],g[k]), ("production_root","production_volume_id","host_id","writer_sid","scope")) &&
        all(k->rights[k]===true, ("write_and_read_authorized","approved_solver_entitlement","approved_awake_ac")),
        "T01 real workspace, entitlement and supported awake AC context must be authorized")
    C.require(C.object(backup, ("schema","attempt_id","scope","separate_failure_domain","readback_and_restore",
        "authorized_data_scope","archive_bytes","archive_staging_bytes","k03_increment_bytes","k03_ms","archive_ms")) &&
        backup["schema"] == "paper_a.t01.research_backup_plan.v1" &&
        all(k->C.same(backup[k],g[k]), ("attempt_id","scope")) &&
        all(k->backup[k]===true, ("separate_failure_domain","readback_and_restore","authorized_data_scope")) &&
        all(k->C.integer(backup[k]) && backup[k]>0, ("archive_bytes","k03_increment_bytes","k03_ms","archive_ms")) &&
        C.integer(backup["archive_staging_bytes"]) && backup["archive_staging_bytes"]>=0 &&
        Int128(backup["k03_ms"])+backup["archive_ms"] <= g["k03_backup_budget_ms"] &&
        backup["archive_bytes"] >= maximum(values(g["resources"]["stage_peak_budget_bytes"]))+
            Int128(backup["k03_increment_bytes"]),
        "T01 full separate K03/archive budget and recovery rights must be bound")
    C.require(effective["schema"]=="paper_a.t01.effective_profile.v1" &&
        effective["solver_library_sha256"]==p["solver_library_sha256"] &&
        all(k->C.same(effective["settings"][k],g["production_solver_settings"][k]),
            ("Method","NonConvex","Threads","QCPDual","BarConvTol","BarQCPConvTol","BarQCPConvTol_origin",
                "FeasibilityTol","IntFeasTol","MIPGap","OptimalityTol","Seed")),
        "T01 effective inherited profile evidence differs")
    manifest = receipt("source_manifest", p)
    names = Set(entry["path"] for entry in manifest["files"])
    C.require(all(n->"scripts/paper_a/"*n in names, SOURCE_NAMES), "Actual v2 entrypoints absent from source freeze")
    return (; effective, backup, claim_setup_budget_ms=history["claim_setup_budget_ms"])
end

function preflight(decision, case, inputs, bridge, monitor; lock_mode=:idle, remaining_ms=nothing)
    approved = A.check_approval(decision; remaining_ms)
    g = approved.gate
    A.workspace(g,monitor; lock_mode)
    claimed = lock_mode === :claimed
    records = evidence_bindings(g, ledger_rows(g; claimed))
    C.approved_source(g,case,inputs,bridge)
    for (path,key) in (
        (joinpath(C.LEGACY,"registrations",C.POSITION,"registration.json"),"historical_001_registration_sha256"),
        (joinpath(C.LEGACY,"BPLUS_CORE_ATTEMPTS",C.POSITION,"termination.json"),"historical_001_terminal_sha256"))
        C.require(C.sha(C.regular(path))==g[key], "T01 #001 No-Repeat binding differs")
    end
    measured = if claimed
        C.require(Sys.free_memory()>=g["host_reserve_bytes"], "T01 live host reserve unavailable")
        nothing
    else
        current=C.current_resources(g,"pre")
        r=g["resources"]
        total=maximum(values(r["stage_peak_budget_bytes"]))+Int128(records.backup["k03_increment_bytes"])+
            records.backup["archive_staging_bytes"]
        C.resource_check(r,total,0,current.free_bytes,current.retained_bytes,current.available_ram_bytes)
        current
    end
    C.valid_time(g,C.timekey(C.clock_utc());
        remaining_ms=something(remaining_ms,g["resources"]["external_wall_ms"]+records.claim_setup_budget_ms))
    return (; gate=g, gate_sha=approved.decision_sha256, approved.approval, records.effective, records.backup,
        records.claim_setup_budget_ms, measured)
end

function preflight_manifest(checked, attempt)
    g = checked.gate
    sections=Dict(
        "identity"=>Dict(k=>g[k] for k in ("candidate_id","route_instance","route","scope","attempt_id",
            "date","operator","pf","domain","target","alpha","quota_pct","hours","objective_divisor")),
        "authorization"=>Dict("decision_sha256"=>checked.gate_sha, "actual_approval_ref"=>Dict(String(k)=>v for (k,v) in pairs(checked.approval)),
            "issued_utc"=>g["issued_utc"],"not_before_utc"=>g["not_before_utc"],"expires_utc"=>g["expires_utc"],
            "resource_account"=>g["resource_account"],"max_attempts"=>g["max_attempts"],"history"=>g["history"],
            "workspace_rights"=>g["workspace_rights"]),
        "inputs_model"=>Dict(k=>g[k] for k in ("source_case_sha256","cost_bridge_sha256","model_profile_sha256",
            "archived_native_mps_sha256")),
        "execution_freeze"=>Dict("technical_freeze"=>g["execution_freeze"],"producer"=>g["producer"],
            "solver_settings"=>g["production_solver_settings"]),
        "resources_preflight"=>Dict("budget"=>g["resources"],"host_reserve_bytes"=>g["host_reserve_bytes"],
            "k03_backup_budget_ms"=>g["k03_backup_budget_ms"],"available_account_ms"=>g["available_account_ms"],
            "claim_setup_budget_ms"=>checked.claim_setup_budget_ms))
    for (key,value) in pairs(checked.measured)
        sections["resources_preflight"][String(key)]=value
    end
    artifacts=[W.artifact_ref(attempt,"t01_single_claim.json"; role="ATOMIC_CLAIM",encoding="JSON",
        rights="CONTROLLED_T01")]
    return W.write_phase!(attempt,:preflight;sections,artifacts)
end

function claim(verify, lock, attempt, expected_sha, pid)
    observed_review=Ref{Any}(nothing)
    function checked(mode)
        receipt=verify(mode)
        C.require(receipt.gate_sha==expected_sha && receipt.gate["attempt_directory"]==attempt,
            "T01 decision differs from the monitor's checked receipt")
        if mode===:idle
            observed_review[]=receipt.approval
        else
            C.require(receipt.approval==observed_review[], "T01 authoritative review changed under the existing lock")
        end
        return receipt
    end
    result=C.claim(locked->checked(locked ? :acquired : :idle),lock,attempt,
        checked->(; status="CONSUMED_PREOPTIMIZATION",gate_sha256=checked.gate_sha,
            attempt_id=checked.gate["attempt_id"],resource_account=checked.gate["resource_account"],
            approval=checked.approval,supervisor_pid=pid,claimed_boot_ms=C.boot_ms(),
            claim_setup_budget_ms=checked.claim_setup_budget_ms,utc=C.clock_utc()))
    manifest=preflight_manifest(result,attempt)
    monitor=result.gate["monitor_directory"]
    C.no_reparse(attempt)
    mkdir(monitor)
    C.no_reparse(monitor)
    binding=C.json(C.regular(joinpath(attempt,"t01_single_claim.json")))
    return (; checked=result, preflight_sha256=manifest.sha256, claimed_boot_ms=binding["claimed_boot_ms"])
end

function optimizer_boundary(call, authorized, check_attachment, budget, directory, identity, elapsed)
    authorized()
    check_attachment()
    enter=elapsed()
    C.time_budget(budget, enter)
    C.atomic_record(joinpath(directory,"optimizer_entry.json"), (;identity,elapsed_ms=enter,
        time_limit_s=budget["solver_limit_s"],wall_ms=budget["external_wall_ms"],clock="GetTickCount64"))
    C.time_budget(budget, elapsed())
    return call()
end

end
