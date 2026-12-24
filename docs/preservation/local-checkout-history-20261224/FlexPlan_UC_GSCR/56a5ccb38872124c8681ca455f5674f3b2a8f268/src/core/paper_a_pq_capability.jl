import JuMP

export add_pq_capability_constraints!, load_pq_sidecar

struct Capability{N}
    asset_id::String
    terminal_id::String
    status::String
    activity_basis::String
    pmin_MW::Float64
    pmax_MW::Float64
    rating_p_MW::Float64
    rating_s_MVA::Float64
    polygon::NTuple{N,NTuple{3,Float64}}

    function Capability(record, registry_path)
        validate_record(record, read_registry(registry_path))
        polygon = Tuple(Tuple(Float64.(line)) for line in record["q_linear_halfspaces"])
        return new{length(polygon)}(record["asset_id"], record["terminal_id"], record["status"],
            record["activity_basis"], record["Pmin_mode_MW"], record["Pmax_mode_MW"],
            record["Pmax_block_MW"], record["Srated_block_MVA"], polygon)
    end
end
function load_pq_sidecar(path, expected_sha256, registry_path)
    bytes = read(path)
    valid_hash(expected_sha256) && bytes2hex(SHA.sha256(bytes)) == expected_sha256 ||
        throw(ArgumentError("Unverified P/Q sidecar identity"))
    bundle = JSON.parse(String(bytes))
    return [Capability(r, registry_path) for r in validate_bundle(bundle, read_registry(registry_path))]
end

"""
    add_pq_capability_constraints!(model, p, q, active, capability; S_base_MVA=1)

Add the registered linear P/Q region plus terminal apparent power. For variables
in MW/MVAr use S_base_MVA=1. For system pu variables use the system MVA base.
For a block device active is the existing homogeneous online count, with its
investment and commitment limits supplied by the caller. For a nonblock device
active is the physical on/off state. AC nodal balance and voltage, current and
controller feasibility are separate model components.
"""
function add_pq_capability_constraints!(model::JuMP.Model, p, q, active, capability::Capability; S_base_MVA=1.)
    base = S_base_MVA
    base isa Real && !(base isa Bool) && isfinite(base) && base > 0 ||
        throw(ArgumentError("Invalid system MVA base"))
    base = Float64(base)
    isfinite(base) && base > 0 || throw(ArgumentError("Invalid Float64 system MVA base"))
    r = capability
    for v in (p,q,active)
        if v isa Real
            !(v isa Bool) && isfinite(Float64(v)) || throw(ArgumentError("P/Q arguments must be finite Float64-safe real values"))
        elseif v isa Union{JuMP.VariableRef,JuMP.AffExpr}
            JuMP.check_belongs_to_model(v, model)
            if v isa JuMP.AffExpr
                isfinite(v.constant) && all(isfinite(c) for (c,_) in JuMP.linear_terms(v)) ||
                    throw(ArgumentError("P/Q expressions must have finite coefficients"))
            end
        else
            throw(ArgumentError("P/Q arguments must be numbers or JuMP scalar expressions"))
        end
    end
    if active isa Real
        active >= 0 && isinteger(active) || throw(ArgumentError("Invalid online count"))
        r.activity_basis != "device_online" || active <= 1 || throw(ArgumentError("Invalid device online state"))
        (r.status != "offline" || active == 0) && (r.status != "online" || active >= 1) ||
            throw(ArgumentError("Online count contradicts device status"))
    elseif active isa JuMP.VariableRef
        JuMP.is_integer(active) || JuMP.is_binary(active) ||
            throw(ArgumentError("Online state must be an integer or binary variable"))
    else
        throw(ArgumentError("Provide the online count as an integer variable or fixed count"))
    end
    pscale = r.rating_p_MW / base
    srated = r.rating_s_MVA / base
    lo, hi = r.pmin_MW / base, r.pmax_MW / base
    all(isfinite, (pscale,srated,lo,hi)) && pscale>0 && srated>0 ||
        throw(ArgumentError("System-basis conversion produced invalid P/Q ratings"))
    if active isa Real
        active=Float64(active)
        all(isfinite, (pscale*active,srated*active,lo*active,hi*active)) ||
            throw(ArgumentError("Online count overflows the physical envelope"))
    end
    p = p isa Real ? JuMP.AffExpr(Float64(p)) : p
    q = q isa Real ? JuMP.AffExpr(Float64(q)) : q
    online = if active isa Real
        nothing
    elseif r.status == "offline"
        JuMP.@constraint(model, active == 0)
    elseif r.activity_basis == "device_online"
        JuMP.@constraint(model, (r.status == "online" ? 1 : 0) <= active <= 1)
    else
        minimum_active = r.status == "online" ? 1 : 0
        JuMP.@constraint(model, active >= minimum_active)
    end
    envelope = (JuMP.@constraint(model, p >= lo * active),
                JuMP.@constraint(model, p <= hi * active))
    polygon = [JuMP.@constraint(model, a*p + b*q <= c*pscale*active)
               for (a,b,c) in r.polygon]
    apparent = JuMP.@constraint(model, [srated*active,p,q] in JuMP.SecondOrderCone())
    return (;online, envelope, polygon, apparent)
end
