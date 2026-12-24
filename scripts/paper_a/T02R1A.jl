include("qualify_t02_r1.jl")
using LinearAlgebra: Symmetric, eigvals, Diagonal
using Statistics: quantile

const R1A_DIVISOR = 8192.0
const R1A_BASE_REGISTRATION = "f9b91215b78b40edf4fc2e7a4f66d6e0df1601b0f79fcff99db48e4d4a8d6deb"

function exact_binary_product(x,s)
    y = x*s
    isfinite(y) && y/s==x && (iszero(x) || !iszero(y)) ||
        error("Noninvertible binary64 scaling")
    return y
end

function r1a_original_value(image,v,scaled_value)
    return exact_binary_product(scaled_value(image.map[v]),image.plan[v].scale)
end

function r1a_build(registration)
    native_sha(registration)==R1A_BASE_REGISTRATION || error("Historical T02 registration differs")
    gate=JSON.parsefile(registration)
    built=build_prepared_d24(gate["prepared_case_path"],BPLUS_T02_CASE_SHA,
        gate["native_csv_dir"],gate["cost_bridge"],"LOCAL",2,false;
        series=true,bplus_core=true,pf="DCP",macro2_route=:island_local_lift)
    built.profile==gate["profile_sha256"] && built.source_hashes==gate["source_hashes"] ||
        error("Frozen T02 input or profile differs")
    return built,gate
end

function r1a_distribution(values)
    x=sort!(filter(!iszero,abs.(collect(values))))
    isempty(x) && return (;nonzeros=0)
    return (;nonzeros=length(x),min=first(x),p01=quantile(x,0.01),p50=quantile(x,0.5),
        p90=quantile(x,0.9),p99=quantile(x,0.99),max=last(x))
end

function r1a_exact_image(built)
    original=built.pm.model
    source=JuMP.backend(original)
    objective=R1.MOI.get(source,R1.MOI.ObjectiveFunction{R1.SA}())
    costs=Dict(t.variable=>t.coefficient/R1A_DIVISOR for t in objective.terms)
    nonzero_costs=filter(!iszero,abs.(collect(values(costs))))
    lo,hi=extrema(nonzero_costs)
    affine=Dict{R1.VI,Tuple{Float64,Float64}}()
    for _ in 1:3
        affine=R1.implied_affine_bounds(original;previously_proved=affine)
    end
    w=R1.lift_bounds(built,affine)
    length(w.result)==7440 && w.unproved==0 || error("W scale proof roster differs")
    plan=R1.coordinate_plan(original,w.result;affine)
    clipped=0
    for (v,p) in plan
        desired=exponent(p.scale)
        c=abs(get(costs,v,0.0))
        e=desired
        if !iszero(c)
            # Keep each economic coefficient inside the frozen original native envelope.
            while ldexp(c,e)>hi
                e-=1
            end
            while ldexp(c,e)<lo
                e+=1
            end
        end
        clipped+=e!=desired
        s=ldexp(1.0,e)
        for endpoint in (p.origlo,p.orighi)
            isfinite(endpoint) && exact_binary_product(endpoint,1/s)
        end
        plan[v]=merge(p,(;scale=s))
    end
    normalized=R1.normalize_model(original,plan)
    target=JuMP.backend(normalized.model)
    rows=map(normalized.rows) do row
        f=R1.MOI.get(source,R1.MOI.ConstraintFunction(),row.original)
        g=R1.MOI.get(target,R1.MOI.ConstraintFunction(),row.normalized)
        f isa R1.VI && return row
        coefficients=g isa R1.SA ? (t.coefficient for t in g.terms) :
            (t.scalar_term.coefficient for t in g.terms)
        c=filter(!iszero,abs.(collect(coefficients)))
        # A common positive factor on every packed component preserves a PSD cone.
        # Keep small row coefficients above the established native input floor.
        k=isempty(c) ? 0 : -exponent(maximum(c))
        if !isempty(c)
            while ldexp(minimum(c),k)<NativeG3Solver.MIN_CONSTRAINT_COEFFICIENT
                k+=1
            end
        end
        r=ldexp(1.0,k)
        if f isa R1.SA
            scaled=R1.SA([R1.Term(exact_binary_product(t.coefficient,r*plan[t.variable].scale),
                normalized.map[t.variable]) for t in f.terms],exact_binary_product(f.constant,r))
            set=R1.MOI.get(source,R1.MOI.ConstraintSet(),row.original)
            scaled_set=R1.scaled_set(set,1/r)
            endpoints=s->s isa R1.MOI.EqualTo ? (s.value,) : s isa R1.MOI.Interval ?
                (s.lower,s.upper) : s isa R1.MOI.LessThan ? (s.upper,) : (s.lower,)
            map(x->exact_binary_product(x,r),endpoints(set))==endpoints(scaled_set) ||
                error("Scaled scalar row endpoints differ")
            R1.MOI.set(target,R1.MOI.ConstraintSet(),row.normalized,scaled_set)
        else
            scaled=R1.VA([R1.VectorTerm(t.output_index,R1.Term(
                exact_binary_product(t.scalar_term.coefficient,r*plan[t.scalar_term.variable].scale),
                normalized.map[t.scalar_term.variable])) for t in f.terms],
                [exact_binary_product(x,r) for x in f.constants])
        end
        R1.MOI.set(target,R1.MOI.ConstraintFunction(),row.normalized,scaled)
        return merge(row,(;multiplier=r))
    end
    for t in objective.terms
        exact_binary_product(t.coefficient,plan[t.variable].scale)
    end
    conditioned,conditioning=NativeG3Solver.condition_objective(JuMP.objective_function(normalized.model);
        divisor=R1A_DIVISOR)
    conditioning["effective_divisor"]==R1A_DIVISOR || error("Effective R1A economic divisor differs")
    JuMP.set_objective_function(normalized.model,conditioned)
    return merge(normalized,(;rows,conditioning,clipped))
