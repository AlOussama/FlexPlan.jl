module T02R1Transform

import JuMP, JSON
const MOI = JuMP.MOI
const VI = MOI.VariableIndex
const SA = MOI.ScalarAffineFunction{Float64}
const VA = MOI.VectorAffineFunction{Float64}
const Term = MOI.ScalarAffineTerm{Float64}
const VectorTerm = MOI.VectorAffineTerm{Float64}

original_bounds(v) = JuMP.is_fixed(v) ? (JuMP.fix_value(v),JuMP.fix_value(v)) :
    (JuMP.has_lower_bound(v) ? JuMP.lower_bound(v) : -Inf,
     JuMP.has_upper_bound(v) ? JuMP.upper_bound(v) : Inf)

function exposure_upper(expr,affine)
    total = Rational{BigInt}(JuMP.constant(expr))
    for (coefficient,v) in JuMP.linear_terms(expr)
        iszero(coefficient) && continue
        lo,hi = get(affine,JuMP.index(v),original_bounds(v))
        endpoint = coefficient>0 ? hi : lo
        isfinite(endpoint) || return nothing
        total += Rational{BigInt}(coefficient)*Rational{BigInt}(endpoint)
    end
    total>=0 || error("Negative exposure upper bound in the frozen lift")
    return total
end

function lift_bounds(built,affine=Dict{VI,Tuple{Float64,Float64}}())
    result = Dict{VI,Float64}()
    unproved = 0
    pm = built.pm
    for (hour,certificate) in pm.ext[:paper_a_certificates]
        certificate.kind=="LOCAL-LIFT" || error("Expected the frozen island LOCAL-LIFT")
        for block in certificate.blocks
            upper = [exposure_upper(p,affine) for p in pm.ext[:paper_a_online][hour].p_fl[block.indices]]
            k = 0
            for i in eachindex(upper), j in i+1:length(upper)
                k += 1
                if isnothing(upper[i]) || isnothing(upper[j])
                    unproved += 1
                    continue
                end
                bound2 = upper[i]*upper[j]/built.alpha^2
                bound = setprecision(BigFloat,256) do
                    setrounding(BigFloat,RoundUp) do
                        Float64(sqrt(BigFloat(bound2)),RoundUp)
                    end
                end
                isfinite(bound) && Rational{BigInt}(bound)^2>=bound2 || error("Nonconservative W cap")
                result[JuMP.index(block.w[k])] = bound
            end
            k==length(block.w) || error("W roster differs from the frozen island")
        end
    end
    return (; result,unproved)
end

function outward(q,direction)
    return setprecision(BigFloat,256) do
        setrounding(BigFloat,direction) do
            Float64(BigFloat(q),direction)
        end
    end
end

"""Prove missing bounds in one pass over original rows with explicit or previously proved partner bounds."""
function implied_affine_bounds(model; previously_proved=Dict{VI,Tuple{Float64,Float64}}())
    raw=JuMP.backend(model)
    proved=Dict(JuMP.index(v)=>original_bounds(v) for v in JuMP.all_variables(model))
    merge!(proved,previously_proved)
    implied=copy(previously_proved)
    for (F,S) in MOI.get(raw,MOI.ListOfConstraintTypesPresent())
        F==SA || continue
        for i in MOI.get(raw,MOI.ListOfConstraintIndices{F,S}())
            f=MOI.Utilities.canonical(MOI.get(raw,MOI.ConstraintFunction(),i))
            row=MOI.get(raw,MOI.ConstraintSet(),i)
            sides=row isa MOI.EqualTo ? ((1,row.value),(-1,-row.value)) :
                row isa MOI.LessThan ? ((1,row.upper),) :
                row isa MOI.GreaterThan ? ((-1,-row.lower),) :
                row isa MOI.Interval ? ((1,row.upper),(-1,-row.lower)) : ()
            for (sign,rhs) in sides
                isfinite(rhs) || continue
                candidates=[t for t in f.terms if !iszero(t.coefficient) &&
                    !isfinite(proved[t.variable][sign*t.coefficient>0 ? 2 : 1])]
                isempty(candidates) && continue
                contribution(t)=begin
                    a=sign*t.coefficient
                    x=proved[t.variable][a>0 ? 1 : 2]
                    iszero(a) ? zero(Rational{BigInt}) :
                        isfinite(x) ? Rational{BigInt}(a)*Rational{BigInt}(x) : nothing
                end
                parts=Dict(t.variable=>contribution(t) for t in f.terms)
                missing=count(isnothing,values(parts))
                missing<=1 || continue
                total=sum(x for x in values(parts) if !isnothing(x);init=zero(Rational{BigInt}))
                available=Rational{BigInt}(rhs)-Rational{BigInt}(sign*f.constant)-total
                for t in candidates
                    own=parts[t.variable]
                    missing==0 || isnothing(own) || continue
                    a=sign*t.coefficient
                    q=(available+(isnothing(own) ? 0 : own))/Rational{BigInt}(a)
                    cap=outward(q,a>0 ? RoundUp : RoundDown)
                    isfinite(cap) || continue
                    lo,hi=get(implied,t.variable,proved[t.variable])
                    implied[t.variable]=a>0 ? (lo,min(hi,cap)) : (max(lo,cap),hi)
                end
            end
        end
    end
    return implied
