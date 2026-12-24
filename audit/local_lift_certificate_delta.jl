include("t01_saved_evidence_delta.jl")

function local_dual_archive(dir,manifest_sha)
    name="original_primal_dual.jsonl.gz"
    audit_manifest(dir,manifest_sha,(name,))
    return first(r1b_saved_duals(joinpath(dir,name)))
end

function local_min_exposure_boxes(built,plan,affine)
    tighter=copy(plan)
    count=0
    for (hour,certificate) in built.pm.ext[:paper_a_certificates]
        certificate.kind=="LOCAL-LIFT" || error("Wrong strength representation")
        for block in certificate.blocks
            exposures=built.pm.ext[:paper_a_online][hour].p_fl[block.indices]
            upper=[R1.exposure_upper(p,affine) for p in exposures]
            k=0
            for i in eachindex(upper), j in i+1:length(upper)
                w=JuMP.index(block.w[k+=1])
                previous=plan[w]
                cap=R1.outward(min(upper[i],upper[j])/R1B_Q(built.alpha),RoundUp)
                0<=cap || error("Negative exposure cap")
                tighter[w]=merge(previous,(;lo=0.0,hi=min(previous.hi,cap)))
                count+=1
            end
            k==length(block.w) || error("Wrong lift block roster")
        end
    end
    count==7440 || error("Wrong LOCAL auxiliary roster")
    return tighter
end

function local_packed_duals(raw,rows,duals)
    retained=copy(duals)
    for row in rows
        set=R1.MOI.get(raw,R1.MOI.ConstraintSet(),row)
        set isa R1.MOI.PositiveSemidefiniteConeTriangle || continue
        k=(string(typeof(row)),row.value)
        y=duals[k]
        n=set.side_dimension
        if first(y) isa AbstractVector
            length(y)==n && all(length(a)==n for a in y) &&
                all(y[i][j]==y[j][i] for j in 1:n for i in 1:j) ||
                error("Wrong archived symmetric dual shape")
            retained[k]=Float64[y[i][j] for j in 1:n for i in 1:j]
        else
            retained[k]=Float64.(y)
        end
        length(retained[k])==n*(n+1)÷2 && all(isfinite,retained[k]) ||
            error("Wrong archived triangle")
    end
    return retained
end

function local_compare(built,data,plan,tighter,duals; baseline=false)
    raw=JuMP.backend(data.model)
    packed=local_packed_duals(raw,data.rows,duals)
    gram=copy(packed)
    for (k,y) in packed
        y isa Vector{Float64} && (gram[k]=G0SavedPSD(y))
    end
    historical=baseline ? r1b_dual_check(built,data,plan,packed) : nothing
    old=r1b_dual_check(built,data,plan,gram)
    new=r1b_dual_check(built,data,tighter,gram)
    old.lower_bound<=new.lower_bound || error("Smaller box weakened the exact bound")
    return (;historical_zero_fallback=historical,gram_original_box=old,gram_tighter_W_box=new)
end

function local_lift_certificate_delta(registration,r1a,r1b,output)
    ispath(output) && error("Preserve earlier proof")
    built,_=r1a_build(registration)
    model=built.pm.model
    raw=JuMP.backend(model)
    plan=r1b_base_plan(built)
    affine=Dict{R1.VI,Tuple{Float64,Float64}}()
    for _ in 1:3
        affine=R1.implied_affine_bounds(model;previously_proved=affine)
    end
    tighter=local_min_exposure_boxes(built,plan,affine)
    original=R1.MOI.get(raw,R1.MOI.ObjectiveFunction{R1.SA}())
    data=(;model,rows=r1b_rows(raw),vars=R1.MOI.get(raw,R1.MOI.ListOfVariableIndices()),original,
        original_coefficient=Dict(t.variable=>t.coefficient for t in original.terms))
    first_duals=local_dual_archive(r1a,R1B_DUAL_TERMINAL_SHA)
    second_duals=local_dual_archive(r1b,"8eeeb0e03a6bd5d9ac36800cbb6aa88a39fb99a45785b27ec18c19365f0b590d")
    first_result=local_compare(built,data,plan,tighter,first_duals)
    second_result=local_compare(built,data,plan,tighter,second_duals;baseline=true)
    native_json(output,Dict("scope"=>"LOCAL_ORIGINAL_ECONOMIC_CERTIFICATE_DELTA",
        "optimizer_calls"=>0,"presolve_calls"=>0,"native_models_built"=>0,"model_rows_added"=>0,
        "projectively_equivalent_W_box_coordinates"=>7440,"r1a"=>first_result,"r1b"=>second_result,
        "source_sha256"=>native_sha(@__FILE__),
        "r1a_raw_manifest_sha256"=>native_sha(joinpath(r1a,"raw_output_sha256.json")),
        "r1b_raw_manifest_sha256"=>native_sha(joinpath(r1b,"raw_output_sha256.json"))))
end

length(ARGS)==4 || error("Expected T02 registration, R1A terminal, R1B terminal and output JSON")
local_lift_certificate_delta(ARGS...)
