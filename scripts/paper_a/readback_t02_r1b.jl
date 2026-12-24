include("qualify_t02_r1b.jl")

function r1b_native_scalar_rows(task)
    _,psd_rows,_,_,_,_=Mosek.getbarablocktriplet(task)
    skip=Set(psd_rows)
    rows=Dict{Any,Int}()
    for i in 1:Mosek.getnumcon(task)
        i in skip && continue
        _,columns,values=Mosek.getarow(task,i)
        lo,hi=mosek_bounds(task,i,Mosek.getconbound)
        signature=row_signature(Dict(c=>a for (c,a) in zip(columns,values) if !iszero(a)),lo,hi)
        rows[signature]=get(rows,signature,0)+1
    end
    return rows
end

function r1b_archived_t02(historical)
    manifest=joinpath(historical,"raw_output_sha256.json")
    native_sha(manifest)=="88ad05b67a9b0d89cbfc03509e567e4c8f84409ad584b9424031b1b2fced3b49" ||
        error("Original T02 raw manifest differs")
    attempt_path=joinpath(historical,"attempt.json")
    native_sha(attempt_path)==JSON.parsefile(manifest)["attempt.json"] || error("Original T02 attempt differs")
    attempt=JSON.parsefile(attempt_path)
    dir=attempt["native_dir"]
    info_path=joinpath(dir,"native_probe_receipt.json")
    native_sha(info_path)==attempt["native_receipt_sha256"] || error("Original T02 native receipt differs")
    info=JSON.parsefile(info_path)
    task_path=joinpath(dir,"native.task.gz")
    native_sha(task_path)==info["native_model_sha256"] &&
        native_sha(joinpath(dir,"native_columns.csv"))==info["column_map_sha256"] ||
        error("Original T02 native task or column map differs")
    return (;dir,info,task_path,receipt_sha256=native_sha(info_path))
end

function r1b_cost_smoke(out,built,point; export_files=true)
    evaluate(v::JuMP.VariableRef)=point[JuMP.index(v)]
    evaluate(expr)=JuMP.value(evaluate,expr)
    if !export_files
        expansion=built.expansion
        weight=8760.0/length(PM.nw_ids(built.pm))
        costs=Dict("investment"=>evaluate(expansion.investment),
            "generation"=>weight*evaluate(expansion.generation),
            "events"=>weight*evaluate(expansion.events),
            "storage"=>weight*evaluate(expansion.storage))
        return (;original_coordinates=length(point),economic_components=costs,
            economic_components_sum=sum(values(costs)),output_files=String[])
    end
    return mktempdir(out) do staging
        files=RegisteredD24Evidence.export_point!(staging,built,"T02-R1B-READBACK";evaluate)
        costs=collect(CSV.File(files["cost.csv"]))
        (;original_coordinates=countlines(files["full_primal.csv"])-1,
            economic_components=Dict(r.component=>r.objective_contribution for r in costs),
            economic_components_sum=sum(r.objective_contribution for r in costs),
            output_files=sort!(collect(keys(files))))
    end
end