end

function coordinate_plan(model,implicit=Dict{VI,Float64}(); affine=Dict{VI,Tuple{Float64,Float64}}(),
                         excluded=Set{VI}())
    plan = Dict{VI,NamedTuple}()
    for v in JuMP.all_variables(model)
        index = JuMP.index(v)
        origlo,orighi = original_bounds(v)
        lo,hi = get(affine,index,(origlo,orighi))
        if haskey(implicit,index)
            lo,hi = max(lo,-implicit[index]),min(hi,implicit[index])
        end
        lo<=hi || error("Reversed bounds")
        fixed = isfinite(lo) && lo==hi
        bounded = isfinite(lo) && isfinite(hi)
        finite_magnitude = max(isfinite(lo) ? abs(lo) : 0.0,isfinite(hi) ? abs(hi) : 0.0)
        scale = fixed || iszero(finite_magnitude) ? 1.0 : finite_magnitude
        reason = fixed ? :fixed : !bounded ? :unproved_finite_box :
            index in excluded ? :redundant_or_cost_copy : :included
        plan[index] = (;origlo,orighi,lo,hi,scale,reason,implicit=haskey(implicit,index),
            affine=haskey(affine,index))
    end
    return plan
end

scale_coefficient(a,s) = begin
    b = a*s
    isfinite(b) && (!iszero(a) ? !iszero(b) : iszero(b)) ||
        error("Column scaling caused coefficient overflow or underflow")
    b
end
term(t,map,plan) = Term(scale_coefficient(t.coefficient,plan[t.variable].scale),map[t.variable])
substitute(f::SA,map,plan) = SA([term(t,map,plan) for t in f.terms],f.constant)
substitute(f::VA,map,plan) = VA([VectorTerm(t.output_index,term(t.scalar_term,map,plan)) for t in f.terms],copy(f.constants))
substitute(f::MOI.VectorOfVariables,map,plan) = VA(
    [VectorTerm(i,Term(plan[v].scale,map[v])) for (i,v) in enumerate(f.variables)],zeros(length(f.variables)))

scale_endpoint(x,s) = begin
    y = x/s
    (!isfinite(x) || (isfinite(y) && (iszero(x) || !iszero(y)))) || error("Scaled bound lost finite representation")
    y
end
scaled_set(s::MOI.EqualTo,d) = MOI.EqualTo(scale_endpoint(s.value,d))
scaled_set(s::MOI.LessThan,d) = MOI.LessThan(scale_endpoint(s.upper,d))
scaled_set(s::MOI.GreaterThan,d) = MOI.GreaterThan(scale_endpoint(s.lower,d))
scaled_set(s::MOI.Interval,d) = MOI.Interval(scale_endpoint(s.lower,d),scale_endpoint(s.upper,d))

"""Build only the solverless affine image. Vector output order and cone sets stay unchanged."""
function normalize_model(original,plan)
    raw = JuMP.backend(original)
    original_objective = MOI.get(raw,MOI.ObjectiveFunction{SA}())
    MOI.get(raw,MOI.ObjectiveSense())==MOI.MIN_SENSE || error("Expected the frozen minimization")
    model = JuMP.Model()
    norm = JuMP.backend(model)
    map = Dict(v=>MOI.add_variable(norm) for v in MOI.get(raw,MOI.ListOfVariableIndices()))
    rows = NamedTuple[]
    for (F,S) in MOI.get(raw,MOI.ListOfConstraintTypesPresent())
        for i in MOI.get(raw,MOI.ListOfConstraintIndices{F,S}())
            f = MOI.get(raw,MOI.ConstraintFunction(),i)
            s = MOI.get(raw,MOI.ConstraintSet(),i)
            g,t,multiplier = if f isa VI
                d = plan[f].scale
                (map[f],scaled_set(s,d),1/d)
            else
                (substitute(f,map,plan),s,1.0)
            end
            j = MOI.add_constraint(norm,g,t)
            push!(rows,(;original=i,normalized=j,multiplier))
        end
    end
    objective = substitute(original_objective,map,plan)
    MOI.set(norm,MOI.ObjectiveSense(),MOI.MIN_SENSE)
    MOI.set(norm,MOI.ObjectiveFunction{SA}(),objective)
    return (;model,map,rows,plan,objective,original_objective)
end

