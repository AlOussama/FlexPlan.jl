module SeriesBPlusResultEvidence

import JSON
import JuMP
import Mosek
import MosekTools
import Gurobi
import CSV
using SHA

const MOI = JuMP.MOI

function optional(f)
    try
        value = f()
        if value isa Real && !isfinite(value)
            return (;value=nothing,reason=isnan(value) ? "NAN" : value>0 ? "POSITIVE_INFINITY" : "NEGATIVE_INFINITY")
        end
        return (;value,reason=nothing)
    catch e
        # Gurobi.jl 1.9.3 surfaces native DATA_NOT_AVAILABLE as an ErrorException.
        if e isa ErrorException && startswith(e.msg,"Gurobi Error 10005:")
            return (;value=nothing,reason="GUROBI_DATA_NOT_AVAILABLE")
        end
        e isa Union{MOI.UnsupportedAttribute,MOI.GetAttributeNotAllowed,MOI.ResultIndexBoundsError} || rethrow()
        return (;value=nothing,reason=string(nameof(typeof(e))))
    end
end

function native_relative_gap(backend,integer,solver_measure)
    if backend isa Gurobi.Optimizer && !integer
        return (;value=nothing,reason="MIP_GAP_NOT_APPLICABLE")
    end
    return solver_measure(() -> MOI.get(backend,MOI.RelativeGap()))
end

serializable(x::AbstractMatrix) = [serializable(collect(row)) for row in eachrow(x)]
serializable(x::AbstractVector) = serializable.(x)
serializable(x::AbstractFloat) = isfinite(x) ? x : string(x)
serializable(x) = x
jsonline(io,x) = println(io,JSON.json(x))

function native_constraint_results(io,backend,result,dual_status)
    written = 0
    missing = Dict{String,Int}()
    for (F,S) in MOI.get(backend,MOI.ListOfConstraintTypesPresent())
        family = string(F,"-in-",S)
        for index in MOI.get(backend,MOI.ListOfConstraintIndices{F,S}())
            dual = optional(() -> MOI.get(backend,MOI.ConstraintDual(result),index))
            coordinate = (;result,family,native_moi_index=index.value,dual_status=string(dual_status))
            if dual.reason !== nothing
                missing[dual.reason] = get(missing,dual.reason,0)+1
                jsonline(io,(;coordinate...,value=nothing,availability=dual.reason))
                continue
            end
            encoding = S <: MOI.PositiveSemidefiniteConeTriangle ? "MOI_TRIANGLE_COLUMN_MAJOR" :
                S <: MOI.PositiveSemidefiniteConeSquare ? "MOI_SQUARE_COLUMN_MAJOR" : "MOI_NATIVE_ORDER"
            jsonline(io,(;coordinate...,encoding,availability="AVAILABLE",
                dimension=dual.value isa Number ? 1 : length(dual.value),value=serializable(dual.value),
                original_constraint_id=nothing, original_map_status="UNVERIFIED_NATIVE_ONLY"))
            written += 1
        end
    end
    return (;written,missing)
end

function mosek_task_row(backend,idx,expected,set)
    expected isa MOI.ScalarAffineFunction{Float64} || return nothing
    bounds = if set isa MOI.EqualTo
        (set.value-expected.constant,set.value-expected.constant)
    elseif set isa MOI.LessThan
        (-Inf,set.upper-expected.constant)
    elseif set isa MOI.GreaterThan
        (set.lower-expected.constant,Inf)
    elseif set isa MOI.Interval
        (set.lower-expected.constant,set.upper-expected.constant)
    else
        return nothing
    end
    task=MOI.get(backend,MOI.RawSolver())
    row=MosekTools.row(backend,idx)
    kind,lo,hi=Mosek.getconbound(task,row)
    actual_bounds=(kind in (Mosek.MSK_BK_LO,Mosek.MSK_BK_RA,Mosek.MSK_BK_FX) ? lo : -Inf,
        kind in (Mosek.MSK_BK_UP,Mosek.MSK_BK_RA,Mosek.MSK_BK_FX) ? hi : Inf)
    actual_bounds==bounds || return nothing
    _,columns,coefficients=Mosek.getarow(task,row)
    original=Dict(Int(MosekTools.column(backend,term.variable).value)=>term.coefficient
        for term in MOI.Utilities.canonical(expected).terms if !iszero(term.coefficient))
    native=Dict(Int(column)=>coefficient for (column,coefficient) in zip(columns,coefficients) if !iszero(coefficient))
    return original==native ? (;idx,task_row=Int(row),method="EXACT_MOSEK_TASK_ROW") : nothing
