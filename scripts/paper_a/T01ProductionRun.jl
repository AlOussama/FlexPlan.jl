# Loaded by the exact T01 entry points, before any modeling/solver imports.
include("T01ProductionContract.jl")
const T01PC = T01ProductionContract

t01_load_model_code() = Base.include(@__MODULE__,joinpath(@__DIR__,"qualify_macro2_d24.jl"))

function t01_session(monitor)
    T01PC.no_reparse(monitor)
    path=joinpath(monitor,"monitor_session.json")
    delay=0
    while !isfile(path) && delay<100
        sleep(0.10)
        delay+=1
    end
    s=T01PC.json(T01PC.regular(path))
    checkpoint=joinpath(monitor,"wall_guard_pending.json")
    T01PC.require(s["schema"]=="paper_a.series_bplus.monitor_session.v1" &&
        s["root_pid"]==getpid() && s["t01_job_attached"]===true &&
        T01PC.sha(T01PC.regular(checkpoint))==s["wall_guard_checkpoint_sha256"],
        "T01 benchmark process lacks bound supervisor and attached Job Object")
    return s,T01PC.json(T01PC.regular(checkpoint))
end

function t01_check_claim(g,checked,session,guard)
    directory=g["attempt_directory"]
    s=T01PC.json(T01PC.regular(joinpath(directory,"t01_single_claim.json")))
    r=g["resources"]
    owner=T01PC.json(T01PC.regular(joinpath(T01PC.LEGACY,"production_active","t01_owner.json")))
    T01PC.require(owner==s,"T01 existing one-slot lock does not belong to this consumed attempt")
    T01PC.require(s["gate_sha256"]==checked.gate_sha==session["t01_gate_sha256"]==guard["t01_gate_sha256"] &&
        s["attempt_id"]==session["t01_attempt_id"]==g["attempt_id"] &&
        s["supervisor_pid"]==session["observer_pid"] && s["status"]=="CONSUMED_PREOPTIMIZATION" &&
        guard["deadline_ms"]==r["external_wall_ms"] && guard["termination_reserve_ms"]==r["termination_reserve_ms"] &&
        T01PC.integer(guard["armed_boot_ms"]) && 0<guard["armed_boot_ms"]<=T01PC.boot_ms() &&
        isdir(joinpath(T01PC.LEGACY,"production_active")) &&
        !ispath(joinpath(directory,"optimizer_entry.json")),"T01 claim/guard/session binding differs")
    if g["schema"]=="paper_a.research_admission.v2"
        T01PC.require(s["resource_account"]==g["resource_account"] &&
            s["approval"]==Dict(String(k)=>v for (k,v) in pairs(checked.approval)) &&
            T01PC.integer(s["claimed_boot_ms"]) && 0<s["claimed_boot_ms"]<=guard["armed_boot_ms"] &&
            s["claim_setup_budget_ms"]==checked.claim_setup_budget_ms &&
            guard["armed_boot_ms"]-s["claimed_boot_ms"]<=checked.claim_setup_budget_ms &&
            guard["job_memory_commit_limit_bytes"]==r["process_tree_memory_budget_bytes"],
            "T01 v2 review, account or attached Job Object memory cap differs")
    end
end

function t01_directory_bytes(p)
    return sum(filesize(joinpath(dir,n)) for (dir,_,files) in walkdir(p;follow_symlinks=false) for n in files;init=Int128(0))
end

function t01_resources(g,stage)
    directory=g["attempt_directory"]
    minimum_ram=get(g,"host_reserve_bytes",nothing)
    return T01PC.current_resources(g,stage;active_bytes=t01_directory_bytes(directory),minimum_ram)
end

function t01_phase(g,stage)
    directory=g["attempt_directory"]
    receipt=t01_resources(g,stage)
    T01PC.atomic_record(joinpath(directory,"phase_"*stage*".json"),receipt)
    return receipt
end

function t01_runtime_profile(model, effective, gate_settings)
    controls=("Method","NonConvex","Threads","QCPDual","BarConvTol","BarQCPConvTol",
        "FeasibilityTol","IntFeasTol","MIPGap","OptimalityTol","Seed")
    actual=Dict(k=>JuMP.get_optimizer_attribute(model,k) for k in controls)
    T01PC.require(all(k->actual[k]==gate_settings[k],controls) &&
        all(k->JuMP.get_optimizer_attribute(model,k)==v for (k,v) in effective["inherited_settings"]),
        "T01 effective attached solver profile differs")
    native=JuMP.unsafe_backend(model)
    env=Gurobi.GRBgetenv(native)
    default=Ref{Cdouble}(); value=Ref{Cdouble}(); low=Ref{Cdouble}(); high=Ref{Cdouble}()
    G3Readback.ok(Gurobi.GRBgetdblparaminfo(env,"BarQCPConvTol",value,low,high,default))
    T01PC.require(value[]==actual["BarQCPConvTol"] && value[]==effective["settings"]["BarQCPConvTol"] &&
        default[]==effective["BarQCPConvTol_api_default"] &&
        gate_settings["BarQCPConvTol_origin"]==effective["settings"]["BarQCPConvTol_origin"],
        "T01 effective QCP tolerance or API provenance differs")
    actual["BarQCPConvTol_origin"]=gate_settings["BarQCPConvTol_origin"]
    actual["BarQCPConvTol_api_default"]=default[]
    actual["TimeLimit"]=JuMP.get_optimizer_attribute(model,"TimeLimit")
    T01PC.require(actual["TimeLimit"]==gate_settings["TimeLimit"],"T01 signed TimeLimit differs")
    return actual
