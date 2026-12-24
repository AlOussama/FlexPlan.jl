include("readback_t02_r1b.jl")
include("run_t02_r1a.jl")

const R1B_ADMISSION_SHA = "5b276701212a21ea3f09da092f2e7f7fcf23a6b9bab31941eb7ca6a2e7c3edc7"
const R1B_PSD_SHA = "f693a722ff1249e63a8a5d82345686907d77939c7d060be37f352e5300e658ed"
const R1B_COLUMN_SHA = "bfbbb0172edc5c2882a25d08353eb194faf63218246e2ec85f1a70b1e7171f37"
const R1B_FIRST_ABORT_SHA = "7bb8065d0bcd48c7f2d3a7cc59686d60ccecce3bab5af63eccbab5c9e69b4973"
const R1B_REQUIRED_SOURCES = ("run_t02_r1b.jl","run_t02_r1a.jl","readback_t02_r1b.jl",
    "qualify_t02_r1b.jl","T02R1Transform.jl","T02R1A.jl","qualify_t02_r1.jl",
    "RegisteredD24Evidence.jl","RunSeriesBPlusCore.jl","SeriesBPlusResultEvidence.jl",
    "probe_registered_d24_native.jl","NativeStrengthReference.jl","Measure-SeriesBPlusRun.ps1")

function r1b_export!(attempt,built,vars,rows,original,id,identity,root; recovery=false)
    model=built.pm.model
    SeriesBPlusResultEvidence.capture!(attempt,model;integer=false,attempt_id=id,
        route="T02-R1B/island_local_lift/original_coordinates",objective_divisor=R1A_DIVISOR,
        identity,jsonl_encoding="jsonl+gzip",native_c_coordinates=true,transformed_rows=true)
    SeriesBPlusResultEvidence.open_result_stream(joinpath(attempt,"original_primal_dual.jsonl.gz"),true) do io
        for result in 1:JuMP.result_count(model)
            if JuMP.primal_status(model;result)!=R1.MOI.NO_SOLUTION
                vvalue=v->JuMP.value(v;result)
                for v in vars
                    SeriesBPlusResultEvidence.jsonline(io,(;result,kind="primal",
                        index=JuMP.index(v).value,value=vvalue(v)))
                end
                economic=JuMP.value(vvalue,original)
                regularized=JuMP.objective_value(model;result)*R1A_DIVISOR
                SeriesBPlusResultEvidence.jsonline(io,(;result,kind="original_economic_objective",
                    value=economic,regularized_economic_scale=regularized))
            end
            if JuMP.dual_status(model;result)!=R1.MOI.NO_SOLUTION
                for row in rows
                    original_index=JuMP.index(row)
                    y=SeriesBPlusResultEvidence.optional(() -> JuMP.dual(row;result))
                    value=isnothing(y.value) ? nothing :
                        SeriesBPlusResultEvidence.serializable(R1A_DIVISOR.*y.value)
                    SeriesBPlusResultEvidence.jsonline(io,(;result,kind="backmapped_dual",
                        index=original_index.value,index_type=string(typeof(original_index)),
                        value,reason=y.reason))
                end
            end
        end
    end
    if JuMP.has_values(model)
        RegisteredD24Evidence.export_point!(attempt,built,id;r1b_root=root,r1b_recovery=recovery,
            original_variables=vars)
    end
end

function r1b_validate_registration(registration,digest)
    native_sha(registration)==digest || error("R1B registration digest differs")
    grant=JSON.parsefile(registration)
    grant["schema"]=="paper_a.t02_r1b.registration.v1" && grant["status"]=="AUTHORIZED" &&
        grant["variant"]=="T02-R1B" && grant["attempt_limit"]===1 && grant["no_repeat_exception"]=="#002/T02/R1A" &&
        grant["overrun_funded"]===true && !isempty(strip(grant["resource_account"])) &&
        !isempty(strip(grant["attempt_id"])) && !isempty(strip(grant["s_gov_decision"])) ||
        error("R1B needs separately registered one-attempt authority and funding")
    resource_sha=r1a_resource_grant(grant;variant="T02-R1B",excluded_accounts=("T02-R1A-20261214-SINGLE",))
    for name in R1B_REQUIRED_SOURCES
        native_sha(joinpath(@__DIR__,name))==grant["production_source_sha256"][name] ||
            error("R1B production source differs: $name")
    end
    admission=grant["native_admission_path"]
    verification=grant["native_psd_verification_path"]
    native_sha(admission)==grant["native_admission_sha256"]==R1B_ADMISSION_SHA &&
        native_sha(verification)==grant["native_psd_verification_sha256"]==R1B_PSD_SHA ||
        error("R1B admitted receipts differ")
    expected=JSON.parsefile(admission)
    column_path=joinpath(dirname(admission),"native_columns.csv")
    native_sha(column_path)==R1B_COLUMN_SHA || error("Admitted R1B native column map differs")
    expected["column_map_sha256"]=R1B_COLUMN_SHA
    verified=JSON.parsefile(verification)
    expected["scope"]=="T02_R1B_PRODUCTIVE_NATIVE_READBACK" && expected["optimizer_calls"]==0 &&
        verified["status"]=="PASS" && verified["native_task_sha256"]==expected["native_task_sha256"] ||
        error("R1B native evidence is inapplicable")
    return (;grant,resource_sha,expected)