"""Append only linear epigraph rows; the proved unit box permits z=abs(xhat)<=1."""
function add_l1!(normalized,lambda; original_coordinates=false)
    lambda isa Real && isfinite(lambda) && lambda>0 || error("Expected a positive regularization weight")
    norm = JuMP.backend(normalized.model)
    selected = sort!([v for (v,p) in normalized.plan if p.reason==:included];by=v->v.value)
    n = length(selected)
    n>0 || error("No proved bounded regularization coordinates")
    weight = Float64(lambda/n)
    isfinite(weight) && weight>0 || error("L1 coefficient underflow/overflow")
    penalty = Term[]
    epigraph = Dict{VI,VI}()
    for v in selected
        p = normalized.plan[v]
        u = normalized.map[v]
        scale = original_coordinates ? p.scale : 1.0
        signed_weight = weight/scale
        isfinite(signed_weight) && signed_weight>0 || error("Unrepresentable signed L1 coefficient")
        if p.lo>=0
            push!(penalty,Term(signed_weight,u))
        elseif p.hi<=0
            push!(penalty,Term(-signed_weight,u))
        else
            z = MOI.add_variable(norm)
            epigraph[v] = z
            MOI.add_constraint(norm,z,MOI.LessThan(1.0))
            for sign in (-1.0,1.0)
                MOI.add_constraint(norm,SA([Term(scale,z),Term(sign,u)],0.0),MOI.GreaterThan(0.0))
            end
            push!(penalty,Term(weight,z))
        end
    end
    base = normalized.objective
    # Keep one coefficient per variable to detect rounding away the L1 contribution.
    coefficients = Dict(t.variable=>t.coefficient for t in base.terms)
    absorbed = 0
    for t in penalty
        old = get(coefficients,t.variable,0.0)
        combined = old+t.coefficient
        isfinite(combined) || error("Nonfinite regularized objective coefficient")
        absorbed += combined==old
        coefficients[t.variable] = combined
    end
    terms = [Term(coefficients[v],v) for v in sort!(collect(keys(coefficients));by=v->v.value)]
    MOI.set(norm,MOI.ObjectiveFunction{SA}(),SA(terms,base.constant))
    before=Dict(t.variable=>t.coefficient for t in base.terms)
    analytic_serialized_budget=sum(
        abs(Rational{BigInt}(coefficients[t.variable])-Rational{BigInt}(get(before,t.variable,0.0))) *
        (original_coordinates && haskey(normalized.plan,t.variable) ?
            Rational{BigInt}(normalized.plan[t.variable].scale) : 1)
        for t in penalty;init=zero(Rational{BigInt}))
    return (;selected,epigraph,n,weight,absorbed,lambda,
        serialized_budget_upper=outward(analytic_serialized_budget,RoundUp))
end

function write_result(io,normalized,l1;status,primal=nothing,duals=nothing,objective_divisor=1.0)
    isfinite(objective_divisor) && objective_divisor>0 || error("Invalid objective divisor")
    coordinates = if isnothing(primal)
        nothing
    else
        [(;original_index=v.value,normalized_index=u.value,normalized=primal[u],
            original=scale_coefficient(primal[u],normalized.plan[v].scale))
            for (v,u) in sort!(collect(normalized.map);by=x->first(x).value)]
    end
    original_duals = isnothing(duals) ? nothing : [
        (;original_index=row.original.value,original_type=string(typeof(row.original)),
            normalized_index=row.normalized.value,normalized_type=string(typeof(row.normalized)),
            normalized_multiplier=duals[row.normalized],
            backmapped_multiplier=(row.multiplier*objective_divisor).*duals[row.normalized])
        for row in normalized.rows if haskey(duals,row.normalized)]
    cost = if isnothing(primal)
        nothing
    else
        regularizer = sum(abs(primal[normalized.map[v]]) for v in l1.selected)/l1.n
        objective = MOI.Utilities.eval_variables(
            v->scale_coefficient(primal[normalized.map[v]],normalized.plan[v].scale),normalized.original_objective)
        lifted_sum=sum((haskey(l1.epigraph,v) ? primal[l1.epigraph[v]] :
            (normalized.plan[v].lo>=0 ? primal[normalized.map[v]] : -primal[normalized.map[v]]))
            for v in l1.selected)
        (;original=objective,regularizer,tight_penalty=l1.weight*l1.n*regularizer,
            actual_epigraph_penalty=l1.weight*lifted_sum,
            original_plus_exact_weighted_regularizer=objective+l1.lambda*regularizer,
            serialized_regularized=MOI.Utilities.eval_variables(v->primal[v],
                MOI.get(JuMP.backend(normalized.model),MOI.ObjectiveFunction{SA}())))
    end
    return JSON.print(io,(;status,coordinates,original_duals,cost,
        native_primal=isnothing(primal) ? nothing : Dict(string(v.value)=>x for (v,x) in primal),
        native_duals=isnothing(duals) ? nothing : [(;index=i.value,type=string(typeof(i)),value=x) for (i,x) in duals],
        dual_grade="BACKMAPPED_REGULARIZED multipliers; original stationarity not established"))
end

end
