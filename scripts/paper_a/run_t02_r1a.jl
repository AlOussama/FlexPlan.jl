isdefined(@__MODULE__,:r1a_build) || include("T02R1A.jl")

r1a_utc()=string(now(UTC))*"Z"

function r1a_export!(attempt,built,image,id,identity; r1a_root)
    model=image.model
    SeriesBPlusResultEvidence.capture!(attempt,model;integer=false,attempt_id=id,
        route="T02-R1A/island_local_lift",objective_divisor=R1A_DIVISOR,identity,
        jsonl_encoding="jsonl+gzip",native_c_coordinates=true,transformed_rows=true)
    original=built.pm.model
    value_at(v,result)=r1a_original_value(image,JuMP.index(v),
        u->JuMP.value(JuMP.VariableRef(model,u);result))
    refs=Dict(JuMP.index(c)=>c for c in JuMP.all_constraints(model;include_variable_in_set_constraints=true))
    SeriesBPlusResultEvidence.open_result_stream(joinpath(attempt,"original_primal_dual.jsonl.gz"),true) do io
        for result in 1:JuMP.result_count(model)
            if JuMP.primal_status(model;result)!=R1.MOI.NO_SOLUTION
                evaluate=v->value_at(v,result)
                for v in JuMP.all_variables(original)
                    SeriesBPlusResultEvidence.jsonline(io,(;result,kind="primal",index=JuMP.index(v).value,
                        value=evaluate(v)))
                end
                SeriesBPlusResultEvidence.jsonline(io,(;result,kind="original_economic_objective",
                    value=JuMP.value(evaluate,JuMP.objective_function(original))))
            end
            if JuMP.dual_status(model;result)!=R1.MOI.NO_SOLUTION
                for row in image.rows
                    y=SeriesBPlusResultEvidence.optional(() -> JuMP.dual(refs[row.normalized];result))
                    value=isnothing(y.value) ? nothing : SeriesBPlusResultEvidence.serializable(
                        (R1A_DIVISOR*row.multiplier).*y.value)
                    SeriesBPlusResultEvidence.jsonline(io,(;result,kind="backmapped_dual",
                        index=row.original.value,index_type=string(typeof(row.original)),value,reason=y.reason))
                end
            end
        end
    end
    if JuMP.has_values(model)
        evaluate=v->value_at(v,1)
        RegisteredD24Evidence.export_point!(attempt,built,id;r1a_root,
            evaluate=e->e isa JuMP.VariableRef ? evaluate(e) : JuMP.value(evaluate,e))
    end
end

function r1a_resource_grant(grant; variant="T02-R1A", excluded_accounts=())
    path=grant["resource_grant_path"]
    sha=native_sha(path)
    sha==grant["resource_grant_sha256"] || error("R1A resource grant identity differs")
    receipt=JSON.parsefile(path)
    receipt["status"]=="GRANTED" && receipt["variant"]==variant &&
        receipt["native_solver_limit_s"]===1800 && receipt["execution_authorized"]===true &&
        receipt["covers_full_actual_elapsed_including_overrun"]===true &&
        all(receipt[k]==grant[k] for k in ("attempt_id","resource_account","production_root","production_headroom_bytes")) ||
        error("R1A resource grant does not authorize the registered execution")
    previous=grant["original_t02_registration_path"]
    native_sha(previous)==R1A_BASE_REGISTRATION &&
        JSON.parsefile(previous)["resource_account"]!=receipt["resource_account"] &&
        !(receipt["resource_account"] in excluded_accounts) ||
        error("R1A requires a separate account from the consumed T02 account")
    return sha
end