end

function r1b_check_first_abort(grant,root,roots)
    grant["preoptimization_recovery_authorized"]===true &&
        grant["prior_preoptimization_manifest_sha256"]==R1B_FIRST_ABORT_SHA &&
        grant["attempt_id"]=="T02-R1B-20261214-02" ||
        error("R1B recovery needs the specific one-time Owner authorization")
    canon=RegisteredD24Evidence.r1a_path_key
    canon(root)==canon(first(roots)) || error("R1B recovery is authorized on D: only")
    previous=joinpath(root,"T02-R1B")
    path=joinpath(previous,"raw_output_sha256.json")
    native_sha(path)==R1B_FIRST_ABORT_SHA || error("First R1B manifest differs")
    for (name,sha) in JSON.parsefile(path)
        native_sha(joinpath(previous,name))==sha || error("First R1B evidence differs: $name")
    end
    !ispath(joinpath(previous,"optimizer_entry.json")) && !ispath(joinpath(previous,"termination.json")) &&
        !ispath(joinpath(last(roots),"T02-R1B")) &&
        JSON.parsefile(joinpath(previous,"execution_failure.json"))["optimizer_entry_recorded"]===false ||
        error("A prior solver entry or terminal prevents recovery")
    return nothing
end

function run_t02_r1b(registration,digest)
    (;grant,resource_sha,expected)=r1b_validate_registration(registration,digest)
    roots=RegisteredD24Evidence.R1B_PRODUCTION_ROOTS
    root=RegisteredD24Evidence.r1a_production_root(grant["production_root"];roots)
    recovery=get(grant,"preoptimization_recovery_authorized",false)===true
    check=recovery ? ()->r1b_check_first_abort(grant,root,roots) : nothing
    folder=recovery ? "T02-R1B-RECOVERY" : "T02-R1B"
    identity=Dict("lambda"=>R1_REF*R1_EPSILON,"epsilon_reg"=>R1_EPSILON,
        "objective_divisor"=>R1A_DIVISOR,
        "row_coordinates"=>"Original T02 rows and separate L1 epigraph rows")
    function prepare!(native_dir)
        _,stream=r1b_archive(grant["r1a_terminal_path"])
        _,point=r1b_saved_duals(stream)
        built,base=r1a_build(grant["original_t02_registration_path"])
        model=built.pm.model
        vars=JuMP.all_variables(model)
        rows=JuMP.all_constraints(model;include_variable_in_set_constraints=true)
        original=JuMP.objective_function(model)
        build_end=r1a_utc()
        fresh=r1b_readback!(native_dir,built,base,grant["original_t02_terminal_path"],point;
            export_cost_fixture=false)
        fresh["column_map_sha256"]=native_sha(joinpath(native_dir,"native_columns.csv"))
        for k in ("native_model_content_sha256","column_map_sha256","solver_library_sha256",
                  "solver_version","effective_settings","expected_psd_sha256",
                  "lp_objective_decomposition_sha256","objective_conditioning","cost_reconstruction_exact")
            fresh[k]==expected[k] || error("Live R1B native profile or identity differs: $k")
        end
        export! = (attempt,id,identity)->r1b_export!(attempt,built,vars,rows,original,id,identity,root;recovery)
        return (;model,fresh,build_end,export!)
    end
    return t02_followup_execute(prepare!,grant,digest,resource_sha,root,roots,identity;
        reservation_folder=folder,prior_abort_check=check)
end

if abspath(PROGRAM_FILE)==@__FILE__
    length(ARGS)==2 || error("Expected R1B_REGISTRATION REGISTRATION_SHA256")
    run_t02_r1b(ARGS...)
end
