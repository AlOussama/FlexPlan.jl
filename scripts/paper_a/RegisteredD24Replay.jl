module RegisteredD24Replay

using CSV, JuMP, LinearAlgebra
import PowerModels as PM
const MOI = JuMP.MOI

function read_point(path, model)
    expected = Dict(index(v).value=>v for v in all_variables(model))
    point = Dict{VariableRef,Float64}()
    for row in CSV.File(path;types=Dict(:variable_index=>Int,:value=>Float64))
        variable = get(expected,row.variable_index,nothing)
        variable !== nothing && !haskey(point,variable) && isfinite(row.value) ||
            error("Unexpected, duplicate or nonfinite primal coordinate")
        point[variable] = row.value
    end
    length(point)==length(expected) || error("Incomplete original-coordinate primal")
    return point
end

function spectral_replay(built, point)
    built.target in ("LOCAL","G0") || return NamedTuple[]
    evaluator(v) = point[v]
    results = NamedTuple[]
    for (t, affine) in sort!(collect(built.pm.ext[:paper_a_online]);by=first)
        regional = PM.ref(built.pm,t,:paper_a_regional)
        b = regional.B0 + Diagonal(value.(Ref(evaluator),affine.b_src))
        p = value.(Ref(evaluator),affine.p_fl)
        blocks = if built.target=="G0"
            [b-built.alpha*Diagonal(p)]
        else
            map(eachindex(p)) do bus
                block = copy(b)
                block[bus,bus] -= built.alpha*p[bus]
                block
            end
        end
        for (index,block) in enumerate(blocks)
            all(isfinite,block) && issymmetric(block) ||
                error("Invalid reconstructed original spectral block")
            eig = eigvals(Symmetric(block))
            scale = max(1.,abs(first(eig)),abs(last(eig)))
            push!(results,(;hour=t,block=index,eigmin=first(eig),scale,
                passes=first(eig)>=-1e-8*scale))
        end
    end
    return results
end

function scalar_residual(x, set)
    if set isa MOI.Integer || set isa MOI.ZeroOne
        return (MOI.Utilities.distance_to_set(x,set),1.0,:integrality,1e-6)
    end
    endpoints = if set isa MOI.EqualTo
        (set.value,)
    elseif set isa MOI.LessThan
        (set.upper,)
    elseif set isa MOI.GreaterThan
        (set.lower,)
    elseif set isa MOI.Interval
        (set.lower,set.upper)
    else
        error("Unsupported original scalar set")
    end
    distance = MOI.Utilities.distance_to_set(x,set)
    scale = if set isa MOI.Interval
        x < set.lower ? max(1.,abs(x),abs(set.lower)) :
            max(1.,abs(x),abs(set.upper))
    else
        max(1.,abs(x),abs(only(endpoints)))
    end
    return (distance,scale,:row,1e-7)
end

"""Replay all original JuMP rows; a separately reconstructed physical audit is still required."""
function audit(model, point)
    evaluator(v) = point[v]
    rows = NamedTuple[]
    for row in all_constraints(model;include_variable_in_set_constraints=true)
        object = constraint_object(row)
        set = object.set
        values = value.(Ref(evaluator),object.func isa AbstractArray ? object.func : [object.func])
        all(isfinite,values) || error("Nonfinite evaluated original row")
        raw,scale,kind,tolerance = if set isa MOI.PositiveSemidefiniteConeTriangle
            matrix = zeros(set.side_dimension,set.side_dimension)
            k = 0
            for j in axes(matrix,2), i in 1:j
                k += 1
                matrix[i,j] = matrix[j,i] = values[k]
            end
            spectrum = eigvals(Symmetric(matrix))
            (max(0.,-first(spectrum)),max(1.,abs(first(spectrum)),abs(last(spectrum))),:spectral,1e-8)
        elseif set isa MOI.SecondOrderCone
            (MOI.Utilities.distance_to_set(values,set),max(1.,norm(values,Inf)),:cone,1e-7)
        else
            scalar_residual(only(values),set)
        end
        isfinite(raw) || error("Nonfinite original-row residual")
        push!(rows,(;index=index(row).value,set=string(typeof(set)),kind,raw,scale,
            scaled=raw/scale,tolerance,passes=raw/scale<=tolerance))
    end
    objective = value(evaluator,objective_function(model))
    return (;rows,objective,passes=all(r->r.passes,rows))
end

end
