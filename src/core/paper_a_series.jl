# The historical input profile does not select a strength operator or route.
_paper_a_series(data) = get(data, "_paper_a_series_v1", false) === true

struct SeriesIslandAnchor
    components::Vector{Vector{String}}
    delta::Vector{Float64}
    inverse_caps::Vector{Float64}
    case_sha256::String
    sha256::String
    function SeriesIslandAnchor(components, delta, inverse_caps, case_sha256, sha256)
        order = [String.(c) for c in components]
        all(!isempty, order) && allunique(vcat(order...)) &&
            length(order) == length(delta) == length(inverse_caps) > 0 &&
            all(x -> x isa Real && !(x isa Bool) && isfinite(Float64(x)) && Float64(x)>0,
                vcat(delta, inverse_caps)) && _paper_a_sha256_string(sha256) &&
            _paper_a_sha256_string(case_sha256) ||
            throw(ArgumentError("invalid SERIES_ANCHOR component, threshold or certificate identity"))
        new(order, Float64.(delta), Float64.(inverse_caps), String(case_sha256), String(sha256))
    end
end

struct SeriesVectorGSCR <: AbstractPaperAFormulation
    integer::Bool
end
struct SeriesColumnGSCR <: AbstractPaperAFormulation end

function _paper_a_validate_series_policy(data,f)
    anchor = get(data,"_paper_a_series_anchor",nothing)
    if _paper_a_series(data)
        week_dcp_c = _paper_a_registered_wk08_dcp_c(data)
        _paper_a_registered_d24(data) || week_dcp_c ||
            throw(ArgumentError("SERIES_V1 requires registered D24 or WK08 DCP-C"))
        week_dcp_c && !(f isa Union{GershgorinGSCR,ExactPSDGSCR,LocalRankOneGSCR{ExactPSDGSCR},SeriesVectorGSCR}) &&
            throw(ArgumentError("Unregistered WK08 DCP-C series route"))
        if anchor !== nothing
            anchor isa SeriesIslandAnchor && f isa Union{LocalRankOneGSCR,SeriesColumnGSCR} ||
                throw(ArgumentError("SERIES_ANCHOR is restricted to the selected LOCAL comparison"))
        elseif f isa SeriesColumnGSCR
            throw(ArgumentError("L-COL needs the bound SERIES_ANCHOR policy"))
        end
    elseif anchor !== nothing || f isa Union{SeriesVectorGSCR,SeriesColumnGSCR,FixedLocalScalingGSCR,IslandLocalLiftGSCR}
        throw(ArgumentError("series route requires SERIES_V1"))
    end
end

function _paper_a_anchor!(pm,nw,d)
    anchor = get(pm.data,"_paper_a_series_anchor",nothing)
    anchor === nothing && return nothing
    ref = _PM.ref(pm,nw,:paper_a_regional)
    ref.islands == anchor.components || throw(ArgumentError("SERIES_ANCHOR island identity/order mismatch"))
    receipts = get!(pm.ext,:paper_a_series_anchor_rows,Dict{Int,Any}())
    haskey(receipts,nw) && throw(ArgumentError("SERIES_ANCHOR rows already attached"))
    region_index = Dict(r=>i for (i,r) in enumerate(ref.regions))
    idx = [[region_index[ref.bus_to_region[b]] for b in component] for component in ref.islands]
    rows = [JuMP.@constraint(pm.model,sum(d[i] for i in idx[k]) >= anchor.delta[k]) for k in eachindex(idx)]
    receipts[nw] = (;indices=idx, rows, sha256=anchor.sha256)
    return receipts[nw]
end

function _series_source_count_bounds(pm,nw)
    ref = _PM.ref(pm,nw)
    active = _PM.var(pm,nw,:na_block)
    result = Dict{JuMP.VariableRef,Int}()
    for (key,c) in ref[:paper_a_coefficients]
        iszero(c.strength) && continue
        dev = _PM.ref(pm,nw,key...)
        count = _paper_a_strength_count(pm,nw,key,active[key])
        # Original active/credited count rows imply count <= a_conn * installed <= nmax.
        isfinite(dev["nmax"]) && isinteger(dev["nmax"]) && dev["nmax"]>=0 &&
            0<=dev["a_conn"]<=1 && JuMP.is_integer(count) ||
            throw(ArgumentError("unqualified original credited source count bound"))
        result[count] = Int(dev["nmax"])
    end
    return result
end