end

function t01_original_results(directory,built,attempt_id,identity)
    model=built.pm.model
    count=JuMP.result_count(model)
    results=Any[]
    for idx in 1:count
        status=JuMP.primal_status(model;result=idx)
        available=RegisteredD24Evidence.t01_primal_export(status, () -> begin
            path=mkdir(joinpath(directory,"original_result_$idx.pending"))
            evaluate=x->JuMP.value(x;result=idx)
            names=RegisteredD24Evidence.export_point!(path,built,attempt_id;evaluate,t01_original=true,
                t01_attempt=directory,t01_result_index=idx)
            spec=merge(identity,Dict("target"=>"G0","build_alpha"=>2,"integer"=>false,"operator"=>"SERIES_V1",
                "policy"=>"SERIES_PSD","t01_route"=>"G0-FULL-EDGE/unscaled_edge","result_index"=>idx,
                "scenario"=>"nominal","scenario_delta_sha256"=>nothing,"source_hashes"=>built.source_hashes,
                "objective_divisor"=>1,"full_primal_sha256"=>T01PC.sha(names["full_primal.csv"]),
                "variable_coordinates_sha256"=>T01PC.sha(names["variable_coordinates.csv"]),
                "original_cost_sha256"=>T01PC.sha(names["t01_original_cost_reconciliation.json"])))
            T01PC.atomic_record(joinpath(path,"position_spec.json"),spec)
            T01PC.promote(path,joinpath(directory,"original_result_$idx"))
            return "original_result_$idx"
        end)
        push!(results,(;result_index=idx,primal_status=string(status),available))
    end
    return results
end

