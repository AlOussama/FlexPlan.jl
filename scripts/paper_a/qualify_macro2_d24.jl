# Technical 2A entry point. No optimize!, presolve, registration or attempt code.
include("qualify_series_bplus_core.jl")
include("T01TechnicalContract.jl")
include("T01NativeEvidence.jl")
import Libdl

const MACRO2_TARGETS = Dict(
    "T01" => (pf="DCP",target="G0",route=:unscaled_edge),
    "T02" => (pf="DCP",target="LOCAL",route=:island_local_lift),
    "T03" => (pf="SOC-WR",target="G0",route=:unscaled_edge),
)

function verify_macro2_strength(built)
    pm = built.pm
    certificates = pm.ext[:paper_a_certificates]
    sort!(collect(keys(certificates))) == collect(1:24) || error("Incomplete Macro 2 hour roster")
    if built.macro2_route==:unscaled_edge
        verify_bplus_threshold(built)==888 || error("Incomplete original G0 diagonal check")
        for (nw,c) in certificates
            online = FP._paper_a_online_expressions!(pm,nw)
            B = PM.ref(pm,nw,:paper_a_regional).B0
            expected = [(i,j) for i in 1:37 for j in i+1:37 if !iszero(B[i,j])]
            c.edges==expected && length(expected)==52 && length(c.rows)==37 ||
                error("Incomplete G0 component at hour $nw")
            for (k,(i,j)) in enumerate(expected)
                cone = JuMP.constraint_object(c.cones[k])
                coordinates = [c.q[k,1]+c.q[k,2],c.q[k,1]-c.q[k,2],2*B[i,j]]
                all(JuMP.isequal_canonical(actual,JuMP.AffExpr(0.0)+want)
                    for (actual,want) in zip(cone.func,coordinates)) ||
                    error("Wrong G0 edge factors at $nw/$i/$j")
                JuMP.isequal_canonical(online.B[i,j],JuMP.AffExpr(B[i,j])) ||
                    error("Wrong G0 passive edge at $nw/$i/$j")
            end
        end
        return (edges=1248,allocations=2496,budgets=888)
    end
    for (nw,c) in certificates
        x = FP._paper_a_online_expressions!(pm,nw)
        sizes = sort!([length(b.indices) for b in c.blocks])
        roster = vcat([b.indices for b in c.blocks]...,[s.index for s in c.singletons])
        sizes==[2,3,4,25] && sort(roster)==collect(1:37) && length(c.singletons)==3 ||
            error("Wrong LOCAL island roster at $nw")
        for s in c.singletons
            row = JuMP.constraint_object(s.row)
            i = s.index
            JuMP.isequal_canonical(row.func-row.set.lower,x.B[i,i]-2*x.p_fl[i]) ||
                error("Wrong LOCAL singleton coefficient at $nw/$i")
        end
        for b in c.blocks
            m = length(b.indices)
            mat = psd_matrix(b)
            W = Dict((i,j)=>v for ((i,j),v) in zip([(i,j) for i in 1:m for j in i+1:m],b.w))
            length(W)==m*(m-1)÷2 && all(v->!JuMP.has_lower_bound(v) && !JuMP.has_upper_bound(v) &&
                !JuMP.is_fixed(v) && !JuMP.is_binary(v) && !JuMP.is_integer(v),b.w) ||
                error("LOCAL W offdiagonal must be free")
            for j in 1:2m, i in 1:j
                want = if j <= m
                    x.B[b.indices[i],b.indices[j]]
                elseif i <= m
                    i==j-m ? x.p_fl[b.indices[i]] : 0.0
                elseif i==j
                    x.p_fl[b.indices[i-m]]/2
                else
                    W[(i-m,j-m)]
                end
                JuMP.isequal_canonical(mat[i,j],JuMP.AffExpr(0.0)+want) ||
                    error("Wrong shared LOCAL coefficient at $nw/$(b.island)/$i/$j")
            end
        end
    end
    return (blocks=96,triangle_slots=32208,free_w=7440,singletons=72)
end

function verify_macro2_socwr(output)
    base = joinpath(BPLUS_HISTORICAL_NATIVE_ROOT,"P1_C1_SOCWR_C_BASE_NATIVE_05","native")
    path = joinpath(base,"socwr_operating_cones.json")
    native_sha(path)=="9cf5a30a32dc25e6fafeb52b3a8dd254868e664278349de6c48eeef4aff8ca7e" ||
        error("Historical BASE operating cone evidence differs")
    column = Dict(row.native_column=>row.jump_index for row in CSV.File(joinpath(base,"native_columns.csv")))
    expected = JSON.parsefile(path)
    actual = JSON.parsefile(joinpath(output,"socwr_lifted_operating_cones.json"))
    signature(row,kind,col) = repr((kind,[(
        Tuple(sort!([(col(i),v) for (i,v) in zip(c["cols"],c["vals"])])),c["constant"])
        for c in row["coordinates"]]))
    original_kind(row) = length(row["coordinates"])==4 ? "RSOC" : "SOC"
    sort!([signature(row,original_kind(row),i->column[i]) for row in expected]) ==
        sort!([signature(row,row["kind"],identity) for row in actual]) ||
        error("Gurobi SOC-WR operating cones differ from historical original")
    return length(expected)
