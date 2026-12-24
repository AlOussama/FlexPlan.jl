include(joinpath(@__DIR__,"..","scripts","paper_a","qualify_t02_r1b.jl"))
using LinearAlgebra: eigen

# These are candidate dual matrices. The exact Gram product, rather than the
# floating eigendecomposition, establishes positivity of the multipliers used.
struct G0SavedPSD
    values::Vector{Float64}
end

function r1b_project_psd(saved::G0SavedPSD,n)
    y,zeroed=r1b_project_psd(saved.values,n)
    zeroed || return y,false
    matrix=zeros(n,n)
    k=0
    for j in 1:n,i in 1:j
        matrix[i,j]=matrix[j,i]=saved.values[k+=1]
    end
    eig=eigen(Symmetric(matrix))
    F=eig.vectors*Diagonal(sqrt.(max.(0.0,eig.values)))
    entries=R1B_Q.(F)
    d=maximum(denominator,entries)
    Z=map(q->numerator(q)*(d÷denominator(q)),entries)
    gram=Z*transpose(Z)
    return [gram[i,j]//d^2 for j in 1:n for i in 1:j],false
end

function audit_manifest(dir,expected,files)
    manifest=joinpath(dir,"raw_output_sha256.json")
    native_sha(manifest)==expected || error("Wrong historical manifest")
    entries=JSON.parsefile(manifest)
    for name in files
        native_sha(joinpath(dir,name))==entries[name] || error("Historical evidence differs: $name")
    end
end

function g0_summary(built,point,operator)
    audit=RegisteredD24Replay.audit(built.pm.model,point)
    spectrum=RegisteredD24Replay.spectral_replay(built,point;passive_operator=operator)
    affine=filter(r->r.kind!=:spectral,audit.rows)
    psd=filter(r->r.kind==:spectral,audit.rows)
    return (;objective=audit.objective,variables=length(point),scalar_rows=length(affine),
        scalar_failed=count(r->!r.passes,affine),scalar_maximum=maximum(r->r.scaled,affine),
        model_psd_blocks=length(psd),model_psd_failed=count(r->!r.passes,psd),
        original_spectral_failed=count(r->!r.passes,spectrum),original_spectral_blocks=length(spectrum),
        worst_original_spectral=argmin(r->r.eigmin/r.scale,spectrum))
end

function main(registration,g0,r1b,native_verification,output)
    ispath(output) && error("Preserve earlier T01 evidence")
    audit_manifest(g0,"34c979a819b87b7567b2fb00f93d5e2d5a67126dd5ff309637d86a7a823e5725",
        ("attempt.json","position_spec.json","full_primal.csv","variable_coordinates.csv",
         "original_constraint_result.jsonl","native_constraint_dual.jsonl"))
    audit_manifest(r1b,"8eeeb0e03a6bd5d9ac36800cbb6aa88a39fb99a45785b27ec18c19365f0b590d",
        ("full_primal.csv","variable_coordinates.csv"))
    native_sha(registration)==R1A_BASE_REGISTRATION || error("Wrong T02 registration")
    gate=JSON.parsefile(registration)
    spec=JSON.parsefile(joinpath(g0,"position_spec.json"))
    spec["target"]=="G0" && spec["build_alpha"]==2 && !spec["integer"] &&
        spec["source_case_sha256"]==BPLUS_T02_CASE_SHA || error("Wrong G0 receiver")
    built=build_prepared_d24(gate["prepared_case_path"],BPLUS_T02_CASE_SHA,gate["native_csv_dir"],
        gate["cost_bridge"],"G0",2,false;series=true,bplus_core=true,pf="DCP")
    built.profile==spec["profile_sha256"] && built.source_hashes==spec["source_hashes"]==gate["source_hashes"] ||
        error("Original G0 profile differs")
    coords=RegisteredD24Evidence.original_coordinates(built)
    key(x)=(x.snapshot,String(x.container),String(x.coordinate))
    [ (key(x),x.variable_index) for x in coords ]==
        [ (key(x),x.variable_index) for x in CSV.File(joinpath(g0,"variable_coordinates.csv")) ] ||
        error("Archived G0 coordinate map differs")
    r1b_values=Dict(x.variable_index=>Float64(x.value) for x in CSV.File(joinpath(r1b,"full_primal.csv")))
    r1b_coords=Dict{Tuple{Int,String,String},Float64}()
    for x in CSV.File(joinpath(r1b,"variable_coordinates.csv"))
        v=r1b_values[x.variable_index]
        get(r1b_coords,key(x),v)==v || error("Ambiguous R1B coordinate")
        r1b_coords[key(x)]=v
    end
    recv=Dict{Int,Float64}()
    for x in coords
        v=r1b_coords[key(x)]
        get(recv,x.variable_index,v)==v || error("Conflicting G0 aliases")
        recv[x.variable_index]=v
    end
    model=built.pm.model
    native=JuMP.backend(model)
    variables=JuMP.all_variables(model)
    raw_case=JSON.parsefile(gate["prepared_case_path"])
    op=t->FP.PaperADiagnostics.series_incidence(raw_case,t)
    historic=RegisteredD24Replay.read_point(joinpath(g0,"full_primal.csv"),model)
    source_results=g0_summary(built,historic,op)
    candidate_results=g0_summary(built,Dict(v=>recv[JuMP.index(v).value] for v in variables),op)

    old_attempt=JSON.parsefile(joinpath(g0,"attempt.json"))
    native_dir=old_attempt["native_dir"]
    native_receipt=joinpath(native_dir,"native_probe_receipt.json")
    native_sha(native_receipt)==old_attempt["native_receipt_sha256"] || error("Wrong archived native receipt")
    receipt=JSON.parsefile(native_receipt)
    verified=JSON.parsefile(native_verification)
    verified["status"]=="PASS" && verified["native_task_sha256"]==receipt["native_model_sha256"] &&
        verified["expected_psd_sha256"]==native_sha(joinpath(native_dir,"expected_psd.json")) ||
        error("Wrong historical PSD fingerprint verification")
    map=Dict(x["hour"]=>x["bar"] for x in verified["hour_to_bar"])
    cones=Dict(JuMP.index(b.psd)=>map[k] for (k,b) in built.pm.ext[:paper_a_certificates])
    psd=Dict{Int,G0SavedPSD}()
    for line in eachline(joinpath(g0,"native_constraint_dual.jsonl"))
        r=JSON.parse(line)
        r["encoding"]=="MOI_TRIANGLE_COLUMN_MAJOR" || continue
        r["family"]=="MathOptInterface.VectorOfVariables-in-MathOptInterface.PositiveSemidefiniteConeTriangle" ||
            error("Unexpected native PSD family")
        id=r["native_moi_index"]
        haskey(psd,id) && error("Duplicate native PSD index")
        psd[id]=G0SavedPSD(Float64.(r["value"]).*8192.0)
    end
    length(psd)==length(cones)==24 || error("Incomplete archived G0 PSD duals")
    duals=Dict{Tuple{String,Int},Any}()
    for line in eachline(joinpath(g0,"original_constraint_result.jsonl"))
        r=JSON.parse(line)
        r["result"]==1 || error("Unexpected archived result")
        identifier="MathOptInterface.ConstraintIndex{$(r["original_function"]), $(r["original_set"])}"
        y=r["dual_original_objective_scale"]
        isnothing(y) && continue
        k=(identifier,r["jump_constraint_index"])
        haskey(duals,k) && error("Duplicate original scalar multiplier")
        duals[k]=y
    end
    for (row,bar) in cones
        duals[(string(typeof(row)),row.value)]=psd[bar]
    end
    affine=Dict{R1.VI,Tuple{Float64,Float64}}()
    for _ in 1:3
        affine=R1.implied_affine_bounds(model;previously_proved=affine)
    end
    plan=R1.coordinate_plan(model;affine)
    original=R1.MOI.get(native,R1.MOI.ObjectiveFunction{R1.SA}())
    data=(;model,rows=r1b_rows(native),vars=R1.MOI.get(native,R1.MOI.ListOfVariableIndices()),original,
        original_coefficient=Dict(t.variable=>t.coefficient for t in original.terms))
    evidence=r1b_dual_check(built,data,plan,duals)
    evidence=merge(evidence,(;target="original economic objective on original D24 DCP-C G0 feasible set"))
    native_json(output,Dict("scope"=>"T01_MATERIALITY_SAVED_EVIDENCE_ONLY",
        "optimizer_calls"=>0,"presolve_calls"=>0,"native_models_built"=>0,"historical_001_original_point"=>source_results,
        "r1b_g0_receiver"=>candidate_results,"historic_001_dual_construction"=>evidence,
        "historic_native_psd_verification_sha256"=>native_sha(native_verification),
        "historic_001_manifest_sha256"=>native_sha(joinpath(g0,"raw_output_sha256.json")),
        "r1b_manifest_sha256"=>native_sha(joinpath(r1b,"raw_output_sha256.json")),
        "qualification_sha256"=>native_sha(@__FILE__)))
end

if abspath(PROGRAM_FILE)==@__FILE__
    length(ARGS)==5 || error("Expected original registration, G0 archive, R1B archive, PSD verification and output")
    main(ARGS...)
end