function t01_run(checked,gate_path,case,inputs,bridge,session,guard; research=false)
    g=checked.gate
    directory=g["attempt_directory"]
    attempt_id=g["attempt_id"]
    r=g["resources"]
    t01_check_claim(g,checked,session,guard)
    T01PC.require(!ispath(joinpath(pwd(),"gurobi.env")),"T01 unexpected working-directory solver settings")
    t01_phase(g,"pre")
    state=Dict{String,Any}("optimizer_called"=>false,"presolve_calls"=>0,"attempt_id"=>attempt_id)
    built=nothing
    model=nothing
    k03_resources=Dict(k=>r[k] for k in ("free_floor_bytes","additional_margin_bytes",
        "retained_stock_cap_bytes","stage_peak_budget_bytes","minimum_available_ram_bytes"))
    if research
        stages=copy(r["stage_peak_budget_bytes"])
        stages["persistence"]+=checked.backup["k03_increment_bytes"]
        k03_resources["stage_peak_budget_bytes"]=stages
    end
    identity=Dict{String,Any}("t01_k03_custody"=>Dict("production_root"=>g["production_root"],
            "resources"=>k03_resources),"gate_sha256"=>checked.gate_sha,"candidate_id"=>g["candidate_id"],
        "attempt_id"=>attempt_id,"profile_sha256"=>g["model_profile_sha256"],
        "case_sha256"=>g["source_case_sha256"],"cost_bridge_sha256"=>g["cost_bridge_sha256"],
        "original_dual_certificate"=>nothing)
    try
        p=g["producer"]
        archive_path=p["native_readback_contract"]["locator"]
        archive=T01PC.json(T01PC.file_ref(p["native_readback_contract"],T01PC.regular))
        route=T01PC.invocation(g)
        built=build_prepared_d24(case,g["source_case_sha256"],inputs,bridge,route.target,route.alpha,route.integer;
            series=true,bplus_core=true,pf=route.pf,macro2_route=route.macro2_route)
        T01PC.require(built.profile==g["model_profile_sha256"] && built.source_hashes==archive["source_hashes"] &&
            operational_signature(built,BPLUS_BASE_COLUMNS)==(count=58827,sha256=BPLUS_BASE_OPERATIONAL["C"]) &&
            verify_macro2_strength(built)==(edges=1248,allocations=2496,budgets=888),
            "T01 exact original model, ordered operating data or cost differs")
        t01_phase(g,"native")
        optimizer=JuMP.optimizer_with_attributes(Gurobi.Optimizer,archive["native_settings"]...)
        probe=probe_d24_native!(built,joinpath(directory,"native");case_sha256=g["source_case_sha256"],optimizer,
            objective_divisor=1.0,retain_interval_map=true)
        model=probe.model
        native=verify_t01_native_evidence!(directory,built,probe,archive_path)
        map_pin=T01PC.json(T01PC.file_ref(p["original_native_map"],T01PC.regular))
        T01PC.require(all(k->native[k]==map_pin[k],("linear_keys_sha256","soc_keys_sha256","dimensions")) &&
            probe.receipt["native_model_sha256"]==g["archived_native_mps_sha256"] &&
            probe.receipt["reopened_binary64_equal"]===true &&
            native["library_sha256"]==p["solver_library_sha256"],"T01 final map/native identity differs")
        identity["native_model_sha256"]=probe.receipt["native_model_sha256"]
        identity["column_map_sha256"]=probe.receipt["column_map_sha256"]
        identity["linear_keys_sha256"]=native["linear_keys_sha256"]
        identity["soc_keys_sha256"]=native["soc_keys_sha256"]
        sj=g["production_solver_settings"]
        JuMP.set_optimizer_attribute(model,"TimeLimit",sj["TimeLimit"])
        effective=t01_runtime_profile(model,checked.effective,sj)
        T01PC.atomic_record(joinpath(directory,"t01_runtime_effective_settings.json"),(;identity,effective))
        t01_resources(g,"native")
        elapsed()=T01PC.boot_ms()-guard["armed_boot_ms"]
        function execute_native()
            start_ms=T01PC.boot_ms()
            state["optimizer_start_utc"]=T01PC.clock_utc()
            state["optimizer_called"]=true
            try
                JuMP.optimize!(model)
            finally
                state["optimizer_end_utc"]=T01PC.clock_utc()
                state["optimizer_elapsed_ms"]=T01PC.boot_ms()-start_ms
                state["optimizer_overrun_ms"]=max(0,state["optimizer_elapsed_ms"]-1000*r["solver_limit_s"])
            end
        end
        function recheck()
            remaining_ms=max(0,r["external_wall_ms"]-elapsed())
            current=research ? T01ResearchExecution.preflight(gate_path,case,inputs,bridge,g["monitor_directory"];
                lock_mode=:claimed,remaining_ms) : T01PC.preflight(gate_path,case,inputs,bridge,g["monitor_directory"];
                claimed=true,remaining_ms)
            t01_check_claim(g,current,session,guard)
            T01PC.require(current.gate_sha==checked.gate_sha,"T01 authorization changed before solver entry")
            return nothing
        end
        if research
            T01ResearchExecution.optimizer_boundary(execute_native,recheck,
                ()->t01_runtime_profile(model,checked.effective,sj),r,directory,identity,elapsed;
                wall_cap_ms=T01ResearchExecution.A.wall_cap_ms(g))
        else
            recheck()
            t01_runtime_profile(model,checked.effective,sj)
            entry_ms=elapsed()
            T01PC.time_budget(r,entry_ms)
            T01PC.atomic_record(joinpath(directory,"optimizer_entry.json"),(;identity,elapsed_ms=entry_ms,
                time_limit_s=r["solver_limit_s"],wall_ms=r["external_wall_ms"],clock="GetTickCount64"))
            T01PC.time_budget(r,elapsed())
            execute_native()
        end
    catch e
        state["error"]=sprint(showerror,e)
    finally
        T01PC.atomic_record(joinpath(directory,"t01_optimizer_status.json"),state)
        if state["optimizer_called"]
            T01PC.terminal(directory,state,
                ()->begin
                    t01_phase(g,"export")
                    SeriesBPlusResultEvidence.capture!(directory,model;integer=false,attempt_id,
                        route="T01_UNSCALED_EDGE",objective_divisor=1,identity,
                        native_c_coordinates=true,t01_evidence=true,t01_persist=T01PC.atomic_record,
                        t01_promote=T01PC.promote)
                end,
                ()->begin
                    # The whole-job guard still owns the deadline. Keep a complete pending
                    # primal package even when the independent raw channel reports failure.
                    t01_resources(g,"export")
                    t01_original_results(directory,built,attempt_id,identity)
                end)
        else
            T01PC.terminal(directory,state,
                ()->(;availability="OPTIMIZE_NOT_CALLED"),()->(;availability="OPTIMIZE_NOT_CALLED"))
        end
        t01_phase(g,"persistence")
    end
    haskey(state,"error") && error(state["error"])
    return nothing
end