end

function qualify_t01_technical(manifest,digest,config,case_path,archive,out)
    gate = T01TechnicalContract.verify_gate(manifest,digest,out,config,case_path,archive)
    return qualify_macro2_d24("T01",config,case_path,out,archive;gate,manifest_sha256=digest)
end

function qualify_macro2_d24(id,config_path,case_path,out,settings_path;gate=nothing,manifest_sha256=nothing)
    id=="T01" && isnothing(gate) && error("Current T01 qualification requires the test-only manifest")
    Sys.iswindows() || error("Macro 2 is bound to the local Windows evidence host")
    custody_parent = realpath(dirname(abspath(out)))
    macro2_custody_prefix(custody_parent)
    diskstat(custody_parent).available >= 8 * 2^30 || error("Insufficient Macro 2 custody headroom")
    ispath(out) && error("Existing qualification directory")
    target = MACRO2_TARGETS[id]
    pf = target.pf
    case_sha = pf=="DCP" ? BPLUS_CASE_SHA :
        "d6e00d50680ee2e03581123ec07ff47f139005e9e6897176c742891bc8df7dde"
    config = JSON.parsefile(config_path)
    stages = NamedTuple[]
    if !isnothing(gate)
        id=="T01" && T01TechnicalContract.identity_matches(gate) || error("T01 manifest cannot select another route")
        push!(stages,T01TechnicalContract.check_stage(gate,custody_parent,"build"))
        reference = JSON.parsefile(settings_path)
        settings = reference["native_settings"]
        reference["backend"]=="gurobi" && reference["solver_version"]=="13.0.3" &&
            reference["macro2_route"]=="unscaled_edge" && reference["integer"]===false &&
            reference["profile_sha256"]==T01TechnicalContract.PROFILE_SHA &&
            reference["objective_divisor"]==1 && settings["QCPDual"]==1 || error("Wrong T01 archived effective profile")
        options = (;optimizer=JuMP.optimizer_with_attributes(Gurobi.Optimizer,settings...),objective_divisor=1.0)
    else
        options = bplus_reference_options(settings_path,pf=="SOC-WR" ? "I" : "C",target.target;pf)
    end
    if isnothing(gate) && target.route==:unscaled_edge
        reference = pf=="SOC-WR" ? options :
            bplus_reference_options(settings_path,"C","BASE")
        settings = NativeG3Solver.recorded_options(reference.optimizer)
        settings["QCPDual"] = 1
        options = merge(reference,(;optimizer=JuMP.optimizer_with_attributes(Gurobi.Optimizer,settings...)))
    end
    mkdir(out)
    t0 = time_ns()
    report = Dict{String,Any}("id"=>id,"scope"=>target,"source_case_sha256"=>case_sha,
        "input_config_sha256"=>native_sha(config_path),"settings_sha256"=>native_sha(settings_path),
        "optimizer_calls"=>0,"presolve_calls"=>0,"attempt_booking"=>false,
        "optimizer_wall_s"=>nothing,"optimizer_result_availability"=>"OPTIMIZE_NOT_CALLED")
    report["disk_free_before_bytes"] = diskstat(out).available
    if !isnothing(gate)
        report["technical_manifest_sha256"] = manifest_sha256
        report["test_only"] = true
        report["productive_admission"] = false
        report["stage_resources"] = stages
    end
    native_json(joinpath(out,"preflight.json"),report)
    try
        built = build_prepared_d24(case_path,case_sha,config["native_csv_dir"],
            config["cost_bridge"],target.target,2,false;series=true,bplus_core=true,pf,macro2_route=target.route)
        report["build_wall_s"] = (time_ns()-t0)/1e9
        report["strength"] = verify_macro2_strength(built)
        count = pf=="DCP" ? BPLUS_BASE_COLUMNS : BPLUS_SOCWR_BASE_COLUMNS
        excluded_rows = target.route==:island_local_lift ?
            [s.row for c in values(built.pm.ext[:paper_a_certificates]) for s in c.singletons] : ()
        canonical = operational_signature(built,count;excluded_rows)
        expected = pf=="DCP" ? (count=58827,sha256=BPLUS_BASE_OPERATIONAL["C"]) :
            (count=90435,sha256="155fd8096c6e4497f6ff0f7eddc2d9a5d02ea827a6c59c78431f0441cf90f565")
        canonical==expected || error("Original scalar operation, original domain or cost differs from BASE")
        report["operational_identity"] = canonical
        report["original_cost_bridge_sha256"] = native_sha(config["cost_bridge"])
        report["anchor"] = verify_policy_rows(built,nothing,nothing)
        t1 = time_ns()
        probe_dir = joinpath(out,"native")
        if !isnothing(gate)
            built.profile==T01TechnicalContract.PROFILE_SHA && built.integer===false &&
                built.source_hashes==JSON.parsefile(settings_path)["source_hashes"] || error("T01 original build identity differs")
            push!(stages,T01TechnicalContract.check_stage(gate,out,"native_attach"))
        end
        probe = probe_d24_native!(built,probe_dir;case_sha256=case_sha,optimizer=options.optimizer,
            objective_divisor=options.objective_divisor,retain_interval_map=true)
        report["native_wall_s"] = (time_ns()-t1)/1e9
        if pf=="SOC-WR"
            report["operating_cones_matched"] = verify_macro2_socwr(probe_dir)
            probe.receipt["original_angle_rows_sha256"]==
                "1dcdca3a518766a2d70e7ee8cf0508c2c7e5893c189458d74ccab0452bf92352" ||
                error("SOC-WR native angle rows differ from BASE")
        end
        report["native_receipt_sha256"] = native_sha(joinpath(probe_dir,"native_probe_receipt.json"))
        if !isnothing(gate)
            push!(stages,T01TechnicalContract.check_stage(gate,out,"readback_export"))
            report["original_native_map"] = verify_t01_native_evidence!(out,built,probe,settings_path)
        end
        proof = SeriesBPlusResultEvidence.capture!(mkdir(joinpath(out,"no_result")),probe.model;
            integer=false,attempt_id=isnothing(gate) ? id : nothing,route="MACRO2_2A_ATTACH_ONLY",
            objective_divisor=options.objective_divisor,identity=Dict(
                "native_model_content_sha256"=>probe.receipt["native_model_content_sha256"],
                "column_map_sha256"=>probe.receipt["column_map_sha256"]),
            native_c_coordinates=!isnothing(gate),t01_evidence=!isnothing(gate))
        availability = JSON.parsefile(proof)
        availability["termination_status"]=="OPTIMIZE_NOT_CALLED" && availability["native_result_count"]==0 ||
            error("Native model must not carry optimization results")
        if !isnothing(gate)
            report["original_point"] = RegisteredD24Evidence.t01_primal_export(JuMP.primal_status(probe.model),
                ()->error("T01 attach-only mode must never export an empirical point"))
            report["native_dual_certificate"] = (;value=nothing,reason="OPTIMIZE_NOT_CALLED")
            push!(stages,T01TechnicalContract.check_stage(gate,out,"persistence"))
        end
        report["no_result_receipt_sha256"] = native_sha(proof)
        binaries = filter(p->occursin(r"(?i)(gurobi\d+|mosek64_\d+_\d+)\.dll$",p),Libdl.dllist())
        report["loaded_binary_sha256"] = Dict(basename(p)=>native_sha(p) for p in binaries)
        report["versions"] = Dict(string(nameof(m))=>string(pkgversion(m)) for m in
            (JuMP, NativeMOI, Gurobi, Mosek, MosekTools))
        report["julia_version"] = string(VERSION)
        report["julia_executable_sha256"] = native_sha(first(Base.julia_cmd().exec))
        report["project_sha256"] = native_sha(Base.active_project())
        report["manifest_sha256"] = native_sha(joinpath(dirname(Base.active_project()),"Manifest.toml"))
        report["status"] = isnothing(gate) ? "TECHNICAL_READBACK_PENDING_INDEPENDENT_2B" :
            "T01_ATTACH_ONLY_PENDING_INDEPENDENT_TECHNICAL_REVIEW"
    catch e
        report["status"] = "FAILED_PRESERVED"
        report["error"] = sprint(showerror,e)
        rethrow()
    finally
        report["total_wall_s"] = (time_ns()-t0)/1e9
        report["disk_free_after_bytes"] = diskstat(out).available
        report["process_peak_rss_bytes"] = Sys.maxrss()
        native_json(joinpath(out,"qualification.json"),report)
    end
    return report
end

if abspath(PROGRAM_FILE)==@__FILE__
    length(ARGS)==5 || error("Expected T01|T02|T03 CONFIG CASE OUTPUT SETTINGS_REFERENCE")
    qualify_macro2_d24(ARGS...)
end
