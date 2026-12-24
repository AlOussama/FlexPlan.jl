include("T02R1A.jl")
using LinearAlgebra: cholesky, issuccess

const R1B_DUAL_TERMINAL_SHA = "86d714217c387f1b4d2b51d15fcd95da9c93794617c76df0bc21c7cbfb42afc1"
const R1B_PRIOR_DELTA_SHA = "57dec1a109b9f2e58ed1958bde36685fd87ab604f74478f2d9bc95e780d40dcb"
const R1B_Q = Rational{BigInt}

r1b_rows(raw) = [i for (F,S) in R1.MOI.get(raw,R1.MOI.ListOfConstraintTypesPresent())
    for i in R1.MOI.get(raw,R1.MOI.ListOfConstraintIndices{F,S}())]
r1b_signature(f::R1.VI) = f
r1b_signature(f::R1.SA) = (f.constant,[(t.variable,t.coefficient) for t in f.terms])
r1b_signature(f::R1.VA) = (copy(f.constants),
    [(t.output_index,t.scalar_term.variable,t.scalar_term.coefficient) for t in f.terms])

function r1b_build!(built,plan)
    model=built.pm.model
    raw=JuMP.backend(model)
    vars=R1.MOI.get(raw,R1.MOI.ListOfVariableIndices())
    rows=r1b_rows(raw)
    length(vars)==52291 && length(rows)==104369 || error("Wrong original T02 roster")
    set(i)=R1.MOI.get(raw,R1.MOI.ConstraintSet(),i)
    func(i)=R1.MOI.get(raw,R1.MOI.ConstraintFunction(),i)
    snapshots=[(set(i),r1b_signature(func(i))) for i in rows]
    original=R1.MOI.get(raw,R1.MOI.ObjectiveFunction{R1.SA}())
    image=(;model,plan,objective=original,map=Dict(v=>v for v in vars))
    l1=R1.add_l1!(image,R1_EPSILON*R1_REF;original_coordinates=true)
    all(snapshots[k]==(set(i),r1b_signature(func(i))) for (k,i) in enumerate(rows)) ||
        error("Original T02 constraint changed")
    R1.MOI.get(raw,R1.MOI.ListOfVariableIndices())[1:length(vars)]==vars ||
        error("Original T02 coordinate changed")
    newrows=setdiff(r1b_rows(raw),rows)
    newvars=Set(values(l1.epigraph))
    length(newrows)==3*length(newvars) || error("Unexpected epigraph row roster")
    all(i->func(i) in newvars || (func(i) isa R1.SA &&
        count(t->t.variable in newvars,func(i).terms)==1),newrows) ||
        error("An added epigraph row constrains only original variables")
    expected=Set((z,plan[v].scale,v,sign) for (v,z) in l1.epigraph for sign in (-1.0,1.0))
    actual=Set{Tuple{R1.VI,Float64,R1.VI,Float64}}()
    for i in newrows
        f=func(i)
        if f isa R1.VI
            set(i)==R1.MOI.LessThan(1.0) || error("Unexpected epigraph bound")
            continue
        end
        set(i)==R1.MOI.GreaterThan(0.0) && length(f.terms)==2 && iszero(f.constant) ||
            error("Unexpected epigraph row")
        z=only(t for t in f.terms if t.variable in newvars)
        v=only(t for t in f.terms if !(t.variable in newvars))
        abs(v.coefficient)==1 || error("Wrong original epigraph coefficient")
        push!(actual,(z.variable,z.coefficient,v.variable,v.coefficient))
    end
    expected==actual || error("Wrong epigraph-coordinate mapping")
    regularized=R1.MOI.get(raw,R1.MOI.ObjectiveFunction{R1.SA}())
    original.constant==regularized.constant || error("Economic objective offset changed")
    coefficient=Dict(t.variable=>t.coefficient for t in regularized.terms)
    original_coefficient=Dict(t.variable=>t.coefficient for t in original.terms)
    for v in vars
        p=plan[v]
        base=get(original_coefficient,v,0.0)
        expected=if p.reason==:included && !haskey(l1.epigraph,v)
            base+(p.lo>=0 ? l1.weight : -l1.weight)/p.scale
        else
            base
        end
        get(coefficient,v,0.0)==expected || error("Wrong regularization objective support")
    end
    all(z->coefficient[z]==l1.weight,newvars) || error("Wrong epigraph objective coefficient")
    return (;model,vars,rows,original,regularized,l1,coefficient,original_coefficient)