function t01_entry(args)
    mode=first(args)
    if mode in ("--t01-v2-check","--t01-v2-claim","--t01-v2-production")
        Base.include(@__MODULE__,joinpath(@__DIR__,"T01ResearchExecution.jl"))
        return Base.invokelatest(t01_v2_entry,args)
    end
    mode in ("--t01-check","--t01-claim","--t01-production") || error("Unknown T01 production entry")
    length(args)==(mode=="--t01-claim" ? 7 : 6) ||
        error("Expected T01 MODE GATE CASE INPUTS COST_BRIDGE MONITOR [SUPERVISOR_PID]")
    _,gate_path,case,inputs,bridge,monitor=args[1:6]
    if mode=="--t01-production"
        session,guard=t01_session(monitor)
        elapsed=T01PC.boot_ms()-guard["armed_boot_ms"]
        checked=T01PC.preflight(gate_path,case,inputs,bridge,monitor;claimed=true,
            remaining_ms=max(0,guard["deadline_ms"]-elapsed))
        t01_check_claim(checked.gate,checked,session,guard)
        t01_load_model_code()
        return Base.invokelatest(t01_run,checked,gate_path,case,inputs,bridge,session,guard)
    end
    before=T01PC.preflight(gate_path,case,inputs,bridge,monitor)
    g=before.gate
    T01PC.current_resources(g,"pre")
    if mode=="--t01-claim"
        pid=parse(Int,args[7])
        T01PC.require(pid>0 && T01PC.windows_control("Supervisor",string(getpid()),string(pid))=="BOUND",
            "T01 actual supervisor must claim the entry")
        verifier=locked->begin
            final=T01PC.preflight(gate_path,case,inputs,bridge,monitor;claimed=locked)
            T01PC.occupancy(final.gate)
            T01PC.current_resources(final.gate,"pre")
            final
        end
        before=T01PC.claim(verifier,joinpath(T01PC.LEGACY,"production_active"),g["attempt_directory"],
            x->(;status="CONSUMED_PREOPTIMIZATION",gate_sha256=x.gate_sha,
                attempt_id=g["attempt_id"],supervisor_pid=pid,utc=T01PC.clock_utc()))
        T01PC.no_reparse(g["attempt_directory"])
        mkdir(monitor)
        T01PC.no_reparse(monitor)
    end
    println(T01PC.JSON.json((;gate_sha256=before.gate_sha,attempt_id=g["attempt_id"],
        directory=g["attempt_directory"],monitor=g["monitor_directory"],resources=g["resources"])))
    return nothing
end

function t01_v2_entry(args)
    mode=first(args)
    length(args)==(mode=="--t01-v2-claim" ? 8 : 6) ||
        error("Expected T01 v2 MODE DECISION CASE INPUTS COST_BRIDGE MONITOR [SUPERVISOR_PID DECISION_SHA]")
    _,decision,case,inputs,bridge,monitor=args[1:6]
    if mode=="--t01-v2-production"
        opts=Base.JLOptions()
        T01PC.require(opts.use_compiled_modules==2 && opts.startupfile==2,
            "T01 v2 requires no startup file and existing compiled modules only")
        session,guard=t01_session(monitor)
        remaining_ms=max(0,guard["deadline_ms"]-(T01PC.boot_ms()-guard["armed_boot_ms"]))
        checked=T01ResearchExecution.preflight(decision,case,inputs,bridge,monitor;lock_mode=:claimed,remaining_ms)
        t01_check_claim(checked.gate,checked,session,guard)
        t01_load_model_code()
        return Base.invokelatest(t01_run,checked,decision,case,inputs,bridge,session,guard;research=true)
    end
    verify(mode)=T01ResearchExecution.preflight(decision,case,inputs,bridge,monitor;lock_mode=mode)
    checked=verify(:idle)
    g=checked.gate
    preflight_sha256=nothing
    claimed_boot_ms=nothing
    if mode=="--t01-v2-claim"
        pid=parse(Int,args[7])
        T01PC.require(pid>0 && T01PC.windows_control("Supervisor",string(getpid()),string(pid))=="BOUND",
            "T01 actual supervisor must claim the entry")
        recheck(mode)=mode===:idle ? checked : verify(mode)
        claimed=T01ResearchExecution.claim(recheck,T01ResearchExecution.SLOT,g["attempt_directory"],args[8],pid)
        checked=claimed.checked
        preflight_sha256=claimed.preflight_sha256
        claimed_boot_ms=claimed.claimed_boot_ms
    end
    println(T01PC.JSON.json((;gate_sha256=checked.gate_sha,attempt_id=g["attempt_id"],directory=g["attempt_directory"],
        monitor=g["monitor_directory"],resources=g["resources"],preflight_sha256,claimed_boot_ms,
        available_account_ms=g["available_account_ms"],claim_setup_budget_ms=checked.claim_setup_budget_ms)))
    return nothing
end
