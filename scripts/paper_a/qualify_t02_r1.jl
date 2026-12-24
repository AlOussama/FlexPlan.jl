# Solver-free entry point. The original island model is constructed once, unattached.
include("run_registered_d24.jl")
include("RegisteredD24Replay.jl")
include("T02R1Transform.jl")
import CSV

const R1 = T02R1Transform
const R1_REF = 84657893199.05518
const R1_REF_PIN = "f8102b38db6558abeaed3a578d3b45125a9ee067:p0.cost_points/MATCHED_NUMERICAL_RECEIVER_U"
const R1_EPSILON = 1e-4

function r1_objective_screen(model)
    try
        _,metadata=NativeG3Solver.condition_objective(JuMP.objective_function(model);divisor=8192.0)
        return (;status="BINARY_DIVISION_AND_EXISTING_RANGE_CHECK_PASSED",metadata)
    catch e
        e isa NativeG3Solver.NumericalInputError || rethrow()
        return (;status="OUTSIDE_EXISTING_NATIVE_OBJECTIVE_GUARD",reason=sprint(showerror,e))
    end
end

function r1_statistics(model)
    stats=Dict{String,Any}()
    span(x) = isempty(x) ? (;nonzeros=0,min_abs=nothing,max_abs=nothing) :
        (;nonzeros=length(x),min_abs=minimum(x),max_abs=maximum(x))
    for (F,S) in R1.MOI.get(model,R1.MOI.ListOfConstraintTypesPresent())
        indices=R1.MOI.get(model,R1.MOI.ListOfConstraintIndices{F,S}())
        coefficients=Float64[]
        for i in indices
            f=R1.MOI.get(model,R1.MOI.ConstraintFunction(),i)
            if f isa R1.SA
                append!(coefficients,(abs(t.coefficient) for t in f.terms if !iszero(t.coefficient)))
            elseif f isa R1.VA
                append!(coefficients,(abs(t.scalar_term.coefficient) for t in f.terms if !iszero(t.scalar_term.coefficient)))
            elseif f isa R1.MOI.VectorOfVariables
                append!(coefficients,ones(length(f.variables)))
            end
        end
        stats[string(F," in ",S)]=(;rows=length(indices),coefficients=span(coefficients))
    end
    c=R1.MOI.get(model,R1.MOI.ObjectiveFunction{R1.SA}())
    return (;variables=R1.MOI.get(model,R1.MOI.NumberOfVariables()),rows=stats,
        objective=span([abs(t.coefficient) for t in c.terms if !iszero(t.coefficient)]),
        native_objective_at_frozen_divisor=span([abs(t.coefficient/8192) for t in c.terms if !iszero(t.coefficient)]),
        offset=c.constant,native_offset_at_frozen_divisor=c.constant/8192)
end