end

function r1a_profile(settings)
    return merge(settings,Dict("MSK_IPAR_INTPNT_MAX_ITERATIONS"=>400,
        "MSK_IPAR_INTPNT_REGULARIZATION_USE"=>Int(Mosek.MSK_ON.value),
        "MSK_IPAR_INTPNT_SCALING"=>Int(Mosek.MSK_SCALING_FREE.value)))
end

function r1a_read_profile(task,settings)
    actual=Dict(k=>(startswith(k,"MSK_IPAR_") ? Int(Mosek.getnaintparam(task,k)) :
        Mosek.getnadouparam(task,k)) for k in keys(settings))
    actual==settings || error("Effective R1A MOSEK profile differs")
    return actual
end

function r1a_attach!(out,built,image,settings)
    model=image.model
    opt=JuMP.optimizer_with_attributes(MosekTools.Optimizer,sort!(collect(settings);by=first)...)
    JuMP.set_optimizer(model,opt)
    rowmap=Dict(row.original=>row.normalized for row in image.rows)
    blocks=[(;psd=JuMP.ConstraintRef(model,rowmap[JuMP.index(b.psd)],b.psd.shape))
        for b in strength_blocks(built.pm)]
    report=probe_mosek!(out,model,blocks)
    task=JuMP.unsafe_backend(model).task
    archived=Mosek.maketask()
    path=joinpath(out,"native.task.gz")
    Mosek.readdata(archived,path)
    effective=r1a_read_profile(task,settings)
    r1a_read_profile(archived,settings)
    map_path=joinpath(out,"original_to_scaled_columns.csv")
    CSV.write(map_path,[(;original=v.value,scaled=image.map[v].value,scale=image.plan[v].scale)
        for v in sort!(collect(keys(image.map));by=v->v.value)])
    rows_path=joinpath(out,"original_to_scaled_rows.csv")
    CSV.write(rows_path,[(;original=row.original.value,original_type=string(typeof(row.original)),
        scaled=row.normalized.value,scaled_type=string(typeof(row.normalized)),factor=row.multiplier)
        for row in image.rows])
    libraries=unique(realpath(p) for p in Libdl.dllist() if isfile(p) &&
        occursin(r"(?i)^mosek64[^/]*\.dll$",basename(p)))
    length(libraries)==1 || error("R1A MOSEK DLL identity unresolved")
    return merge(report,Dict("native_model_content_sha256"=>native_mosek_content_sha(path),
        "column_map_sha256"=>native_sha(joinpath(out,"native_columns.csv")),
        "original_column_scaling_sha256"=>native_sha(map_path),
        "original_row_scaling_sha256"=>native_sha(rows_path),
        "solver_library_sha256"=>native_sha(only(libraries)),"solver_version"=>string(Mosek.getversion()),
        "effective_settings"=>effective))
end