function run_t02_r1a(registration,digest)
    native_sha(registration)==digest || error("R1A registration digest differs")
    grant=JSON.parsefile(registration)
    grant["schema"]=="paper_a.t02_r1a.registration.v1" && grant["status"]=="AUTHORIZED" &&
        grant["variant"]=="T02-R1A" && grant["attempt_limit"]===1 && grant["no_repeat_exception"]=="#002" &&
        grant["overrun_funded"]===true && !isempty(strip(grant["resource_account"])) &&
        !isempty(strip(grant["attempt_id"])) && !isempty(strip(grant["s_gov_decision"])) ||
        error("R1A needs separately registered one-attempt authority and funding")
    resource_sha=r1a_resource_grant(grant)
    for (name,sha) in grant["production_source_sha256"]
        native_sha(joinpath(@__DIR__,name))==sha || error("R1A production source differs: $name")
    end
    all(haskey(grant["production_source_sha256"],n) for n in ("run_t02_r1a.jl","T02R1A.jl",
        "qualify_t02_r1.jl","T02R1Transform.jl","RunSeriesBPlusCore.jl","SeriesBPlusResultEvidence.jl",
        "RegisteredD24Evidence.jl","probe_registered_d24_native.jl","NativeStrengthReference.jl",
        "Measure-SeriesBPlusRun.ps1")) ||
        error("R1A production source registration is incomplete")
    admission=grant["native_admission_path"]
    native_sha(admission)==grant["native_admission_sha256"] || error("R1A native admission identity differs")
    expected=JSON.parsefile(admission)
    expected["variant"]=="T02-R1A" && expected["lambda"]==0 && expected["optimizer_calls"]==0 ||
        error("Incorrect solver-free R1A native admission")
    verification=grant["native_psd_verification_path"]
    native_sha(verification)==grant["native_psd_verification_sha256"] ||
        error("R1A PSD verification identity differs")
    verified=JSON.parsefile(verification)
    verified["status"]=="PASS" && verified["native_task_sha256"]==expected["native_task_sha256"] &&
        verified["expected_psd_sha256"]==expected["expected_psd_sha256"] ||
        error("R1A PSD verification differs from the admitted native model")
    root=RegisteredD24Evidence.r1a_production_root(grant["production_root"])
    identity=Dict("lambda"=>0,"row_coordinates"=>"transformed; original-coordinate primal and dual have a separate stream")
    function prepare!(native_dir)
        built,base=r1a_build(grant["original_t02_registration_path"])
        image=r1a_exact_image(built)
        build_end=r1a_utc()
        fresh=r1a_attach!(native_dir,built,image,r1a_profile(base["production_solver_settings"]))
        for k in ("native_model_content_sha256","column_map_sha256","solver_library_sha256",
                  "solver_version","effective_settings","expected_psd_sha256",
                  "original_column_scaling_sha256","original_row_scaling_sha256")
            fresh[k]==expected[k] || error("Live R1A native profile or identity differs: $k")
        end
        export! = (attempt,id,identity)->r1a_export!(attempt,built,image,id,identity;r1a_root=root)
        return (;model=image.model,fresh,build_end,export!)
    end
    return t02_followup_execute(prepare!,grant,digest,resource_sha,root,
        RegisteredD24Evidence.R1A_PRODUCTION_ROOTS,identity)
end

