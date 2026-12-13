using Test, LinearAlgebra, FlexPlan, JuMP

const FP = FlexPlan

@testset "Shared LOCAL island lift without an optimizer" begin
    model = Model()
    @variable(model, d[1:4] >= 0)
    @variable(model, p[1:4] >= 0)
    B = [AffExpr(c) for c in [1.0 -1.0 0.0 0.0; -1.0 1.0 0.0 0.0;
                             0.0 0.0 0.0 0.0; 0.0 0.0 0.0 0.0]] + Diagonal(d)
    M = B - 2Diagonal(p)
    add_lift(B, exposure, islands) = FP.add_paper_a_constraints!(
        model,B,exposure,M,FP.IslandLocalLiftGSCR();alpha=2,islands)
    lift = add_lift(B,p,[[1,2],[3],[4]])
    block = only(lift.blocks)
    tri = constraint_object(block.psd)
    @test MOI.side_dimension(tri.set) == 4
    @test length(tri.func) == 10
    w = only(block.w)
    @test !has_lower_bound(w) && !has_upper_bound(w) && !is_fixed(w)
    for (k,expected) in enumerate([B[1,1],B[1,2],B[2,2],p[1],0.,p[1]/2,0.,p[2],w,p[2]/2])
        @test isequal_canonical(AffExpr(0.0)+tri.func[k],AffExpr(0.0)+expected)
    end
    @test [s.index for s in lift.singletons] == [3,4]
    @test all(isequal_canonical(constraint_object(s.row).func,M[s.index,s.index]) for s in lift.singletons)
    @test value(v->0.0,constraint_object(lift.singletons[1].row).func) == 0
    @test value(v->v==d[4] ? 3.0 : v==p[4] ? 1.0 : 0.0,
        constraint_object(lift.singletons[2].row).func) == 1
    @test value(v->v==p[4] ? 1.0 : 0.0,
        constraint_object(lift.singletons[2].row).func) == -2
    bad = copy(B)
    bad[1,3] = bad[3,1] = AffExpr(-0.25)
    @test_throws ArgumentError add_lift(bad,p,[[1,2],[3],[4]])
    @test_throws ArgumentError add_lift(B,p,[[1,2],[2,4]])
    @test_throws ArgumentError add_lift(B,fill(nextfloat(0.0),4),[[1,2],[3],[4]])
    # A boundary where both original focal tests are singular and W12 cannot be set to zero.
    numeric_B = [4.0 -2.0; -2.0 4.0]
    exposure = [1.5,1.5]
    P = Diagonal(exposure)
    W = [0.75 0.375;0.375 0.75]
    focal(i) = numeric_B - Diagonal([j==i ? 2exposure[j] : 0.0 for j in 1:2])
    @test all(minimum(eigvals(Symmetric(focal(i)))) >= -1e-14 for i in 1:2)
    @test minimum(eigvals(Symmetric([numeric_B P;P W]))) >= -1e-14
    @test minimum(eigvals(Symmetric([numeric_B P;P Diagonal(exposure/2)]))) < 0
    # Source-free singular B: zero exposure admits the canonical zero completion.
    L = [1.0 -1.0; -1.0 1.0]
    @test eigvals(Symmetric(L)) == [0.0,2.0]
    @test minimum(eigvals(Symmetric(L - Diagonal([1.0,0.0])))) < 0
end

@testset "Exact edge cone and lifted dual trace arithmetic" begin
    for (q1,q2,b) in [(2//1,8//1,-4//1),(2//1,7//1,-4//1),(1//1,2//1,-1//1)]
        head,tail,fixed = q1+q2,q1-q2,2b
        @test head >= 0
        @test head^2-tail^2-fixed^2 == 4*(q1*q2-b^2)
    end
    B = [4//1 -2//1;-2//1 4//1]
    exposure = [3//2,3//2]
    P = Diagonal(exposure)
    W = [3//4 3//8;3//8 3//4]
    # A rank-one PSD multiplier with V[:,1]=(-1/2,1/4) and y1=1.
    v = [-1//2,1//4,1//1,0//1]
    Y = v * v'
    X = [B P;P W]
    packed_pairing = sum((i==j ? 1 : 2)*Y[i,j]*X[i,j] for j in 1:4 for i in 1:j)
    @test packed_pairing == tr(Y*X)
    @test 2Y[3,4] == 0
    Q1 = v[1:2]*v[1:2]'
    @test packed_pairing == tr(Q1*(B-Diagonal([2exposure[1],0//1])))
    @test 2Y[1,3]+Y[3,3]/2 == -1//2
    # Invalid free-column stationarity may not be repaired by assigning finite W bounds.
    bad_v = [-1//2,1//4,1//1,1//1]
    bad_Y = bad_v * bad_v'
    @test 2bad_Y[3,4] != 0
end
