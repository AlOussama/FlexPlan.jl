# Authorized construction and native serialization only. This entry point has no solve path.
include("probe_registered_d24_native.jl")
using LinearAlgebra

column_id(v) = JuMP.index(v).value

function operational_signature(built, original_count; excluded_rows=())
    model = built.pm.model
    omitted = Set{JuMP.ConstraintRef}(excluded_rows)
    for certificate in values(get(built.pm.ext,:paper_a_certificates,Dict()))
        for c in (certificate.kind=="LOCAL" ? certificate.blocks : (certificate,))
            hasproperty(c,:rows) && union!(omitted,c.rows)
        end
    end
    for anchor in values(get(built.pm.ext,:paper_a_series_anchor_rows,Dict()))
        union!(omitted,anchor.rows)
    end
    rows = String[]
    for (F,S) in JuMP.list_of_constraint_types(model)
        F <: Union{JuMP.VariableRef,JuMP.GenericQuadExpr} && continue
        S <: Union{NativeMOI.SecondOrderCone,NativeMOI.RotatedSecondOrderCone,NativeMOI.PositiveSemidefiniteConeTriangle,
            NativeMOI.PositiveSemidefiniteConeSquare} && continue
        for ref in JuMP.all_constraints(model,F,S)
            ref in omitted && continue
            object = JuMP.constraint_object(ref)
            terms,constant = G3Readback.coefficients(object.func,column_id)
            all(<=(original_count),keys(terms)) || continue
            lo,hi = scalar_bounds(object.set)
            push!(rows,repr(row_signature(terms,lo-constant,hi-constant)))
        end
    end
    domains = sort!([(column_id(v),domain) for (v,domain) in expected_domains(model)
        if column_id(v)<=original_count];by=first)
    objective,constant = G3Readback.coefficients(JuMP.objective_function(model),column_id)
    meta = repr((JuMP.objective_sense(model),constant,sort!(collect(objective);by=first),domains))
    return (;count=length(rows), sha256=bytes2hex(sha256(join([meta;sort!(rows)],"\n"))))
end

function verify_policy_rows(built,raw,policy)
    pm = built.pm
    anchors = get(pm.ext,:paper_a_series_anchor_rows,Dict())
    isempty(anchors) && policy===nothing && return (;count=0,sha256=nothing)
    length(anchors)==24 && policy!==nothing || error("incorrect anchored hour coverage")
    signatures = String[]
    for nw in sort!(collect(keys(anchors)))
        ref = PM.ref(pm,nw)
        regional = ref[:paper_a_regional]
        snap = raw["nw"][string(nw)]
        active = PM.var(pm,nw,:na_block)
        attached = anchors[nw]
        length(attached.rows)==length(policy.components) || error("incorrect anchor row count")
        for (k,c) in enumerate(attached.rows)
            expression = JuMP.AffExpr(0.0)
            nodes = Set(policy.components[k])
            for (key,_) in ref[:paper_a_coefficients]
                table,id = key
                src = snap[string(table)][string(id)]
                src["region_id"] in nodes || continue
                beta = src["mu_str"]*src["b_block"]
                iszero(beta) && continue
                src["fixed_strength_already_in_network"]===false || error("unexpected folded anchor source")
                JuMP.add_to_expression!(expression,beta,FP._paper_a_strength_count(pm,nw,key,active[key]))
            end
            obj = JuMP.constraint_object(c)
            JuMP.isequal_canonical(obj.func,expression) && obj.set.lower==policy.delta[k] ||
                error("anchor coefficients/threshold differ from original eligible credit at $nw/$k")
            terms,constant = G3Readback.coefficients(obj.func,column_id)
            push!(signatures,repr((nw,k,row_signature(terms,obj.set.lower-constant,Inf))))
        end
    end
    return (;count=length(signatures), sha256=bytes2hex(sha256(join(signatures,"\n"))))
end

function verify_series_operator(built,raw,legacy_ref,path_edges)
    residual = 0.0
    rowsum = big(0)//big(1)
    for nw in FP.nw_ids(built.pm)
        ref = PM.ref(built.pm,nw,:paper_a_regional)
        original = legacy_ref[nw]
        ref.regions==original.regions && ref.Y==original.Y && ref.L==original.L &&
            ref.B0_reference_residual==original.B0_reference_residual || error("operational π/legacy stamp changed")
        for i in axes(ref.B0,1),j in axes(ref.B0,2)
            i==j && continue
            ref.B0[i,j]==original.B0[i,j] || error("changed passive offdiagonal")
        end
        witness = FP.PaperADiagnostics.series_incidence(raw,nw)
        residual = max(residual,maximum(abs,ref.B0-witness))
        for i in axes(ref.B0,1)
            rowsum=max(rowsum,abs(sum(Rational{BigInt}.(ref.B0[i,:]))))
        end
        index = Dict(b=>i for (i,b) in enumerate(ref.retained))
        for (a,b,w) in path_edges
            -ref.B0[index[a],index[b]] >= w || error("native source graph falls below path certificate")
        end
    end
    residual<=1e-11 && rowsum<=1e-10 || error("SERIES operator exceeds independent assembly/roundoff bounds")
    return (;independent_max_entry_residual=residual, exact_row_sum_max=Float64(rowsum,RoundUp))
end