end

function direct_native_coordinate(model,backend,ref,original)
    idx = try
        JuMP.optimizer_index(ref)
    catch e
        e isa Union{MOI.UnsupportedAttribute,MOI.GetAttributeNotAllowed} ||
            occursin("bridged",lowercase(sprint(showerror,e))) || rethrow()
        return nothing
    end
    idx === nothing && return nothing
    coordinate = i -> JuMP.optimizer_index(JuMP.VariableRef(model,i))
    expected = MOI.Utilities.map_indices(coordinate,JuMP.moi_function(original.func))
    if backend isa MosekTools.Optimizer && idx isa MOI.ConstraintIndex{MOI.ScalarAffineFunction{Float64}}
        return mosek_task_row(backend,idx,expected,original.set)
    end
    function_value=optional(() -> MOI.get(backend,MOI.ConstraintFunction(),idx))
    set_value=optional(() -> MOI.get(backend,MOI.ConstraintSet(),idx))
    function_value.reason===nothing && set_value.reason===nothing || return nothing
    raw_function=function_value.value
    raw_set=set_value.value
    typeof(expected)==typeof(raw_function) && raw_set==original.set || return nothing
    same = if expected isa Union{MOI.VariableIndex,MOI.VectorOfVariables}
        expected == raw_function
    else
        isapprox(MOI.Utilities.canonical(expected),MOI.Utilities.canonical(raw_function);atol=0.0,rtol=0.0)
    end
    return same ? (;idx,task_row=nothing,method="EXACT_DIRECT_FUNCTION_AND_SET") : nothing
end