function r1a_row_distribution(model)
    raw=JuMP.backend(model)
    scalar=Float64[]
    psd=Float64[]
    scalar_relative=Float64[]
    psd_relative=Float64[]
    for (F,S) in R1.MOI.get(raw,R1.MOI.ListOfConstraintTypesPresent())
        F in (R1.SA,R1.VA) || continue
        all_coefficients,spread=F==R1.SA ? (scalar,scalar_relative) : (psd,psd_relative)
        for i in R1.MOI.get(raw,R1.MOI.ListOfConstraintIndices{F,S}())
            f=R1.MOI.get(raw,R1.MOI.ConstraintFunction(),i)
            coeffs=F==R1.SA ? [abs(t.coefficient) for t in f.terms if !iszero(t.coefficient)] :
                [abs(t.scalar_term.coefficient) for t in f.terms if !iszero(t.scalar_term.coefficient)]
            isempty(coeffs) && continue
            append!(all_coefficients,coeffs)
            push!(spread,maximum(coeffs)/minimum(coeffs))
        end
    end
    return (;scalar=r1a_distribution(scalar),psd=r1a_distribution(psd),
        scalar_row_spread=r1a_distribution(scalar_relative),psd_block_spread=r1a_distribution(psd_relative))
end

function r1a_donor!(out,built,image,donor,case_path)
    original=built.pm.model
    raw_case=JSON.parsefile(case_path)
    coords=RegisteredD24Evidence.original_coordinates(built)
    inherited=r1_donor_projection(donor,coords,built,nothing,raw_case;point_only=true)
    point=Dict(v=>inherited[JuMP.index(v)] for v in JuMP.all_variables(original) if haskey(inherited,JuMP.index(v)))
    before=length(point)
    blocks=NamedTuple[]
    for (hour,certificate) in sort!(collect(built.pm.ext[:paper_a_certificates]);by=first)
        for b in certificate.blocks
            matrix=psd_matrix(b)
            n=length(b.indices)
            fetch(v)=point[v]
            p=[JuMP.value(fetch,matrix[i,n+i]) for i in 1:n]
            for v in b.w
                haskey(point,v) && error("Donor already has a purported W value")
                point[v]=0.0
            end
            values=JuMP.value.(Ref(fetch),matrix)
            top=values[1:n,1:n]
            # With W off-diagonal zero, D=diag(p/2). On p=0 the coupling
            # vanishes; on positive support C*D†*C'=diag(2p).
            schur=top-Diagonal(2 .* p)
            zero_range=maximum((abs(values[i,n+j]) for i in 1:n,j in 1:n if iszero(p[j]));init=0.0)
            offdiag=maximum((abs(values[n+i,n+j]) for i in 1:n,j in 1:n if i!=j);init=0.0)
            push!(blocks,(;hour,island=b.island,dimension=2n,negative_exposures=count(<(0),p),
                minimum_exposure=minimum(p),zero_range,offdiag,
                schur_eigenvalue_min=minimum(eigvals(Symmetric(schur))),
                lift_eigenvalue_min=minimum(eigvals(Symmetric(values)))))
        end
    end
    length(point)==JuMP.num_variables(original) && length(point)-before==7440 && length(blocks)==96 ||
        error("Incomplete reconstructed original donor")
    audit=RegisteredD24Replay.audit(original,point)
    physical=RegisteredD24Replay.spectral_replay(built,point;
        passive_operator=t->FP.PaperADiagnostics.series_incidence(raw_case,t))
    failures=filter(r->!r.passes,audit.rows)
    proof_domain=all(b->iszero(b.negative_exposures)&&iszero(b.zero_range)&&iszero(b.offdiag),blocks)
    by_index=Dict(JuMP.index(v)=>p for (v,p) in point)
    scaled=Dict(image.map[v]=>exact_binary_product(p,1/image.plan[v].scale) for (v,p) in by_index)
    evaluate(v::JuMP.VariableRef)=r1a_original_value(image,JuMP.index(v),u->scaled[u])
    evaluate(expr)=JuMP.value(evaluate,expr)
    all(v->evaluate(v)==point[v],keys(point)) || error("Donor primal lost exact round trip")
    scaled_objective=JuMP.value(v->scaled[JuMP.index(v)],JuMP.objective_function(image.model))
    exported=mktempdir(out) do staging
        files=RegisteredD24Evidence.export_point!(staging,built,"T02-R1A-X007-SOLVER-FREE";evaluate)
        costs=collect(CSV.File(files["cost.csv"]))
        (;files=sort!(collect(keys(files))),point_rows=countlines(files["full_primal.csv"])-1,
            economic_components_sum=sum(r.objective_contribution for r in costs))
    end
    point_path=joinpath(out,"donor_original_primal.csv")
    CSV.write(point_path,[(;index=JuMP.index(v).value,value=point[v])
        for v in sort!(collect(keys(point));by=v->JuMP.index(v).value)])
    return (;inherited=before,reconstructed_W=length(point)-before,blocks,proof_domain,
        original_cost=audit.objective,native_cost_in_original_currency=scaled_objective*R1A_DIVISOR,
        original_roundtrip_exact=true,original_export_smoke=exported,
        original_rows=length(audit.rows),original_failures=failures,
        lift_rows=count(r->r.kind==:spectral,audit.rows),
        lift_failures=count(r->r.kind==:spectral,failures),physical_rows=length(physical),
        physical_failures=filter(r->!r.passes,physical),point_sha256=native_sha(point_path))
