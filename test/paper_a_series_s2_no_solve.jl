using Test, LinearAlgebra, JuMP
import FlexPlan as FP

@testset "S2 series theorem and policy guard (no optimizer)" begin
    F = [-0.5 -1.0; -1.0 0.75]
    L = copy(F)
    for i in axes(F,1)
        L[i,i] = -sum(F[i,j] for j in axes(F,2) if i!=j)
    end
    @test L == [1.0 -1.0; -1.0 1.0] && L*ones(2)==zeros(2)
    @test !isposdef(Symmetric(L))
    @test L*zeros(2)==zeros(2)
    @test sum(L*[0.1,0.2])==0.0
    d = [0.0,1.0]
    B = L+Diagonal(d)
    @test isposdef(Symmetric(B))
    @test B\[0.5,0.0] == [1.0,0.5]
    @test isposdef(Symmetric(L+Diagonal(reverse(d))))
    @test eigmin(Symmetric(L+Diagonal([0.3,0.7]))) >= eigmin(Symmetric(B))
    sha = repeat("a",64)
    @test FP.SeriesIslandAnchor([["x"],["y"]],[1.0,2.0],[1.0,0.5],sha,sha).delta==[1.0,2.0]
    @test_throws ArgumentError FP.SeriesIslandAnchor([["x"],["x"]],[1.0,2.0],[1.0,0.5],sha,sha)
    @test_throws ArgumentError FP.SeriesIslandAnchor([["x"]],[0.0],[1.0],sha,sha)
    @test_throws ArgumentError FP.SeriesIslandAnchor([["x"]],[1.0],[Inf],sha,sha)
    @test_throws ArgumentError FP.SeriesIslandAnchor([["x"]],[1.0],[1.0],"bad",sha)
    @test_throws ArgumentError FP._paper_a_validate_series_policy(Dict(),FP.SeriesColumnGSCR())
    @test_throws ArgumentError FP._paper_a_validate_series_policy(
        Dict("_paper_a_series_v1"=>true),FP.SeriesColumnGSCR())
end

@testset "S2 original count product and continuous outer (no optimizer)" begin
    model = Model()
    @variable(model,0<=count<=5,Int)
    @variable(model,0<=rho<=1)
    exact = FP._series_vector_product!(model,2.0count+1.0,rho,Dict(count=>5),true)
    @test num_variables(model)==8
    @test length(exact.terms)==4 && exact.terms[rho]==1.0
    @test num_constraints(model,AffExpr,MOI.LessThan{Float64})==7
    outer = Model()
    @variable(outer,0<=n<=5)
    @variable(outer,0<=r<=1)
    z = FP._series_vector_product!(outer,2.0n+1.0,r,Dict(n=>5),false)
    @test z isa VariableRef && num_variables(outer)==3
    @test num_constraints(outer,AffExpr,MOI.LessThan{Float64})==2
    @test num_constraints(outer,AffExpr,MOI.GreaterThan{Float64})==1
    @test all(!is_integer(v) && !is_binary(v) for v in all_variables(outer))
end
