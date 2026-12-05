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

function physical_diagonals(built, hour, regional, point)
    pm = built.pm
    base = pm.data["baseMVA"]
    isempty(PM.ref(pm,hour,:paper_a_regional).eliminated) && all(iszero,regional.b_fix) ||
        error("This reconstruction requires the qualified D24 passive source plane")
    b = zeros(length(regional.regions))
    p = zeros(length(regional.regions))
    region_index = Dict(label=>i for (i,label) in enumerate(regional.regions))
    online = PM.var(pm,hour,:na_block)
    credited = get(PM.var(pm,hour),:paper_a_strength_blocks,Dict())
    for (table,id) in keys(PM.ref(pm,hour,:paper_a_coefficients))
        dev = PM.ref(pm,hour,table,id)
        key = (table,id)
        i = region_index[dev["region_id"]]
        class = dev["source_class"]
        if class=="GFL"
            p[i] += dev["mu_fl"] * dev["p_block_max_MW"] / base * point[online[key]]
        elseif class in ("SYN","GFM")
            dev["fixed_strength_already_in_network"] &&
                error("Unexpected fixed-in-network source on D24 plane")
            device_base = dev["S_block_MVA"]
            factor = device_base / get(dev,"native_source_MVA",device_base)
            if haskey(dev,"native_source_kv_referred")
                factor *= (dev["native_source_kv_referred"]/dev["source_bus_base_kv"])^2
            end
            x = dev["x_src"] * factor
            r = class=="GFM" ? dev["r_src"] * factor : 0.0
            stamp = (device_base/base) * x / (x*x+r*r)
            b[i] += dev["mu_str"] * stamp * point[get(credited,key,online[key])]
        end
    end
    for entry in built.expansion.projects
        input = entry.project
        i = region_index[regional.bus_to_region[input.bus]]
        p[i] += input.availability[hour] / base * point[entry.installed]
    end
    return b,p
end

function spectral_replay(built, point;passive_operator=nothing)
    built.target in ("LOCAL","G0") || return NamedTuple[]
    evaluator(v) = point[v]
    results = NamedTuple[]
    for (t, affine) in sort!(collect(built.pm.ext[:paper_a_online]);by=first)
        regional = PM.ref(built.pm,t,:paper_a_regional)
        diagonal,p = physical_diagonals(built,t,regional,point)
        B0 = passive_operator===nothing ? regional.B0 : passive_operator(t)
        b = B0 + Diagonal(diagonal)
        b_error = maximum(abs.(diagonal .- value.(Ref(evaluator),affine.b_src)))
        p_error = maximum(abs.(p .- value.(Ref(evaluator),affine.p_fl)))
        diagonal_scale = max(1.,maximum(abs,diagonal),maximum(abs,p))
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
            push!(results,(;hour=t,block=index,eigmin=first(eig),scale,b_error,p_error,
                passes=first(eig)>=-1e-8*scale && max(b_error,p_error)<=1e-8*diagonal_scale))
        end
    end
    return results
end

"""Evaluate the original bounded-vector target, independent of stored product auxiliaries."""
function series_vector_replay(built, point, raw, series_incidence)
    built.target=="M0-ALL" || error("expected the M0-ALL target")
    results=NamedTuple[]
    for t in sort!(collect(PM.nw_ids(built.pm)))
        regional=PM.ref(built.pm,t,:paper_a_regional)
        d,p=physical_diagonals(built,t,regional,point)
        B0=series_incidence(raw,t)
        regions=Dict(r=>i for (i,r) in enumerate(regional.regions))
        for (k,buses) in enumerate(regional.islands)
            indices=[regions[regional.bus_to_region[b]] for b in buses]
            source=d[indices]
            rhs=built.alpha .* p[indices]
            if all(iszero,rhs)
                push!(results,(;hour=t,island=k,status="ZERO_EXPOSURE",rho_min=0.0,rho_max=0.0,
                    residual_inf=0.0,rhs_scale=1.0,source_sum=sum(source)))
                continue
            end
            if any(<(0),source) || any(<(0),rhs) || all(iszero,source)
                push!(results,(;hour=t,island=k,
                    status=all(iszero,source) ? "EXPOSED_SOURCE_FREE" : "INVALID_ORIGINAL_DIAGONAL",
                    rho_min=missing,rho_max=missing,residual_inf=missing,rhs_scale=max(1.,norm(rhs,Inf)),
                    source_sum=sum(source)))
                continue
            end
            B=B0[indices,indices]+Diagonal(source)
            factor=cholesky(Symmetric(B);check=false)
            if !issuccess(factor)
                push!(results,(;hour=t,island=k,status="SPD_NUMERICAL_UNRESOLVED",
                    rho_min=missing,rho_max=missing,residual_inf=missing,rhs_scale=max(1.,norm(rhs,Inf)),
                    source_sum=sum(source)))
                continue
            end
            rho=factor\rhs
            push!(results,(;hour=t,island=k,status="BOUNDED_VECTOR_DIAGNOSTIC",
                rho_min=minimum(rho),rho_max=maximum(rho),residual_inf=norm(B*rho-rhs,Inf),
                rhs_scale=max(1.,norm(rhs,Inf)),source_sum=sum(source)))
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