end

function r1a_scaling_evidence(built,image,old)
    native=JuMP.backend(image.model)
    objective=R1.MOI.get(native,R1.MOI.ObjectiveFunction{R1.SA}())
    base=old["original"]["native_objective_at_frozen_divisor"]["max_abs"]
    col=old["normalized"]["native_objective_at_frozen_divisor"]["max_abs"]
    l1=old["normalized_l1"]["native_objective_at_frozen_divisor"]["max_abs"]
    distribution= r1a_distribution(t.coefficient for t in objective.terms)
    return (;prior_maximum=(;base,col,l1,columns_contribution=col-base,l1_contribution=l1-col),
        original_rows=r1a_row_distribution(built.pm.model),
        r1a_rows=r1a_row_distribution(image.model),original_native_objective_distribution=r1a_distribution(
            c/R1A_DIVISOR for (c,_) in JuMP.linear_terms(JuMP.objective_function(built.pm.model))),
        r1a_native_objective_distribution=distribution,native_objective_offset=objective.constant,
        coefficient_floor=NativeG3Solver.MIN_OBJECTIVE_COEFFICIENT,
        maximum_at_effective_divisor_2=distribution.max*4096,
        column_exponents=r1a_distribution(p.scale for p in values(image.plan)),
        row_factors=r1a_distribution(row.multiplier for row in image.rows),
        objective_envelope_clipped_columns=image.clipped,conditioner=image.conditioning,
        coordinates=length(image.map),rows=length(image.rows))
end

function qualify_t02_r1a(registration,donor,prior_delta,output)
    native_sha(prior_delta)=="57dec1a109b9f2e58ed1958bde36685fd87ab604f74478f2d9bc95e780d40dcb" ||
        error("Prior accepted R1 delta differs")
    parent=realpath(dirname(abspath(output)))
    startswith(uppercase(replace(parent,'\\'=>'/')),"E:/") && diskstat(parent).available>=128*2^20 ||
        error("Require E: custody with room for native and donor evidence")
    wall=time_ns()
    mkdir(output)
    built,gate=r1a_build(registration)
    image=r1a_exact_image(built)
    old=JSON.parsefile(prior_delta)
    donor_receipt=r1a_donor!(output,built,image,donor,gate["prepared_case_path"])
    scaling=r1a_scaling_evidence(built,image,old)
    native_json(joinpath(output,"scaling_and_donor.json"),Dict("scaling"=>scaling,"donor"=>donor_receipt))
    attached=joinpath(output,"native")
    mkdir(attached)
    receipt=r1a_attach!(attached,built,image,r1a_profile(gate["production_solver_settings"]))
    receipt["solver_library_sha256"]==gate["solver_library_sha256"] || error("MOSEK DLL differs from T02")
    native_json(joinpath(output,"native_admission.json"),merge(receipt,Dict(
        "variant"=>"T02-R1A","lambda"=>0,"original_profile_sha256"=>built.profile,
        "original_case_sha256"=>BPLUS_T02_CASE_SHA,"source_hashes"=>built.source_hashes,
        "scaling_and_donor_sha256"=>native_sha(joinpath(output,"scaling_and_donor.json")),
        "base_registration_sha256"=>native_sha(registration),"prior_delta_sha256"=>native_sha(prior_delta),
        "optimizer_calls"=>0,"presolve_calls"=>0,"elapsed_wall_s"=>(time_ns()-wall)/1e9)))
end