function r1_check_vector(original,normalized,point;partial=false)
    raw=JuMP.backend(original)
    norm=JuMP.backend(normalized.model)
    y=Dict(normalized.map[v]=>x/normalized.plan[v].scale for (v,x) in point)
    original_value(f)=R1.MOI.Utilities.eval_variables(v->point[v],f)
    normalized_value(f)=R1.MOI.Utilities.eval_variables(v->y[v],f)
    as_vector(x::Number)=[x]
    as_vector(x::AbstractVector)=x
    same_affine(f::R1.SA,g::R1.SA)=f.constant==g.constant && f.terms==g.terms
    same_affine(f::R1.VA,g::R1.VA)=f.constants==g.constants && f.terms==g.terms
    supports(f::R1.VI)=(f,)
    supports(f::R1.SA)=(t.variable for t in f.terms)
    supports(f::R1.VA)=(t.scalar_term.variable for t in f.terms)
    supports(f::R1.MOI.VectorOfVariables)=f.variables
    checked=0
    max_activity=0.0
    max_relative=0.0
    max_bound=0.0
    max_psd_entry=0.0
    for row in normalized.rows
        f=R1.MOI.get(raw,R1.MOI.ConstraintFunction(),row.original)
        partial && !all(v->haskey(point,v),supports(f)) && continue
        checked+=1
        g=R1.MOI.get(norm,R1.MOI.ConstraintFunction(),row.normalized)
        so=R1.MOI.get(raw,R1.MOI.ConstraintSet(),row.original)
        sn=R1.MOI.get(norm,R1.MOI.ConstraintSet(),row.normalized)
        if f isa R1.VI
            d=normalized.plan[f].scale
            sn==R1.scaled_set(so,d) || error("Original bound lost its transformed set")
            limits(s::R1.MOI.Interval)=(s.lower,s.upper)
            limits(s::R1.MOI.EqualTo)=(s.value,)
            limits(s::R1.MOI.GreaterThan)=(s.lower,)
            limits(s::R1.MOI.LessThan)=(s.upper,)
            max_bound=max(max_bound,maximum((isfinite(orig) ? abs(orig-trans*d) : 0.0)
                for (orig,trans) in zip(limits(so),limits(sn))))
            a,b=[point[f]],[y[g]*d]
        else
            sn==so && same_affine(g,R1.substitute(f,normalized.map,normalized.plan)) ||
                error("Affine coefficient, constant, component order or set differs")
            a,b=as_vector(original_value(f)),as_vector(normalized_value(g))
        end
        diff=maximum(abs.(a.-b);init=0.0)
        max_activity=max(max_activity,diff)
        max_relative=max(max_relative,diff/max(1.0,maximum(abs,a;init=0.0),maximum(abs,b;init=0.0)))
        so isa R1.MOI.PositiveSemidefiniteConeTriangle && (max_psd_entry=max(max_psd_entry,diff))
    end
    orig_objective=R1.MOI.get(raw,R1.MOI.ObjectiveFunction{R1.SA}())
    cost_available=all(v->haskey(point,v),supports(orig_objective))
    old_cost=cost_available ? original_value(orig_objective) : nothing
    new_cost=cost_available ? normalized_value(normalized.objective) : nothing
    return (;y,evidence=(;rows_checked=checked,rows_not_covered=length(normalized.rows)-checked,
        max_activity_difference=max_activity,max_scaled_activity_difference=max_relative,
        max_bound_roundtrip=max_bound,max_psd_entry_difference=max_psd_entry,original_cost=old_cost,
        reconstructed_original_cost=new_cost,absolute_cost_difference=cost_available ? abs(old_cost-new_cost) : nothing))
end

function r1_replay_failures(built,point,coordinates)
    model=built.pm.model
    replay=RegisteredD24Replay.audit(model,Dict(v=>point[JuMP.index(v)] for v in JuMP.all_variables(model)))
    labels=bplus_labels(built)
    context=Dict{Int,Vector{Tuple{Int,String}}}()
    for x in coordinates
        push!(get!(context,x.variable_index,Tuple{Int,String}[]),(x.snapshot,x.container))
    end
    results=NamedTuple[]
    for (c,row) in zip(JuMP.all_constraints(model;include_variable_in_set_constraints=true),replay.rows)
        row.passes && continue
        info=get(labels,c,nothing)
        f=JuMP.constraint_object(c).func
        variables=f isa JuMP.VariableRef ? [f] : [v for (a,v) in JuMP.linear_terms(f) if !iszero(a)]
        support=unique(reduce(vcat,(get(context,JuMP.index(v).value,Tuple{Int,String}[]) for v in variables);
            init=Tuple{Int,String}[]))
        hours=sort!(unique([h for (h,_) in support if h>0]))
        families=sort!(unique([family for (_,family) in support]))
        push!(results,merge(row,(;function_type=string(typeof(f)),unit="ORIGINAL_MODEL_COORDINATE",
            exact_label=info,variable_support_hours=hours,variable_support_families=families,
            scaled_excess=row.scaled-row.tolerance)))
    end
    return results
end