function original_constraint_results(io,model,backend,result;primal_status,dual_status,integer,objective_divisor,labels)
    written = 0
    directly_mapped = 0
    row_scales = get(model.ext,:paper_a_original_row_scales,Dict())
    qcrm_rows = get(model.ext,:paper_a_original_qcrm_rows,Dict())
    for ref in JuMP.all_constraints(model;include_variable_in_set_constraints=true)
        if haskey(qcrm_rows,ref)
            source = qcrm_rows[ref]
            activity = primal_status==MOI.NO_SOLUTION ? nothing : JuMP.value(source.func;result)
            lower = source.sense=="GE"
            slack = activity===nothing ? nothing : lower ? activity-source.rhs : source.rhs-activity
            acc = JuMP.optimizer_index(ref).value
            jsonline(io,(;result,jump_constraint_index=source.row,
                original_set=string(lower ? MOI.GreaterThan{Float64} : MOI.LessThan{Float64}),
                original_function=string(MOI.ScalarQuadraticFunction{Float64}),
                name="",original_label=(;family=source.kind),
                sense=source.sense,rhs=source.rhs,signed_slack=serializable(slack),
                original_activity=serializable(activity),row_units="ORIGINAL_MODEL_COORDINATE",
                native_moi_index=acc,native_task_row=nothing,mapping="EXACT_QCRM_RSOC",
                native_dual=nothing,dual_availability="NATIVE_CONE_DUAL_ONLY",
                dual_original_objective_scale=nothing))
            written += 1
            continue
        end
        obj = JuMP.constraint_object(ref)
        row_scale = get(row_scales,ref,1.)
        if row_scale!=1.
            obj.set isa Union{MOI.LessThan,MOI.GreaterThan} ||
                error("Original coordinate backmap requires a scaled inequality")
        end
        original_set = string(typeof(obj.set))
        value = primal_status==MOI.NO_SOLUTION ? nothing : JuMP.value.(obj.func;result)
        if value!==nothing && row_scale!=1.
            value /= row_scale
        end
        coordinate = integer || dual_status==MOI.NO_SOLUTION ? nothing : direct_native_coordinate(model,backend,ref,obj)
        dual = if coordinate===nothing
            reason = integer ? "MIXED_INTEGER_NO_GLOBAL_MULTIPLIERS" :
                dual_status==MOI.NO_SOLUTION ? "NO_DUAL_RESULT" : "NO_VERIFIED_DIRECT_MAPPING"
            (;value=nothing,reason)
        else
            directly_mapped += 1
            optional(() -> MOI.get(backend,MOI.ConstraintDual(result),coordinate.idx))
        end
        sense = if obj.set isa MOI.LessThan
            rhs = obj.set.upper / row_scale
            (;sense="LE",rhs,slack=value===nothing ? nothing : rhs-value)
        elseif obj.set isa MOI.GreaterThan
            rhs = obj.set.lower / row_scale
            (;sense="GE",rhs,slack=value===nothing ? nothing : value-rhs)
        elseif obj.set isa MOI.EqualTo
            (;sense="EQ",rhs=obj.set.value,slack=value===nothing ? nothing : value-obj.set.value)
        elseif obj.set isa MOI.Interval
            lower=obj.set.lower
            upper=obj.set.upper
            (;sense="RANGE",rhs=(;lower,upper),slack=value===nothing ? nothing : min(value-lower,upper-value))
        else
            (;sense=original_set,rhs=nothing,slack=nothing)
        end
        jsonline(io,(;result,jump_constraint_index=JuMP.index(ref).value,original_set,
            original_function=string(typeof(JuMP.moi_function(obj.func))),name=JuMP.name(ref),
            original_label=get(labels,ref,nothing),
            sense=sense.sense,rhs=serializable(sense.rhs),signed_slack=serializable(sense.slack),
            original_activity=serializable(value),row_units="ORIGINAL_MODEL_COORDINATE",
            native_row_scale=row_scale,
            native_moi_index=coordinate===nothing ? nothing : coordinate.idx.value,
            native_task_row=coordinate===nothing ? nothing : coordinate.task_row,
            mapping=coordinate===nothing ? nothing : coordinate.method,
            native_dual=serializable(dual.value),dual_availability=dual.reason,
            dual_original_objective_scale=dual.value===nothing || dual_status!=MOI.FEASIBLE_POINT ? nothing :
                serializable((objective_divisor * row_scale) .* dual.value)))
        written += 1
    end
    return (;written,directly_mapped)
end

function open_result_stream(f,path,compressed)
    open(path,"w") do raw
        compressed || return f(raw)
        io = CSV.CodecZlib.GzipCompressorStream(raw)
        try
            write(io) # Emit a complete gzip member even for an empty result.
            return f(io)
        finally
            close(io)
        end
    end
end

function gzip_result_identity(path)
    digest = SHA.SHA2_256_CTX()
    bytes = rows = 0
    open(path) do raw
        io = CSV.CodecZlib.GzipDecompressorStream(raw)
        buffer = Vector{UInt8}(undef,1<<20)
        try
            while !eof(io)
                n = readbytes!(io,buffer)
                block = @view buffer[1:n]
                SHA.update!(digest,block)
                rows += count(==(0x0a),block)
                bytes += n
            end
        finally
            close(io)
        end
    end
    return (;file=basename(path),encoding="jsonl+gzip",stored_sha256=open(x->bytes2hex(sha256(x)),path),
        decoded_sha256=bytes2hex(SHA.digest!(digest)),decoded_bytes=bytes,rows)
end

