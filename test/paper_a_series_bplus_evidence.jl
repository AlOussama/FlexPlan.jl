using Test
using JuMP
import JSON
import JuMP: MOI

include(joinpath(@__DIR__,"..","scripts","paper_a","SeriesBPlusResultEvidence.jl"))

@testset "B+ result evidence without optimization" begin
    @test length(ARGS)==1
    root=realpath(only(ARGS))
    for (name,integer,has_result) in (
            ("continuous",false,true),("mixed_integer",true,true),("no_result",false,false))
        out=mkdir(joinpath(root,name))
        backend=MOI.Utilities.MockOptimizer(MOI.Utilities.Model{Float64}())
        model=direct_model(backend)
        @variable(model,x)
        row=@constraint(model,2*x>=1)
        interval=@constraint(model,0<=2*x<=3)
        cone=@constraint(model,[x,0.0,x] in MOI.PositiveSemidefiniteConeTriangle(2))
        @objective(model,Min,x)
        MOI.set(backend,MOI.TerminationStatus(),has_result ? MOI.OPTIMAL : MOI.TIME_LIMIT)
        MOI.set(backend,MOI.ResultCount(),has_result ? 1 : 0)
        for (attr,value) in ((MOI.RawStatusString(),"FIXTURE"),(MOI.SolveTimeSec(),0.0),
                (MOI.BarrierIterations(),0),(MOI.SimplexIterations(),0),(MOI.NodeCount(),0),
                (MOI.ObjectiveBound(),0.5),(MOI.RelativeGap(),0.0))
            MOI.set(backend,attr,value)
        end
        if has_result
            MOI.set(backend,MOI.PrimalStatus(),MOI.FEASIBLE_POINT)
            MOI.set(backend,MOI.DualStatus(),integer ? MOI.NO_SOLUTION : MOI.FEASIBLE_POINT)
            MOI.set(backend,MOI.VariablePrimal(),index(x),0.5)
            MOI.set(backend,MOI.ObjectiveValue(),0.5)
            if !integer
                MOI.set(backend,MOI.DualObjectiveValue(),0.5)
                MOI.set(backend,MOI.ConstraintDual(),index(row),1e-14)
                MOI.set(backend,MOI.ConstraintDual(),index(interval),0.0)
                MOI.set(backend,MOI.ConstraintDual(),index(cone),[1.0,0.125,2.0])
            end
        end
        args=(;integer,attempt_id=name,route="FIXTURE",objective_divisor=1.0,
            identity=Dict("test_fixture"=>true))
        path=SeriesBPlusResultEvidence.capture!(out,model;args...)
        summary=JSON.parsefile(path)
        @test summary["native_result_count"] == (has_result ? 1 : 0)
        duals=JSON.parse.(readlines(joinpath(out,"native_constraint_dual.jsonl")))
        if !integer && has_result
            @test length(duals)==3
            triangle=only(r for r in duals if r["encoding"]=="MOI_TRIANGLE_COLUMN_MAJOR")
            @test triangle["value"]==[1.0,0.125,2.0]
            @test only(r for r in duals if occursin("GreaterThan",r["family"]))["value"]==1e-14
            @test triangle["original_constraint_id"]===nothing
            originals=JSON.parse.(readlines(joinpath(out,"original_constraint_result.jsonl")))
            scalar=only(r for r in originals if r["sense"]=="GE")
            @test scalar["signed_slack"]==0.0
            @test scalar["mapping"]=="EXACT_DIRECT_FUNCTION_AND_SET"
            @test scalar["dual_original_objective_scale"]==1e-14
            range=only(r for r in originals if r["sense"]=="RANGE")
            @test range["rhs"]==Dict("lower"=>0.0,"upper"=>3.0)
            @test range["signed_slack"]==1.0
        else
            @test isempty(duals)
        end
        @test_throws ErrorException SeriesBPlusResultEvidence.capture!(out,model;args...)
    end
end

@testset "Gurobi LP optional attributes without optimization" begin
    witness=SeriesBPlusResultEvidence
    backend=witness.Gurobi.Optimizer()
    model=direct_model(backend)
    @variable(model,x>=0)
    @objective(model,Min,x)
    @test termination_status(model)==MOI.OPTIMIZE_NOT_CALLED
    gap=witness.native_relative_gap(backend,false,_ -> error("LP must not query MIPGap"))
    @test gap==(;value=nothing,reason="MIP_GAP_NOT_APPLICABLE")
    failed=witness.optional(() -> throw(ErrorException("Gurobi Error 10005: Unable to retrieve attribute ObjBound")))
    @test failed==(;value=nothing,reason="GUROBI_DATA_NOT_AVAILABLE")
    @test_throws ErrorException witness.optional(() -> throw(ErrorException("Gurobi Error 10001: out of memory")))
end

@testset "MOSEK native task row with PSD present, without optimization" begin
    witness=SeriesBPlusResultEvidence
    model=Model(witness.MosekTools.Optimizer)
    @variable(model,x)
    @variable(model,Y[1:2,1:2],PSD)
    row=@constraint(model,2*x>=1)
    MOI.Utilities.attach_optimizer(JuMP.backend(model))
    backend=JuMP.unsafe_backend(model)
    @test witness.Mosek.getnumbarvar(MOI.get(backend,MOI.RawSolver()))==1
    @test termination_status(model)==MOI.OPTIMIZE_NOT_CALLED
    mapped=witness.direct_native_coordinate(model,backend,row,constraint_object(row))
    @test mapped!==nothing && mapped.method=="EXACT_MOSEK_TASK_ROW"
    @test mapped.task_row==1
end
