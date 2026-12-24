using JuMP, Test
import FlexPlan as FP

@testset "Independent LOCAL constraint construction without a solver" begin
    B = [1.0 -0.5; -0.5 1.0]
    M = [0.25 -0.5; -0.5 0.25]
    for route in (FP.ExactPSDGSCR(), FP.ExactEdgeSOCGSCR())
        model = Model()
        @variable(model, p[1:2] >= 0)
        @variable(model, d[1:2] >= 0)
        affine_B = [B[i,j] + (i == j ? d[i] : 0.0) for i in 1:2, j in 1:2]
        local_spec = FP.LocalRankOneGSCR(route)
        result = FP.add_paper_a_constraints!(model, affine_B, p, M, local_spec; alpha=3.0)
        @test length(result.blocks) == 2
        for (bus, block) in enumerate(result.blocks)
            if block.kind == "G0"
                triangle = constraint_object(block.psd).func
                @test constant(triangle[2]) == -0.5
                rows = triangle[[1, 3]]
            else
                @test block.edges == [(1, 2)]
                rows = block.residue
            end
            for (i, row) in enumerate(rows)
                @test coefficient(row, d[i]) == 1
                @test coefficient(row, p[i]) == (i == bus ? -3 : 0)
                @test iszero(coefficient(row, p[3-i]))
                @test constant(row) == 1
            end
        end
        @test_throws ArgumentError FP.add_paper_a_constraints!(
            model, affine_B, p, M, local_spec; alpha=-1.0)
        zero_exposure = FP.add_paper_a_constraints!(
            Model(), B, [0.0, 0.0], M, local_spec; alpha=1.0)
        @test length(zero_exposure.blocks) == 2
    end
    non_Z = [1.0 0.5; 0.5 1.0]
    @test_throws ArgumentError FP.add_paper_a_constraints!(
        Model(), non_Z, [0.0, 0.0], M, FP.LocalRankOneGSCR(FP.ExactEdgeSOCGSCR()); alpha=1.0)
    @test length(FP.add_paper_a_constraints!(
        Model(), non_Z, [0.0, 0.0], M, FP.LocalRankOneGSCR(FP.ExactPSDGSCR()); alpha=1.0).blocks) == 2
end
