# Included by the existing Macro 2 qualification entry after its model/probe code.
function t01_scalar_native_key(model, native, ref, set)
    if set isa NativeMOI.Interval
        cache = JuMP.backend(model)
        bridged_model = cache.optimizer
        bridged_index = cache.model_to_optimizer_map[JuMP.index(ref)]
        NativeMOI.Bridges.is_bridged(bridged_model,bridged_index) || error("T01 interval is missing its slack bridge")
        bridge = NativeMOI.Bridges.bridge(bridged_model,bridged_index)
        bridge isa NativeMOI.Bridges.Constraint.ScalarSlackBridge || error("Unexpected T01 interval bridge")
        index = only(NativeMOI.get(bridge,NativeMOI.ListOfConstraintIndices{
            NativeMOI.ScalarAffineFunction{Float64},NativeMOI.EqualTo{Float64}}()))
        slack = only(NativeMOI.get(bridge,NativeMOI.ListOfVariableIndices()))
        return Gurobi._info(native,index).row - 1, Int(Gurobi.c_column(native,slack))
    end
    return Gurobi._info(native,JuMP.optimizer_index(ref)).row - 1, nothing
end

function verify_t01_native_evidence!(out,built,probe,archive_path)
    model, receipt = probe.model, probe.receipt
    native = JuMP.unsafe_backend(model)
    JuMP.termination_status(model)==NativeMOI.OPTIMIZE_NOT_CALLED && JuMP.result_count(model)==0 ||
        error("T01 model must have no optimizer result")
    archive = JSON.parsefile(archive_path)
    for k in ("profile_sha256","source_case_sha256","source_hashes","column_map_sha256",
            "native_interval_projection_sha256","native_model_sha256","objective","objective_divisor",
            "backend","solver_version","native_settings")
        receipt[k]==archive[k] || error("T01 archive identity differs: $k")
    end
    effective = Dict(k=>JuMP.get_optimizer_attribute(model,k) for k in keys(archive["native_settings"]))
    effective==archive["native_settings"] || error("T01 effective native settings differ")
    effective["Method"] = JuMP.get_optimizer_attribute(model,"Method")
    effective["BarConvTol"] = JuMP.get_optimizer_attribute(model,"BarConvTol")
    attrs = Dict{String,Int}()
    for name in ("IsQCP","IsMIP","NumIntVars","NumBinVars","NumVars","NumConstrs","NumQConstrs")
        value = Ref{Cint}()
        G3Readback.ok(Gurobi.GRBgetintattr(native,name,value))
        attrs[name] = value[]
    end
    (attrs["IsQCP"],attrs["IsMIP"],attrs["NumIntVars"],attrs["NumBinVars"],attrs["NumVars"],
        attrs["NumConstrs"],attrs["NumQConstrs"])==(1,0,0,0,52339,63459,1248) || error("Wrong T01 continuous native domain")
    libs = unique(realpath(s) for s in Libdl.dllist() if isfile(s) && occursin(r"(?i)^gurobi\d+\.dll$",basename(s)))
    length(libs)==1 && native_sha(only(libs))==T01TechnicalContract.GUROBI_SHA || error("Wrong actual T01 Gurobi library")
    folder = joinpath(out,"native")
    raw = JSON.parsefile(joinpath(folder,"g3_actual_native_readback.json"))
    interval = JSON.parsefile(joinpath(folder,"native_interval_projection.json"))
    T01TechnicalContract.require_ordinals([r["index_zero_based"] for r in raw["linear_rows"]],63459)
    T01TechnicalContract.require_ordinals([r["index_zero_based"] for r in raw["quadratic_rows"]],1248)
    expected_domains_now = expected_domains(model)
    bycol(v) = Int(Gurobi.c_column(native,JuMP.optimizer_index(v)))
    roster = Set(bycol(v) for v in keys(expected_domains_now))
    length(roster)==length(expected_domains_now)==47347 && all(d->last(d)=='C',values(expected_domains_now)) ||
        error("T01 original column roster or domain differs")
    byrow = Dict(r["index_zero_based"]=>r for r in raw["linear_rows"])
    range_rows = Dict(r["row_zero_based"]=>r for r in interval)
    length(byrow)==63459 && length(range_rows)==1248 || error("T01 native row or range roster differs")
    scalar_seen = Set{Int}()
    rows_path = SeriesBPlusResultEvidence.atomic_evidence(joinpath(out,"t01_original_linear_keys.jsonl"),nothing;
        emit=(io,unused)->begin
            for (F,S) in JuMP.list_of_constraint_types(model)
                F <: JuMP.GenericAffExpr && S <: Union{NativeMOI.EqualTo,NativeMOI.LessThan,NativeMOI.GreaterThan,NativeMOI.Interval} || continue
                for ref in JuMP.all_constraints(model,F,S)
                    obj = JuMP.constraint_object(ref)
                    key,bridge_slack = t01_scalar_native_key(model,native,ref,obj.set)
                    key in scalar_seen && error("Duplicate T01 original/native row identity")
                    push!(scalar_seen,key)
                    r = byrow[key]
                    terms,constant = G3Readback.coefficients(obj.func,bycol)
                    lo,hi = scalar_bounds(obj.set)
                    supplied = Dict(Int(k)=>v for (k,v) in zip(r["columns_zero_based"],r["coefficients"]) if !iszero(v))
                    if obj.set isa NativeMOI.Interval
                        sidecar = range_rows[key]
                        slack = Int(sidecar["native_column_zero_based"])
                        slack==bridge_slack || error("T01 interval slack identity differs")
                        coefficient = pop!(supplied,slack)
                        lower,upper = minmax(r["rhs"]-coefficient*sidecar["slack_lower"],r["rhs"]-coefficient*sidecar["slack_upper"])
                        r["sense"]=="=" && (lower,upper)==(lo-constant,hi-constant) || error("T01 original range bounds differ")
                    else
                        rhs = r["rhs"]
                        (r["sense"]=="<" ? -Inf : rhs, r["sense"]==">" ? Inf : rhs)==(lo-constant,hi-constant) ||
                            error("T01 original affine bounds or sense differs")
                    end
                    supplied==terms || error("T01 original affine row coefficients differ")
                    SeriesBPlusResultEvidence.jsonline(io,(;original_index=JuMP.index(ref).value,
                        original_family=string(S),constant,native_row_zero_based=key,native_sense=r["sense"],
                        interval=get(range_rows,key,nothing)))
                end
            end
            length(scalar_seen)==59715 && all(in(scalar_seen),keys(range_rows)) || error("Incomplete T01 original scalar map")
        end)
    # Match each original cone component function to a native defining equality and
    # the exact native QC roster already verified by G3NativeReadback.
    verdict = receipt["g3_readback"]
    qc = Dict(Tuple(x["native_coordinate_columns_zero_based"])=>Int(x["native_quadratic_row_zero_based"])
        for x in verdict["native_coordinate_ledger"])
    auxcols = Set(Iterators.flatten(keys(qc)))
    definitions = Dict{Any,Vector{Tuple{Int,Int}}}()
    for (key,row) in byrow
        key in scalar_seen && continue
        row["sense"]=="=" || error("T01 unowned native linear row is not a link")
        entries = Dict(Int(i)=>v for (i,v) in zip(row["columns_zero_based"],row["coefficients"]) if !iszero(v))
        auxiliary = only(c for c in keys(entries) if c in auxcols)
        normalization = pop!(entries,auxiliary)
        abs(normalization)==1 || error("T01 native link normalization differs")
        signature = G3Readback.key(Dict(i=>-v/normalization for (i,v) in entries),row["rhs"]/normalization)
        push!(get!(definitions,signature,Tuple{Int,Int}[]),(auxiliary,key))
    end
    used_qc, links = Set{Int}(),Set{Int}()
    cones_path = SeriesBPlusResultEvidence.atomic_evidence(joinpath(out,"t01_original_soc_keys.jsonl"),nothing;
        emit=(io,unused)->begin
            for (hour,cert) in sort!(collect(built.pm.ext[:paper_a_certificates]);by=first)
                for (i,ref) in enumerate(cert.cones)
                    obj = JuMP.constraint_object(ref)
                    obj.set isa NativeMOI.SecondOrderCone && length(obj.func)==3 || error("Wrong T01 SOC dimension")
                    candidates = [get(definitions,G3Readback.key(G3Readback.coefficients(c,bycol)...),Tuple{Int,Int}[]) for c in obj.func]
                    first_components = Set(first(x) for x in candidates[1])
                    matches = [triple for triple in keys(qc) if triple[1] in first_components &&
                        all(k->any(x->first(x)==triple[k],candidates[k]),2:3)]
                    triple = only(matches)
                    row = qc[triple]
                    row in used_qc && error("Duplicate T01 quadratic row key")
                    push!(used_qc,row)
                    linear = ntuple(k->last(only(x for x in candidates[k] if first(x)==triple[k])),3)
                    all(k->!(k in links),linear) || error("Repeated T01 link key")
                    union!(links,linear)
                    SeriesBPlusResultEvidence.jsonline(io,(;hour,edge=cert.edges[i],
                        original_constraint_index=JuMP.index(ref).value,native_cone_columns_zero_based=triple,
                        native_quadratic_row_zero_based=row,native_link_rows_zero_based=linear))
                end
            end
            length(qc)==length(used_qc)==1248 && length(links)==3744 || error("Incomplete T01 native cone/link partition")
        end)
    slacks = Set(Int(r["native_column_zero_based"]) for r in interval)
    isempty(intersect(slacks,auxcols)) && isempty(intersect(roster,union(slacks,auxcols))) &&
        union(roster,slacks,auxcols)==Set(0:52338) || error("T01 native column partition differs")
    return Dict("dimensions"=>attrs,"effective_settings"=>effective,"library_sha256"=>native_sha(only(libs)),
        "linear_keys_sha256"=>native_sha(rows_path),"soc_keys_sha256"=>native_sha(cones_path),
        "original_dual_certificate"=>nothing,"dual_certificate_status"=>"NO_RESULT_ORIGINAL_ADJOINT_NOT_ADOPTED")
end
