using Test, LinearAlgebra
import FlexPlan
const D=FlexPlan.PaperADiagnostics
metric(data,k)=data[k]["value"]
@testset "AP3 diagnostic domain guard delta" begin
    nonz=[2. 1.;1. 2.]
    result=D.evaluate(nonz,[.6,.6],1.;Bmin=Matrix{Float64}(I,2,2))
    @test result["C.M1"]["status"]=="domain_invalid_M_matrix"
    @test metric(result,"C.M1")===nothing
    @test_throws ArgumentError D.evaluate([3. -1.;-1. 3.],[.6,.6],1.;Bmin=[2. -1.;-2. 2.])
    B=[1. -.5;-.5 1.]
    good=D.evaluate(B,[.1,.1],1.;Bmin=[.6 -.5;-.5 .6])
    @test metric(good,"C.M1")==true
    @test metric(good,"C.M1_upper_burden")≈[1.,1.]
    @test D.evaluate(B,[.1,.1],1.)["C.M1"]["status"]=="not_executed_missing_Bmin"
    @test_throws ArgumentError D.evaluate(B,zeros(2),1.;W=[1. Inf;0. 1.])
    A=[2. -1.;-1. 2.]
    oracle=D.evaluate(A,[.4,.6],1.)
    @test metric(oracle,"C.M2_rows")≈metric(oracle,"B.G1_rows")
    weighted=D.evaluate(A,[.4,.6],1.;W=[1. 2.;.25 1.])
    @test metric(weighted,"C.M2_rows")≈[-.6,.3]
    @test_throws ArgumentError D.inverse_updates([2. 0.;1. 2.],zeros(2,2))
    @test_throws ArgumentError D.inverse_updates(A,[0. .2;0. 0.])
    @test_throws ArgumentError D.inverse_updates(A,zeros(3,3))
    @test_throws ArgumentError D.inverse_updates(A,zeros(2,2);order=-1)
    @test_throws ArgumentError D.inverse_updates(A,zeros(2,2);order=1.5)
    for order in (0,2)
        u=D.inverse_updates(A,Diagonal([.1,0.]);order)
        @test u["woodbury_residual"]<1e-12
        @test u["exact_remainder_residual"]<1e-12
        @test u["actual_error"]<=u["remainder_bound"]
        @test !u["one_sided_safety_certified"]
    end
    @test D.inverse_updates(A,3Matrix{Float64}(I,2,2))["remainder_bound"]===nothing
end