function r1_donor_projection(qualified_donor,coordinates,built,normalized,raw_case;point_only=false)
    native_sha(joinpath(qualified_donor,"raw_output_sha256.json"))==
        "97acf1f697cdaea6a1688ae789419bf73a9dd47781616a898a7c0e1079c6f71a" &&
        native_sha(joinpath(qualified_donor,"termination.json"))==
        "bf35ba5a37925ea9d8863be43758ab81193fde55050eca8cf2aa9cfe7658d632" ||
        error("Original X007 donor receipt differs from the accepted ledger")
    manifest=JSON.parsefile(joinpath(qualified_donor,"raw_output_sha256.json"))
    for name in ("full_primal.csv","variable_coordinates.csv","position_spec.json")
        native_sha(joinpath(qualified_donor,name))==manifest[name] || error("X007 donor file differs: $name")
    end
    spec=JSON.parsefile(joinpath(qualified_donor,"position_spec.json"))
    spec["source_case_sha256"]==BPLUS_T02_CASE_SHA && spec["target"]=="G1" && spec["build_alpha"]==2 ||
        error("Incorrect inherited X007 G1 donor")
    key(x)=(x.snapshot,String(x.container),String(x.coordinate))
    index=Dict{Tuple{Int,String,String},Int}()
    for x in CSV.File(joinpath(qualified_donor,"variable_coordinates.csv"))
        k=key(x)
        get(index,k,x.variable_index)==x.variable_index || error("Ambiguous qualified donor coordinate")
        index[k]=x.variable_index
    end
    values=Dict(x.variable_index=>Float64(x.value) for x in CSV.File(joinpath(qualified_donor,"full_primal.csv")))
    projected=Dict{R1.VI,Float64}()
    for x in coordinates
        donor_index=get(index,key(x),nothing)
        isnothing(donor_index) && continue
        v=R1.VI(x.variable_index)
        q=values[donor_index]
        get(projected,v,q)==q || error("Ambiguous qualified donor aliases")
        projected[v]=q
    end
    isempty(projected) && error("No qualified donor coordinates matched")
    point_only && return projected
    roundtrip=maximum(abs(x-x/normalized.plan[v].scale*normalized.plan[v].scale) for (v,x) in projected)
    replay=r1_check_vector(built.pm.model,normalized,projected;partial=true).evidence
    physical=Dict(v=>projected[JuMP.index(v)] for v in JuMP.all_variables(built.pm.model)
        if haskey(projected,JuMP.index(v)))
    spectrum=try
        rows=RegisteredD24Replay.spectral_replay(built,physical;
            passive_operator=t->FP.PaperADiagnostics.series_incidence(raw_case,t))
        (;checked=length(rows),failed=count(r->!r.passes,rows),missing_coordinate=nothing)
    catch e
        e isa KeyError || rethrow()
        (;checked=0,failed=nothing,missing_coordinate=string(e.key))
    end
    return (;matched_original_coordinates=length(projected),full_lift_point=false,max_roundtrip=roundtrip,replay,spectrum,
        scope="X007 inherited ORIGINAL physical coordinate overlap; stored G1 donor has no T02 W coordinates")
end