function run_series_s2(config)
    case = config["case"]
    case_sha = config["case_sha256"]
    native_sha(case)==case_sha || error("frozen prepared case bytes differ")
    raw = JSON.parsefile(case)
    certificate = config["anchor_certificate"]
    native_sha(certificate)==config["anchor_certificate_sha256"] || error("unbound series anchor certificate")
    policy_data = JSON.parsefile(certificate)
    policy_data["operator"]=="SERIES_V1" && policy_data["policy"]=="SERIES_ANCHOR" &&
        policy_data["units"]=="pu_100MVA" && policy_data["roundoff_margin_pu"]==1e-10 &&
        policy_data["independent_parameter_reviewer"]=="/root/s2_parameter_review" ||
        error("unqualified anchor operator, units or parameter certificate")
    policy = FP.SeriesIslandAnchor(policy_data["components"],policy_data["delta"],policy_data["inverse_caps"],
        policy_data["case_sha256"],config["anchor_certificate_sha256"])
    output=realpath(config["output"])
    startswith(uppercase(replace(output,'\\'=>'/')),"E:/") || error("S2 evidence belongs on E:")
    report=Dict{String,Any}("case_sha256"=>case_sha,"anchor_sha256"=>policy.sha256,
        "optimizer_calls"=>0,"new_solver_wall_s"=>0,"cases"=>Dict())
    ledger=report["cases"]
    only_route = get(config,"only_route",nothing)
    only_route in (nothing,"I-M0-ALL-PSD") || error("unrecognized changed-only S2 selection")
    for integer in (false,true)
        domain=integer ? "I" : "C"
        only_route!==nothing && !integer && continue
        legacy = build_prepared_d24(case,case_sha,config["native_csv_dir"],config["cost_bridge"],"BASE",1,integer)
        count = JuMP.num_variables(legacy.pm.model)
        baseline = operational_signature(legacy,count)
        legacy_ref = Dict(nw=>PM.ref(legacy.pm,nw,:paper_a_regional) for nw in FP.nw_ids(legacy.pm))
        legacy = nothing
        GC.gc()
        cases = Tuple{String,Union{Nothing,FP.SeriesIslandAnchor}}[
            ("BASE",nothing),("LOCAL",nothing),("G0",nothing),("M0-ALL",nothing)]
        !integer && append!(cases,[("LOCAL",policy),("L-COL",policy)])
        for (target,anchor) in cases
            name = domain * "-" * target * (anchor===nothing ? "-PSD" : "-ANCHOR")
            only_route!==nothing && name!=only_route && continue
            println("S2_BEGIN ",name); flush(stdout)
            current=Dict{String,Any}("status"=>"BUILD_STARTED","optimized"=>false)
            ledger[name]=current
            try
                built = build_prepared_d24(case,case_sha,config["native_csv_dir"],config["cost_bridge"],target,1,integer;series=true,anchor)
                canonical = operational_signature(built,count)
                canonical==baseline || error("original operational rows, bounds or objective changed")
                current["operational_identity"] = canonical
                current["operator"] = verify_series_operator(built,raw,legacy_ref,policy_data["path_edges"])
                current["anchor"] = verify_policy_rows(built,raw,anchor)
                current["status"]="ASSEMBLED"
                optimizer = if target=="L-COL"
                    settings = NativeG3Solver.gurobi_options()
                    settings["NonConvex"] = 2
                    JuMP.optimizer_with_attributes(Gurobi.Optimizer,settings...)
                else
                    nothing
                end
                receipt = probe_d24_native!(built,joinpath(output,name);case_sha256=case_sha,optimizer).receipt
                current["native_receipt_sha256"]=native_sha(joinpath(output,name,"native_probe_receipt.json"))
                current["native_model_sha256"]=receipt["native_model_sha256"]
                current["profile_sha256"]=built.profile
                current["operator_tag"]="SERIES_V1"
                current["policy_tag"]=anchor===nothing ? "SERIES_PSD" : "SERIES_ANCHOR"
                current["anchor_sha256"]=anchor===nothing ? nothing : anchor.sha256
                current["route"]=target=="M0-ALL" ? (integer ? "EXACT_COUNT_BITS" : "MCCORMICK_OUTER") :
                    target=="L-COL" ? "EXACT_ANCHORED_COLUMNS_NONCONVEX_QCP" :
                    target=="BASE" ? "NO_STRENGTH" : integer ? "EXACT_COMPLETE_EDGE_SOC" : "EXACT_PSD"
                current["status"]=receipt["status"]
            catch e
                current["error_stage"]=current["status"]
                current["status"]="FAILED_PRESERVED"
                current["error"]=sprint(showerror,e)
                showerror(stderr,e,catch_backtrace()); println(stderr)
            finally
                native_json(joinpath(output,"S2_CASE_LEDGER.json"),report)
                println("S2_END ",name," ",current["status"]); flush(stdout)
                GC.gc()
            end
        end
    end
    if all(haskey(ledger,n) && haskey(ledger[n],"anchor") for n in ("C-LOCAL-ANCHOR","C-L-COL-ANCHOR"))
        report["anchored_pair_equal"]=ledger["C-LOCAL-ANCHOR"]["anchor"]==ledger["C-L-COL-ANCHOR"]["anchor"]
    end
    native_json(joinpath(output,"S2_CASE_LEDGER.json"),report)
end

if abspath(PROGRAM_FILE)==@__FILE__
    length(ARGS)==1 || error("Usage: qualify_series_s2.jl E:/.../config.json")
    run_series_s2(JSON.parsefile(only(ARGS)))
end