function t02_followup_execute(prepare!,grant,digest,resource_sha,root,roots,identity;
                              reservation_folder=grant["variant"],prior_abort_check=nothing)
    variant=grant["variant"]
    canon=RegisteredD24Evidence.r1a_path_key
    reserve=grant["production_headroom_bytes"]
    reserve isa Int && reserve>0 && diskstat(root).available>=reserve ||
        error("R1A registered production headroom is unavailable")
    monitor=realpath(ENV["PAPER_A_BPLUS_MEASURED_OUTPUT"])
    startswith(canon(monitor),canon(root)*"/") && isfile(joinpath(monitor,"resource_samples.csv")) ||
        error("R1A monitor is outside the production custody")
    session=joinpath(monitor,"monitor_session.json")
    monitor_session=JSON.parsefile(session)
    monitor_session["schema"]=="paper_a.series_bplus.monitor_session.v1" &&
        monitor_session["root_pid"]==getpid() && monitor_session["registered_free_bytes"]==reserve ||
        error("R1A monitor process identity or registered free space differs")
    lock=joinpath(realpath(BPLUS_LEGACY_ROOT),"production_active")
    mkdir(lock)
    try
        if isnothing(prior_abort_check)
            all(r->!ispath(joinpath(r,variant)) && !ispath(joinpath(r,variant*"-RECOVERY")),roots) ||
                error("The single $variant attempt has already been reserved on D: or E:")
        else
            prior_abort_check()
            all(r->!ispath(joinpath(r,reservation_folder)),roots) ||
                error("The authorized recovery has already been reserved")
        end
        attempt=joinpath(root,reservation_folder)
        mkdir(attempt)
        id=grant["attempt_id"]
        merge!(identity,Dict("registration_sha256"=>digest,"admission_sha256"=>grant["native_admission_sha256"],
            "resource_account"=>grant["resource_account"],"resource_grant_sha256"=>resource_sha,
            "production_root"=>root,"production_headroom_bytes"=>reserve,
            "attempt_id"=>id,"status"=>"PENDING_ORIGINAL_EVIDENCE_REVIEW"))
        native_json(joinpath(attempt,"reservation_start.json"),identity)
        started=r1a_utc()
        try
            native_dir=joinpath(attempt,"native")
            mkdir(native_dir)
            (;model,fresh,build_end,export!)=prepare!(native_dir)
            merge!(identity,Dict("native_model_content_sha256"=>fresh["native_model_content_sha256"],
                "column_map_sha256"=>fresh["column_map_sha256"],"effective_settings"=>fresh["effective_settings"],
                "monitor_session_sha256"=>native_sha(session),"solver_library_sha256"=>fresh["solver_library_sha256"]))
            native_json(joinpath(attempt,"attempt.json"),identity)
            diskstat(root).available>=reserve || error("R1A live headroom fell below the registered amount")
            entry=joinpath(attempt,"optimizer_entry.json")
            optimizer_start=r1a_utc()
            native_json(entry*".pending",merge(identity,Dict("optimizer_start_utc"=>optimizer_start)))
            mv(entry*".pending",entry)
            timer=time_ns()
            wall=time()
            optimizer_error=nothing
            try
                JuMP.optimize!(model)
            catch e
                optimizer_error=sprint(showerror,e)
            finally
                elapsed=max((time_ns()-timer)/1e9,time()-wall)
                stop=r1a_utc()
                native_json(joinpath(attempt,"termination.json"),merge(identity,Dict(
                    "optimizer_wall_s"=>elapsed,"cap_s"=>1800,"wall_overshoot_s"=>max(0.0,elapsed-1800),
                    "optimizer_start_utc"=>optimizer_start,"optimizer_end_utc"=>stop,
                    "solver_error"=>optimizer_error,
                    "termination_status"=>bplus_terminal_attribute(() -> string(JuMP.termination_status(model))),
                    "native_result_count"=>bplus_terminal_attribute(() -> JuMP.result_count(model)))))
                native_json(joinpath(monitor,"measured_phases.json"),Dict("candidate_id"=>variant,
                    "build_start_utc"=>started,"build_end_utc"=>build_end,
                    "optimizer_start_utc"=>optimizer_start,"optimizer_end_utc"=>stop))
            end
            export!(attempt,id,identity)
            isnothing(optimizer_error) || error("Optimizer returned an error; $variant evidence retained")
        catch e
            native_json(joinpath(attempt,"execution_failure.json"),Dict("error"=>sprint(showerror,e),
                "optimizer_entry_recorded"=>isfile(joinpath(attempt,"optimizer_entry.json"))))
            rethrow()
        finally
            artifacts=Dict(relpath(joinpath(dir,name),attempt)=>native_sha(joinpath(dir,name))
                for (dir,_,files) in walkdir(attempt) for name in files)
            native_json(joinpath(attempt,"raw_output_sha256.json"),artifacts)
        end
    finally
        rm(lock)
    end
end

if abspath(PROGRAM_FILE)==@__FILE__
    length(ARGS)==2 || error("Expected R1A_REGISTRATION REGISTRATION_SHA256")
    run_t02_r1a(ARGS...)
end