end

"""Prove PSD by construction over dyadic rationals, using a factor of the saved multiplier."""
function r1b_project_psd(packed,n)
    length(packed)==n*(n+1)÷2 || error("Invalid PSD-dual length")
    matrix=zeros(n,n)
    k=0
    for j in 1:n,i in 1:j
        matrix[i,j]=matrix[j,i]=packed[k+=1]
    end
    factor=cholesky(Symmetric(matrix);check=false)
    if !issuccess(factor)
        return fill(zero(R1B_Q),length(packed)),true
    end
    entries=R1B_Q.(Matrix(factor.L))
    denominator_common=maximum(denominator,entries)
    integer_factor=map(t->numerator(t)*(denominator_common÷denominator(t)),entries)
    gram=integer_factor*transpose(integer_factor)
    q=denominator_common^2
    return [gram[i,j]//q for j in 1:n for i in 1:j],false
end

function r1b_saved_duals(path)
    rows=Dict{Tuple{String,Int},Any}()
    point=Dict{R1.VI,Float64}()
    open(path,"r") do io
        lines=CSV.CodecZlib.GzipDecompressorStream(io)
        for line in eachline(lines)
            r=JSON.parse(line)
            r["result"]==1 || error("Unexpected terminal result")
            if r["kind"]=="backmapped_dual"
                k=(r["index_type"],r["index"])
                haskey(rows,k) && error("Duplicate saved dual coordinate")
                rows[k]=r["value"]
            elseif r["kind"]=="primal"
                v=R1.VI(r["index"])
                haskey(point,v) && error("Duplicate saved primal coordinate")
                point[v]=r["value"]
            end
        end
    end
    return rows,point
end

"""Use only existing equalities to cancel stationarity on coordinates without a proved box."""
function r1b_cancel_unbounded!(raw,rows,plan,residual)
    U=Set(v for (v,p) in plan if !isfinite(p.lo) || !isfinite(p.hi))
    basis=Dict{R1.VI,Tuple{Dict{R1.VI,R1B_Q},R1B_Q}}()
    add!(a,b,s)=begin
        for (v,x) in b
            q=get(a,v,zero(R1B_Q))+s*x
            iszero(q) ? delete!(a,v) : (a[v]=q)
        end
    end
    for i in rows
        set=R1.MOI.get(raw,R1.MOI.ConstraintSet(),i)
        set isa R1.MOI.EqualTo || continue
        f=R1.MOI.get(raw,R1.MOI.ConstraintFunction(),i)
        f isa R1.SA && any(t->t.variable in U && !iszero(t.coefficient),f.terms) || continue
        canonical=R1.MOI.Utilities.canonical(f)
        a=Dict(t.variable=>R1B_Q(t.coefficient) for t in canonical.terms if !iszero(t.coefficient))
        rhs=R1B_Q(set.value)-R1B_Q(f.constant)
        while true
            k=minimum((v.value for v in keys(a) if v in U);init=typemax(Int64))
            k==typemax(Int64) && break
            pivot=R1.VI(k)
            if !haskey(basis,pivot)
                basis[pivot]=(a,rhs)
                break
            end
            b,c=basis[pivot]
            weight=a[pivot]/b[pivot]
            add!(a,b,-weight)
            rhs-=weight*c
        end
    end
    adjustment=zero(R1B_Q)
    changed=0
    for v in sort!(collect(keys(basis));by=v->v.value)
        iszero(residual[v]) && continue
        a,rhs=basis[v]
        weight=residual[v]/a[v]
        for (j,q) in a
            residual[j]-=weight*q
        end
        adjustment+=weight*rhs
        changed+=1
    end
    return (;unboxed=length(U),pivots=length(basis),changed,adjustment)
end

function r1b_dual_check(built,data,plan,duals; equality_correction=true)
    raw=JuMP.backend(data.model)
    length(duals)==length(data.rows) || error("Incomplete original dual stream")
    residual=Dict(v=>R1B_Q(get(data.original_coefficient,v,0.0)) for v in data.vars)
    constant=R1B_Q(data.original.constant)
    clipped=0
    zero_psd=0
    psd=0
    for row in data.rows
        f=R1.MOI.get(raw,R1.MOI.ConstraintFunction(),row)
        set=R1.MOI.get(raw,R1.MOI.ConstraintSet(),row)
        original_y=duals[(string(typeof(row)),row.value)]
        if f isa R1.VA
            set isa R1.MOI.PositiveSemidefiniteConeTriangle || error("Unexpected original vector cone")
            n=set.side_dimension
            y,used_zero=r1b_project_psd(original_y,n)
            zero_psd+=used_zero
            psd+=1
            weights=[i==j ? 1 : 2 for j in 1:n for i in 1:j]
            y .*= weights
            for t in f.terms
                residual[t.scalar_term.variable]-=R1B_Q(t.scalar_term.coefficient)*y[t.output_index]
            end
            constant-=sum(R1B_Q(f.constants[k])*y[k] for k in eachindex(y))
            continue
        end
        y=R1B_Q(original_y)
        if (set isa R1.MOI.GreaterThan && y<0) || (set isa R1.MOI.LessThan && y>0)
            y=zero(R1B_Q)
            clipped+=1
        end
        iszero(y) && continue
        rhs=set isa R1.MOI.EqualTo ? set.value :
            set isa R1.MOI.GreaterThan ? set.lower :
            set isa R1.MOI.LessThan ? set.upper : y>0 ? set.lower : set.upper
        if f isa R1.VI
            residual[f]-=y
            constant+=y*R1B_Q(rhs)
        else
            for t in f.terms
                residual[t.variable]-=y*R1B_Q(t.coefficient)
            end
            constant+=y*(R1B_Q(rhs)-R1B_Q(f.constant))
        end
    end
    equality=equality_correction ? r1b_cancel_unbounded!(raw,data.rows,plan,residual) : nothing
    isnothing(equality) || (constant+=equality.adjustment)
    correction=zero(R1B_Q)
    missing=NamedTuple[]
    nonzero=0
    for v in data.vars
        r=residual[v]
        iszero(r) && continue
        nonzero+=1
        p=plan[v]
        x=r>0 ? p.lo : p.hi
        if isfinite(x)
            correction+=r*R1B_Q(x)
        else
            push!(missing,(;index=v.value,needed=r>0 ? "lower" : "upper",
                residual_numerator=string(numerator(r)),residual_denominator=string(denominator(r)),
                approximate_residual=Float64(r)))
        end
    end
    aliases=RegisteredD24Evidence.original_coordinates(built)
    ids=Set(r.index for r in missing)
    missing_aliases=[x for x in aliases if x.variable_index in ids]
    lower=constant+correction
    return (;target="original economic objective on original T02 feasible set",scalar_sign_projection=clipped,
        psd_gram_projection=psd-zero_psd,psd_zero_projection=zero_psd,nonzero_residual_coordinates=nonzero,
        equality_correction=isnothing(equality) ? nothing : (;equality.unboxed,equality.pivots,equality.changed,
            economic_constant_adjustment=Float64(equality.adjustment)),
        finite_residual_correction_coordinates=nonzero-length(missing),
        projected_lagrangian_constant=Float64(constant),partial_box_correction=Float64(correction),
        unsupported_residual_coordinates=missing,missing_aliases,
        status=isempty(missing) ? "RIGOROUS_ORIGINAL_LOWER_BOUND_CONSTRUCTION" : "INCOMPLETE_RESIDUAL_CORRECTION",
        lower_bound=isempty(missing) ? R1.outward(lower,RoundDown) : nothing,
        lower_bound_exact=isempty(missing) ? (;numerator=string(numerator(lower)),denominator=string(denominator(lower))) : nothing)
end

function r1b_archive(r1a_terminal)
    name="original_primal_dual.jsonl.gz"
    manifest=joinpath(r1a_terminal,"raw_output_sha256.json")
    stream=joinpath(r1a_terminal,name)
    native_sha(manifest)==R1B_DUAL_TERMINAL_SHA && native_sha(stream)==JSON.parsefile(manifest)[name] ||
        error("Wrong archived R1A original primal/dual stream")
    return manifest,stream
end

function r1b_base_plan(built)
    affine=Dict{R1.VI,Tuple{Float64,Float64}}()
    for _ in 1:3
        affine=R1.implied_affine_bounds(built.pm.model;previously_proved=affine)
    end
    wb=R1.lift_bounds(built,affine)
    wb.unproved==0 && length(wb.result)==7440 || error("Wrong W scale roster")
    plan=R1.coordinate_plan(built.pm.model,wb.result;affine)
    count(p->p.reason==:included,values(plan))==46758 &&
        count(p->p.reason==:fixed,values(plan))==4693 &&
        count(p->p.reason==:unproved_finite_box,values(plan))==840 ||
        error("Qualified L1 roster differs")
    return plan
end

function qualify_t02_r1b(registration,prior_delta,r1a_terminal,output)
    native_sha(prior_delta)==R1B_PRIOR_DELTA_SHA || error("Wrong accepted R1 delta")
    ispath(output) && error("Preserve existing R1B qualification")
    manifest,stream=r1b_archive(r1a_terminal)
    built,gate=r1a_build(registration)
    plan=r1b_base_plan(built)
    duals,point=r1b_saved_duals(stream)
    data=r1b_build!(built,plan)
    length(point)==length(data.vars) || error("Incomplete historical point")
    ev(v)=point[v]
    original_cost=R1.MOI.Utilities.eval_variables(ev,data.original)
    exact_baseline=R1B_Q(data.original.constant)+sum(R1B_Q(t.coefficient)*R1B_Q(ev(t.variable))
        for t in data.original.terms)
    regularizer=sum(abs(ev(v))/plan[v].scale for v in data.l1.selected)/data.l1.n
    lifted=Dict(z=>abs(ev(v))/plan[v].scale for (v,z) in data.l1.epigraph)
    regularized_cost=R1.MOI.Utilities.eval_variables(v->haskey(lifted,v) ? lifted[v] : ev(v),data.regularized)
    economic_tolerance=eps(original_cost)*length(data.original.terms)
    abs(Float64(exact_baseline)-original_cost)<=economic_tolerance || error("Original cost reconstruction differs")
    objective=JuMP.objective_function(data.model)
    legacy_profile=try
        _,policy=NativeG3Solver.condition_objective(objective;divisor=R1A_DIVISOR)
        policy
    catch e
        e isa NativeG3Solver.NumericalInputError || rethrow()
        (;rejected=sprint(showerror,e))
    end
    proposed_floor=minimum(abs(t.coefficient/R1A_DIVISOR) for t in data.regularized.terms
        if !iszero(t.coefficient))
    native_image,exact_profile=NativeG3Solver.condition_objective(objective;divisor=R1A_DIVISOR,
        minimum_coefficient=min(proposed_floor,NativeG3Solver.MIN_OBJECTIVE_COEFFICIENT))
    exact_profile["effective_divisor"]==R1A_DIVISOR || error("R1B exact requested divisor differs")
    diagnostic_dual=r1b_dual_check(built,data,plan,duals)
    result=Dict("scope"=>"T02-R1B-ORIGINAL-COORDINATES-SOLVER-FREE","optimizer_calls"=>0,"presolve_calls"=>0,
        "native_models_built"=>0,"registration_created"=>false,"source_case_sha256"=>BPLUS_T02_CASE_SHA,
        "base_registration_sha256"=>native_sha(registration),"prior_delta_sha256"=>native_sha(prior_delta),
        "r1a_raw_manifest_sha256"=>native_sha(manifest),"r1a_original_primal_dual_sha256"=>native_sha(stream),
        "original_variables_unchanged"=>length(data.vars),"original_rows_bitwise_unchanged"=>length(data.rows),
        "included"=>data.l1.n,"fixed_excluded"=>4693,"incomplete_bound_excluded"=>840,
        "epigraph_variables"=>length(data.l1.epigraph),"epigraph_rows"=>2*length(data.l1.epigraph),
        "epigraph_derived_upper_bounds"=>length(data.l1.epigraph),
        "original_r1a_diagnostic_cost"=>original_cost,"original_r1a_exact_dyadic_cost_rounded"=>Float64(exact_baseline),
        "r1a_point_R_diagnostic"=>regularizer,"r1a_point_regularized_diagnostic_cost"=>regularized_cost,
        "J_ref"=>R1_REF,"J_ref_source"=>R1_REF_PIN,"epsilon_reg"=>R1_EPSILON,"lambda"=>data.l1.lambda,
        "global_math_R_upper"=>1,"serialized_penalty_upper"=>data.l1.serialized_budget_upper,
        "absorbed_coefficients"=>data.l1.absorbed,
        "original_economic_native_coefficients"=>r1a_distribution(t.coefficient/R1A_DIVISOR for t in data.original.terms),
        "modified_native_coefficients"=>r1a_distribution(c for (c,_) in JuMP.linear_terms(native_image)),
        "legacy_objective_guard"=>legacy_profile,"r1b_exact_division_screen"=>exact_profile,
        "expected_native_settings"=>r1a_profile(gate["production_solver_settings"]),
        "dual_reuse"=>diagnostic_dual,"qualification_source_sha256"=>native_sha(@__FILE__),
        "l1_implementation_sha256"=>native_sha(joinpath(@__DIR__,"T02R1Transform.jl")))
    native_json(output,result)
    return result
end

function qualify_t02_r1b_dual(registration,structure,r1a_terminal,output)
    receipt=JSON.parsefile(structure)
    receipt["source_case_sha256"]==BPLUS_T02_CASE_SHA && receipt["optimizer_calls"]==0 &&
        receipt["original_rows_bitwise_unchanged"]==104369 || error("Invalid structure receipt")
    ispath(output) && error("Preserve existing R1B dual qualification")
    manifest,stream=r1b_archive(r1a_terminal)
    built,_=r1a_build(registration)
    plan=r1b_base_plan(built)
    model=built.pm.model
    raw=JuMP.backend(model)
    original=R1.MOI.get(raw,R1.MOI.ObjectiveFunction{R1.SA}())
    data=(;model,rows=r1b_rows(raw),vars=R1.MOI.get(raw,R1.MOI.ListOfVariableIndices()),original,
        original_coefficient=Dict(t.variable=>t.coefficient for t in original.terms))
    duals,_=r1b_saved_duals(stream)
    result=Dict("scope"=>"T02-R1A-DUAL-REUSE-EXACT-EQUALITY-CORRECTION","optimizer_calls"=>0,"presolve_calls"=>0,
        "structure_receipt_sha256"=>native_sha(structure),"registration_sha256"=>native_sha(registration),
        "r1a_raw_manifest_sha256"=>native_sha(manifest),"r1a_original_primal_dual_sha256"=>native_sha(stream),
        "qualification_source_sha256"=>native_sha(@__FILE__),"dual_reuse"=>r1b_dual_check(built,data,plan,duals))
    native_json(output,result)
    return result
end

if abspath(PROGRAM_FILE)==@__FILE__
    if length(ARGS)==5 && ARGS[1]=="--dual-correction"
        qualify_t02_r1b_dual(ARGS[2:end]...)
    else
        length(ARGS)==4 || error("Expected T02_REGISTRATION ACCEPTED_R1_DELTA R1A_TERMINAL OUTPUT_JSON")
        qualify_t02_r1b(ARGS...)
    end
end