function _series_binary_product!(model,bit,rho)
    z = JuMP.@variable(model, lower_bound=0.0)
    JuMP.@constraint(model,z<=bit)
    JuMP.@constraint(model,z<=rho)
    JuMP.@constraint(model,z>=rho+bit-1)
    return z
end

function _series_count_product!(model,count,max_count,rho)
    max_count==0 && return JuMP.AffExpr(0.0)
    weights = [2^j for j in 0:(ndigits(max_count;base=2)-1)]
    # Keep the explicit [0,1] bounds as well as native integrality in the export.
    bits = JuMP.@variable(model,[eachindex(weights)],binary=true,lower_bound=0.0,upper_bound=1.0)
    expansion = sum(weights[j]*bits[j] for j in eachindex(weights))
    JuMP.@constraint(model,count==expansion)
    JuMP.@constraint(model,expansion<=max_count)
    return sum(weights[j]*_series_binary_product!(model,bits[j],rho) for j in eachindex(weights))
end

function _series_vector_product!(model,d,rho,bounds,integer)
    isfinite(d.constant) && d.constant>=0 &&
        all(isfinite(c) && c>=0 && haskey(bounds,v) for (v,c) in d.terms) ||
        throw(ArgumentError("unqualified SERIES source affine expression"))
    if integer
        return d.constant*rho + sum(c*_series_count_product!(model,v,bounds[v],rho)
            for (v,c) in d.terms;init=JuMP.AffExpr(0.0))
    end
    # Round this finite outer envelope upward rather than cut an original source state.
    exact_upper = Rational{BigInt}(d.constant) +
        sum(Rational{BigInt}(c)*bounds[v] for (v,c) in d.terms;init=big(0)//big(1))
    upper = Float64(exact_upper,RoundUp)
    isfinite(upper) || throw(ArgumentError("source envelope overflow"))
    z = JuMP.@variable(model,lower_bound=0.0)
    JuMP.@constraint(model,z<=d)
    JuMP.@constraint(model,z<=upper*rho)
    JuMP.@constraint(model,z>=d-upper*(1-rho))
    return z
end

function _paper_a_formulation!(pm,nw,f::SeriesVectorGSCR)
    _paper_a_validate_series_policy(pm.data,f)
    model = pm.model
    x = _paper_a_online_expressions!(pm,nw)
    L = _PM.ref(pm,nw,:paper_a_regional).B0
    alpha = _uc_gscr_g_min(pm,nw)
    isfinite(alpha) && alpha>0 || throw(ArgumentError("SERIES M0 requires positive alpha"))
    bounds = _series_source_count_bounds(pm,nw)
    n = length(x.b_src)
    rho = JuMP.@variable(model,[1:n],lower_bound=0.0,upper_bound=1.0)
    prod = [_series_vector_product!(model,x.b_src[i],rho[i],bounds,f.integer) for i in 1:n]
    rows = [JuMP.@constraint(model,sum(L[i,j]*rho[j] for j in 1:n) + prod[i] == alpha*x.p_fl[i]) for i in 1:n]
    c = (;kind="M0-ALL", route=f.integer ? "EXACT_COUNT_BITS" : "MCCORMICK_OUTER", rho, rows)
    get!(pm.ext,:paper_a_certificates,Dict{Int,Any}())[nw] = c
    return c
end

function _paper_a_formulation!(pm,nw,f::SeriesColumnGSCR)
    _paper_a_validate_series_policy(pm.data,f)
    model = pm.model
    x = _paper_a_online_expressions!(pm,nw)
    policy = pm.data["_paper_a_series_anchor"]
    anchor = _paper_a_anchor!(pm,nw,x.b_src)
    alpha = _uc_gscr_g_min(pm,nw)
    isfinite(alpha) && alpha>0 || throw(ArgumentError("SERIES L-COL requires positive alpha"))
    equations = JuMP.ConstraintRef[]
    tests = JuMP.ConstraintRef[]
    for (k,buses) in enumerate(anchor.indices)
        # Uniform inverse cap is qualified on the same movable-source island domain.
        z = JuMP.@variable(model,[buses,buses],lower_bound=0.0,upper_bound=policy.inverse_caps[k])
        for i in buses, j in buses
            push!(equations,JuMP.@constraint(model,sum(x.B[i,l]*z[l,j] for l in buses)==(i==j ? 1.0 : 0.0)))
        end
        for j in buses
            push!(tests,JuMP.@constraint(model,alpha*x.p_fl[j]*z[j,j]<=1.0))
        end
    end
    c = (;kind="L-COL", equations, tests)
    get!(pm.ext,:paper_a_certificates,Dict{Int,Any}())[nw] = c
    return c
end