function capture!(directory,model;integer,attempt_id,route,objective_divisor,identity,labels=Dict(),
                  jsonl_encoding="jsonl")
    jsonl_encoding in ("jsonl","jsonl+gzip") || error("Unknown B+ result stream encoding")
    compressed = jsonl_encoding=="jsonl+gzip"
    backend = JuMP.unsafe_backend(model)
    model_id = (;attempt_id,route,integer,objective_divisor,identity)
    termination=JuMP.termination_status(model)
    solver_measure(f) = termination==MOI.OPTIMIZE_NOT_CALLED ?
        (;value=nothing,reason="OPTIMIZE_NOT_CALLED") : optional(f)
    summary = Dict{String,Any}(
        "schema"=>"paper_a.series_bplus.result.v1","model"=>model_id,
        "termination_status"=>string(termination),
        "raw_status"=>solver_measure(() -> MOI.get(backend,MOI.RawStatusString())),
        "native_solve_wall_s"=>solver_measure(() -> MOI.get(backend,MOI.SolveTimeSec())),
        "native_barrier_iterations"=>solver_measure(() -> MOI.get(backend,MOI.BarrierIterations())),
        "native_simplex_iterations"=>solver_measure(() -> MOI.get(backend,MOI.SimplexIterations())),
        "native_node_count"=>integer ? solver_measure(() -> MOI.get(backend,MOI.NodeCount())) :
            (;value=nothing,reason="CONTINUOUS_ROUTE"),
        "native_objective_bound"=>solver_measure(() -> MOI.get(backend,MOI.ObjectiveBound())),
        "native_relative_gap"=>native_relative_gap(backend,integer,solver_measure),
        "native_result_count"=>JuMP.result_count(model),"results"=>Any[],
        "dual_scope"=>"AS_RETURNED_BY_NATIVE_MOI_SOLVED_OBJECTIVE_SCALE",
        "no_result_dual_reason"=>integer ? "MIXED_INTEGER_NO_GLOBAL_MULTIPLIERS" : "NO_DUAL_RESULT")
    suffix = compressed ? ".jsonl.gz" : ".jsonl"
    dual_path = joinpath(directory,"native_constraint_dual"*suffix)
    primal_path = joinpath(directory,"jump_variable_primal"*suffix)
    original_path = joinpath(directory,"original_constraint_result"*suffix)
    path = joinpath(directory,"result_availability.json")
    any(ispath,(dual_path,primal_path,original_path,path)) && error("result evidence already exists")
    open_result_stream(dual_path,compressed) do dual_io
        open_result_stream(primal_path,compressed) do primal_io
            open_result_stream(original_path,compressed) do original_io
            for result in 1:summary["native_result_count"]
                primal = JuMP.primal_status(model;result)
                dual = JuMP.dual_status(model;result)
                if primal != MOI.NO_SOLUTION
                    for v in JuMP.all_variables(model)
                        jsonline(primal_io,(;result,jump_index=JuMP.index(v).value,
                            value=serializable(JuMP.value(v;result))))
                    end
                    flush(primal_io)
                end
                raw_duals = if !integer && dual != MOI.NO_SOLUTION
                    rows = native_constraint_results(dual_io,backend,result,dual)
                    flush(dual_io)
                    rows
                else
                    reason = integer ? "MIXED_INTEGER_NO_GLOBAL_MULTIPLIERS" : "NO_DUAL_RESULT"
                    (;written=0,missing=Dict(reason=>1))
                end
                native_dual_objective = integer || dual==MOI.NO_SOLUTION ? nothing :
                    optional(() -> MOI.get(backend,MOI.DualObjectiveValue(result)))
                original_rows = original_constraint_results(original_io,model,backend,result;
                    primal_status=primal,dual_status=dual,integer,objective_divisor,labels)
                flush(original_io)
                push!(summary["results"],(;result,primal_status=string(primal),dual_status=string(dual),
                    native_primal_objective=primal==MOI.NO_SOLUTION ? nothing :
                        optional(() -> MOI.get(backend,MOI.ObjectiveValue(result))),
                    native_dual_objective,raw_duals,original_rows))
            end
            end
        end
    end
    if compressed
        streams = ("native_constraint_dual"=>dual_path,"jump_variable_primal"=>primal_path,
            "original_constraint_result"=>original_path)
        summary["result_streams"] = Dict(name=>gzip_result_identity(file) for (name,file) in streams)
    else
        for data_path in (dual_path,primal_path,original_path)
            summary[basename(data_path)*"_sha256"] = open(io -> bytes2hex(sha256(io)),data_path)
        end
    end
    open(path,"w") do io
        jsonline(io,summary)
    end
    return path
end

end