function r1b_readback!(out,built,gate,historical,point; export_cost_fixture=true)
    model=built.pm.model
    plan=r1b_base_plan(built)
    cost_export=r1b_cost_smoke(out,built,point;export_files=export_cost_fixture)
    data=r1b_build!(built,plan)
    expected_coefficient_floor=minimum(abs(t.coefficient/R1A_DIVISOR) for t in data.regularized.terms
        if !iszero(t.coefficient))
    objective,conditioning=NativeG3Solver.condition_objective(JuMP.objective_function(model);
        divisor=R1A_DIVISOR,
        minimum_coefficient=min(expected_coefficient_floor,NativeG3Solver.MIN_OBJECTIVE_COEFFICIENT))
    conditioning["effective_divisor"]==R1A_DIVISOR || error("R1B live objective divisor differs")
    JuMP.set_objective_function(model,objective)
    settings=r1a_profile(gate["production_solver_settings"])
    opt=JuMP.optimizer_with_attributes(MosekTools.Optimizer,sort!(collect(settings);by=first)...)
    JuMP.set_optimizer(model,opt)
    native=probe_mosek!(out,model,strength_blocks(built.pm))
    settings==r1a_read_profile(JuMP.unsafe_backend(model).task,settings) || error("Live profile differs")
    new_task=Mosek.maketask()
    task_path=joinpath(out,"native.task.gz")
    Mosek.readdata(new_task,task_path)
    r1a_read_profile(new_task,settings)
    dll=only(unique(realpath(p) for p in Libdl.dllist() if isfile(p) &&
        occursin(r"(?i)^mosek64[^/]*\.dll$",basename(p))))
    native_sha(dll)==gate["solver_library_sha256"] || error("Production MOSEK DLL differs")
    past=r1b_archived_t02(historical)
    old_task=Mosek.maketask()
    Mosek.readdata(old_task,past.task_path)
    new_map=Dict(r.jump_index=>r.native_column for r in CSV.File(joinpath(out,"native_columns.csv")))
    old_map=Dict(r.jump_index=>r.native_column for r in CSV.File(joinpath(past.dir,"native_columns.csv")))
    cost_export.original_coordinates==length(data.vars)==length(old_map) ||
        error("Historical original coordinate roster differs")
    all(v->new_map[v.value]==old_map[v.value],data.vars) || error("Original native columns shifted")
    original_rows=r1b_native_scalar_rows(old_task)
    combined_rows=r1b_native_scalar_rows(new_task)
    for (signature,n) in original_rows
        get(combined_rows,signature,0)>=n || error("Historical original scalar row changed")
        combined_rows[signature]-=n
    end
    original_native=Set(values(old_map))
    extra=sum(values(combined_rows))
    extra==2*length(data.l1.epigraph) && all(
        n==0 || count(t->first(t) in original_native,first(signature))==1 &&
        length(first(signature))==2 for (signature,n) in combined_rows) ||
        error("Non-epigraph scalar row introduced")
    all(mosek_bounds(old_task,c,Mosek.getvarbound)==mosek_bounds(new_task,c,Mosek.getvarbound)
        for c in original_native) || error("Historical native variable bounds changed")
    old_psd=JSON.parsefile(joinpath(past.dir,"expected_psd.json"))["expected_blocks"]
    new_psd=JSON.parsefile(joinpath(out,"expected_psd.json"))["expected_blocks"]
    old_psd==new_psd || error("Historical PSD coordinates changed")
    R1B_Q(Mosek.getcfix(old_task))*R1B_Q(R1A_DIVISOR)==R1B_Q(data.original.constant) &&
        Mosek.getcfix(old_task)==Mosek.getcfix(new_task) || error("Original objective offset changed")
    econ=R1B_Q(data.original.constant)
    regularized=R1B_Q(Mosek.getcfix(new_task))*R1B_Q(R1A_DIVISOR)
    serialized_penalty=zero(R1B_Q)
    coefficients=joinpath(out,"native_economic_and_l1_coefficients.jsonl")
    aux=Dict(z=>v for (v,z) in data.l1.epigraph)
    open(coefficients,"w") do io
        for v in R1.MOI.get(JuMP.backend(model),R1.MOI.ListOfVariableIndices())
            column=new_map[v.value]
            old=get(data.original_coefficient,v,0.0)
            c=Mosek.getcj(new_task,column)
            econ_exact=R1B_Q(old)
            full_exact=R1B_Q(c)*R1B_Q(R1A_DIVISOR)
            full_exact==R1B_Q(get(data.coefficient,v,0.0)) || error("Serialized coefficient differs")
            if haskey(aux,v)
                u=aux[v]
                x=abs(R1B_Q(point[u]))/R1B_Q(plan[u].scale)
            else
                u=v
                x=R1B_Q(point[v])
                R1B_Q(Mosek.getcj(old_task,column))*R1B_Q(R1A_DIVISOR)==econ_exact ||
                    error("Historical original economic coefficient differs")
            end
            econ+=econ_exact*x
            regularized+=full_exact*x
            serialized_penalty+=(full_exact-econ_exact)*x
            SeriesBPlusResultEvidence.jsonline(io,(;jump_index=v.value,native_column=column,
                original_index=u.value,epigraph=haskey(aux,v),native_coefficient=c,
                original_economic_coefficient=old))
        end
    end
    regularized-serialized_penalty==econ || error("Economic reconstruction failed exact rational comparison")
    difference=abs(Float64(econ)-cost_export.economic_components_sum)
    difference<=eps(Float64(econ))*length(data.original.terms) ||
        error("Original cost export does not reconcile to economic objective")
    return merge(native,Dict("scope"=>"T02_R1B_PRODUCTIVE_NATIVE_READBACK","optimizer_calls"=>0,"presolve_calls"=>0,
        "historical_native_receipt_sha256"=>past.receipt_sha256,"original_columns_unchanged"=>length(original_native),
        "original_native_scalar_rows_unchanged"=>sum(values(original_rows)),"original_matrix_blocks_unchanged"=>length(old_psd),
        "original_native_bounds_unchanged"=>length(original_native),"auxiliary_l1_rows"=>extra,
        "auxiliary_l1_columns"=>length(aux),"objective_conditioning"=>conditioning,"effective_settings"=>settings,
        "native_model_content_sha256"=>native_mosek_content_sha(task_path),
        "solver_library_sha256"=>native_sha(dll),"solver_version"=>string(Mosek.getversion()),
        "lp_objective_decomposition_sha256"=>native_sha(coefficients),
        "cost_reconstruction_exact"=>true,"archived_original_cost"=>Float64(econ),
        "archived_serialized_regularized_cost"=>Float64(regularized),
        "archived_serialized_penalty"=>Float64(serialized_penalty),"cost_component_sum_difference"=>difference,
        "cost_export"=>cost_export))
end

function readback_t02_r1b(registration,historical,r1a_terminal,output)
    ispath(output) && error("Preserve existing native readback")
    parent=realpath(dirname(abspath(output)))
    startswith(uppercase(replace(parent,'\\'=>'/')),"E:/") && diskstat(parent).available>=128*2^20 ||
        error("Require E: custody for the native readback")
    _,stream=r1b_archive(r1a_terminal)
    _,point=r1b_saved_duals(stream)
    built,gate=r1a_build(registration)
    mkdir(output)
    report=r1b_readback!(output,built,gate,historical,point)
    report["source_sha256"]=Dict(n=>native_sha(joinpath(@__DIR__,n))
        for n in ("readback_t02_r1b.jl","qualify_t02_r1b.jl","T02R1Transform.jl","RegisteredD24Evidence.jl",
            "SeriesBPlusResultEvidence.jl","probe_registered_d24_native.jl"))
    report["registration_sha256"]=native_sha(registration)
    report["archived_evaluation_point_source_sha256"]=native_sha(stream)
    native_json(joinpath(output,"r1b_native_readback.json"),report)
    return report
end

if abspath(PROGRAM_FILE)==@__FILE__
    length(ARGS)==4 || error("Expected T02_REGISTRATION T02_TERMINAL R1A_TERMINAL OUTPUT_E_DIRECTORY")
    readback_t02_r1b(ARGS...)
end
