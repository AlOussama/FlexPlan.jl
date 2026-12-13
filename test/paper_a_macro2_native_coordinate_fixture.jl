using Test, JuMP
import Gurobi, MosekTools, Mosek, JSON
using SHA
include(joinpath(@__DIR__,"..","scripts","paper_a","SeriesBPlusResultEvidence.jl"))
const Evidence = SeriesBPlusResultEvidence

affine(terms) = MOI.ScalarAffineFunction([MOI.ScalarAffineTerm(c,v) for (c,v) in terms],0.0)

@testset "Gurobi result coordinates without optimization" begin
    backend = Gurobi.Optimizer()
    MOI.set(backend,MOI.RawOptimizerAttribute("NonConvex"),0)
    MOI.set(backend,MOI.RawOptimizerAttribute("Threads"),1)
    h,u,v = MOI.add_variables(backend,3)
    lb = MOI.add_constraint(backend,h,MOI.GreaterThan(0.0))
    line = MOI.add_constraint(backend,affine([(1.0,u)]),MOI.EqualTo(1.0))
    cone = MOI.add_constraint(backend,MOI.VectorOfVariables([h,u,v]),MOI.SecondOrderCone(3))
    qf = MOI.ScalarQuadraticFunction([MOI.ScalarQuadraticTerm(2.0,v,v)],
        MOI.ScalarAffineTerm{Float64}[],0.0)
    quadratic = MOI.add_constraint(backend,qf,MOI.LessThan(4.0))
    @test Evidence.dual_coordinate(backend,lb) == (kind="column_bound",ordinal=0,index_base=0)
    @test Evidence.dual_coordinate(backend,line) == (kind="linear_row",ordinal=0,index_base=0)
    @test Evidence.dual_coordinate(backend,cone) == (kind="quadratic_row",ordinal=0,index_base=0)
    @test Evidence.dual_coordinate(backend,quadratic) == (kind="quadratic_row",ordinal=1,index_base=0)
    @test Evidence.native_dual_coordinates!(IOBuffer(),backend) == (mapped=4,missing=0)
    @test MOI.get(backend,MOI.TerminationStatus()) == MOI.OPTIMIZE_NOT_CALLED
    @test Evidence.gurobi_c_results(backend,1,MOI.NO_SOLUTION,MOI.NO_SOLUTION).arrays === nothing
end

@testset "MOSEK result coordinates without optimization" begin
    backend = MosekTools.Optimizer()
    model = direct_model(backend)
    v = MOI.add_variable(backend)
    fixed = MOI.add_constraint(backend,v,MOI.EqualTo(1.0))
    bar_vars, bar = MOI.add_constrained_variables(backend,MOI.PositiveSemidefiniteConeTriangle(2))
    line = MOI.add_constraint(backend,affine([(1.0,v),(-1.0,bar_vars[1])]),MOI.EqualTo(0.0))
    @test Evidence.dual_coordinate(backend,fixed) == (kind="column_bound",ordinal=1,index_base=1)
    @test Evidence.dual_coordinate(backend,bar) == (kind="psd_bar",ordinal=1,index_base=1)
    @test Evidence.dual_coordinate(backend,line) == (kind="linear_row",ordinal=1,index_base=1)
    @test Evidence.native_dual_coordinates!(IOBuffer(),backend) == (mapped=3,missing=0)
    @test Mosek.getnumbarvar(backend.task) == 1
    @test MOI.get(backend,MOI.TerminationStatus()) == MOI.OPTIMIZE_NOT_CALLED
    @test Evidence.mosek_c_results(backend,1,MOI.NO_SOLUTION,MOI.NO_SOLUTION).arrays === nothing
    # Attach-only serialization transports coordinates, never a fictional result.
    identity = Dict("fixture"=>"no-solve")
    mktempdir() do directory
        report_path = Evidence.capture!(directory,model;integer=false,attempt_id="SYNTHETIC",
            route="ATTACH_ONLY",objective_divisor=1.0,identity,native_c_coordinates=true)
        report = JSON.parsefile(report_path)
        @test report["termination_status"] == "OPTIMIZE_NOT_CALLED"
        @test report["native_result_count"] == 0 && isempty(report["results"])
        @test report["native_c_coordinates"] == Dict("mapped"=>3,"missing"=>0)
        coordinates = joinpath(directory,report["native_c_coordinate_stream"]["file"])
        @test open(io->bytes2hex(sha256(io)),coordinates) == report["native_c_coordinate_stream"]["sha256"]
    end
end