function qualify_t02_r1(registration,attempt,qualified_donor,output)
    native_sha(registration)=="f9b91215b78b40edf4fc2e7a4f66d6e0df1601b0f79fcff99db48e4d4a8d6deb" ||
        error("T02 registration differs")
    registration_data=JSON.parsefile(registration)
    native_sha(joinpath(attempt,"raw_output_sha256.json"))==
        "88ad05b67a9b0d89cbfc03509e567e4c8f84409ad584b9424031b1b2fced3b49" || error("T02 raw manifest differs")
    for (name,sha) in JSON.parsefile(joinpath(attempt,"raw_output_sha256.json"))
        native_sha(joinpath(attempt,name))==sha || error("Original T02 raw evidence differs: $name")
    end
    parent=realpath(dirname(abspath(output)))
    startswith(uppercase(replace(parent,'\\'=>'/')),"E:/") && diskstat(parent).available>=64*2^20 ||
        error("Require a writable E: output parent with space for the compact delta receipt")
    ispath(output) && error("Preserve the existing qualification output")
    wall=time_ns()
    built=build_prepared_d24(registration_data["prepared_case_path"],BPLUS_T02_CASE_SHA,
        registration_data["native_csv_dir"],registration_data["cost_bridge"],"LOCAL",2,false;
        series=true,bplus_core=true,pf="DCP",macro2_route=:island_local_lift)
    built.profile==registration_data["profile_sha256"] && built.source_hashes==registration_data["source_hashes"] ||
        error("Original source profile or inputs differ")
    original=built.pm.model
    raw=JuMP.backend(original)
    coords=RegisteredD24Evidence.original_coordinates(built)
    aliases=Dict{R1.VI,Set{String}}()
    for x in coords
        push!(get!(aliases,R1.VI(x.variable_index),Set{String}()),x.container)
    end
    affine=Dict{R1.VI,Tuple{Float64,Float64}}()
    proof_passes=Int[]
    for _ in 1:3
        previous=affine
        affine=R1.implied_affine_bounds(original;previously_proved=previous)
        push!(proof_passes,length(affine))
        affine==previous && break
    end
    w=R1.lift_bounds(built,affine)
    plan=R1.coordinate_plan(original,w.result;affine)
    descriptions=Dict(v=>join(sort!(collect(get(aliases,v,Set([haskey(w.result,v) ? "LOCAL_W" : "UNLABELLED"])))),"/") for v in keys(plan))
    coverage=Dict{String,Any}()
    span(x)=isempty(x) ? nothing : [minimum(x),maximum(x)]
    for family in sort!(unique(collect(values(descriptions))))
        members=[p for (v,p) in plan if descriptions[v]==family]
        coverage[family]=(;coordinates=length(members),included=count(p->p.reason==:included,members),
            fixed=count(p->p.reason==:fixed,members),unproved_finite_box=count(p->p.reason==:unproved_finite_box,members),
            explicit_original_pairs=count(p->isfinite(p.origlo)&&isfinite(p.orighi),members),
            original_explicit_lower_range=span([p.origlo for p in members if isfinite(p.origlo)]),
            original_explicit_upper_range=span([p.orighi for p in members if isfinite(p.orighi)]),
            normalized_explicit_lower_range=span([p.origlo/p.scale for p in members if isfinite(p.origlo)]),
            normalized_explicit_upper_range=span([p.orighi/p.scale for p in members if isfinite(p.orighi)]),
            potentially_reversible_scale=(minimum(p.scale for p in members),maximum(p.scale for p in members)),
            implied_affine=count(p->p.affine,members),implied_W=count(p->p.implicit,members))
    end
    point=Dict{R1.VI,Float64}()
    for line in eachline(joinpath(attempt,"jump_variable_primal.jsonl"))
        x=JSON.parse(line)
        v=R1.VI(x["jump_index"])
        x["result"]==1 && haskey(plan,v) && !haskey(point,v) && isfinite(x["value"]) ||
            error("Nonunique or invalid original primal coordinate")
        point[v]=x["value"]
    end
    length(point)==length(plan) || error("Incomplete stored T02 primal")
    failures=r1_replay_failures(built,point,coords)
    length(failures)==132 || error("Original T02 replay does not reproduce the 132 failures")
    original_stats=r1_statistics(raw)
    normalized=R1.normalize_model(original,plan)
    transformed=r1_check_vector(original,normalized,point)
    synthetic=Dict(v=>p.scale*(isodd(v.value) ? -0.375 : 0.625) for (v,p) in plan)
    synthetic_review=r1_check_vector(original,normalized,synthetic).evidence
    donor=r1_donor_projection(qualified_donor,coords,built,normalized,JSON.parsefile(registration_data["prepared_case_path"]))
    scaled_stats=r1_statistics(JuMP.backend(normalized.model))
    objective_screens=Dict("original"=>r1_objective_screen(original),
        "normalized"=>r1_objective_screen(normalized.model))
    l1=R1.add_l1!(normalized,R1_EPSILON*R1_REF)
    objective_screens["normalized_l1"]=r1_objective_screen(normalized.model)
    all(v->max(abs(plan[v].lo),abs(plan[v].hi))<=plan[v].scale,l1.selected) ||
        error("Unproved unit normalized box in the regularization")
    for (v,z) in l1.epigraph
        transformed.y[z]=abs(transformed.y[normalized.map[v]])
    end
    artifact=Dict("scope"=>"T02_R1_SOLVER_FREE_DELTA","optimizer_calls"=>0,"presolve_calls"=>0,
        "native_models_built"=>0,"unattached_original_models_built"=>1,"input_registration_sha256"=>native_sha(registration),
        "t02_raw_manifest_sha256"=>native_sha(joinpath(attempt,"raw_output_sha256.json")),
        "epsilon_reg"=>R1_EPSILON,"J_ref"=>R1_REF,"J_ref_source"=>R1_REF_PIN,"lambda"=>R1_EPSILON*R1_REF,
        "native_divisor_for_coefficient_screen"=>8192,"coverage"=>coverage,"proved_W_bounds"=>length(w.result),
        "objective_screens"=>objective_screens,
        "implementation_sha256"=>Dict(name=>native_sha(joinpath(@__DIR__,name))
            for name in ("qualify_t02_r1.jl","T02R1Transform.jl","SeriesBPlusResultEvidence.jl","RunSeriesBPlusCore.jl")),
        "unproved_W_bounds"=>w.unproved,"cumulative_affine_proof_counts"=>proof_passes,
        "rejected_T02_equivalence_vector"=>transformed.evidence,"synthetic_test_vector"=>synthetic_review,
        "unproved_finite_box_coordinates"=>[(;original_index=v.value,family=descriptions[v],
            lower=isfinite(p.lo) ? p.lo : nothing,upper=isfinite(p.hi) ? p.hi : nothing,
            scale=p.scale) for (v,p) in sort!(collect(plan);by=x->first(x).value)
            if p.reason==:unproved_finite_box],
        "qualified_donor_overlap"=>donor,"original_T02_failures"=>failures,
        "original"=>original_stats,"normalized"=>scaled_stats,
        "normalized_l1"=>r1_statistics(JuMP.backend(normalized.model)),
        "l1"=>Dict("coordinates"=>l1.n,"epigraph_variables"=>length(l1.epigraph),"epigraph_rows"=>2*length(l1.epigraph),
            "redundant_epigraph_upper_bounds"=>length(l1.epigraph),
            "coefficient_before_divisor"=>l1.weight,"coefficient_after_frozen_divisor"=>l1.weight/8192,
            "coefficients_absorbed"=>l1.absorbed,
            "proof"=>"R(x)=mean(abs(xhat)) on the proved unit box; tight z=abs(xhat) proves projection with implied z<=1",
            "serialized_perturbation_upper_vs_represented_normalized_objective"=>l1.serialized_budget_upper,
            "stored_rejected_point_R_diagnostic"=>sum(abs(transformed.y[normalized.map[v]]) for v in l1.selected)/l1.n),
        "host_max_rss_bytes"=>Sys.maxrss(),"technical_wall_seconds"=>(time_ns()-wall)/1e9,
        "solver_authorized"=>false)
    mkdir(output)
    open(io->JSON.print(io,artifact,2),joinpath(output,"T02_R1_SOLVER_FREE_DELTA.json"),"w")
    return nothing
end

if abspath(PROGRAM_FILE)==@__FILE__
    length(ARGS)==4 || error("Expected T02_REGISTRATION TERMINAL_DIR QUALIFIED_X007_DONOR OUTPUT_E_DIRECTORY")
    qualify_t02_r1(ARGS...)
end
