using Test, JuMP, LinearAlgebra, SHA
import FlexPlan as _FP, PowerModels as _PM, HiGHS, Clarabel, Gurobi
const ROOT = "D:/Projekte/Code/FlexPlan_UC_GSCR"
include(joinpath(ROOT,"test/uc_gscr_block_test_utils.jl"))
include(joinpath(ROOT,"test/paper_a_fixtures.jl"))
const MOI = JuMP.MOI
function algebra(m)
    b=JuMP.backend(m)
    rows=Dict{String,Vector{String}}()
    for (F,S) in MOI.get(b,MOI.ListOfConstraintTypesPresent())
        rows[string(F,"/",S)]=sort([string(MOI.get(b,MOI.ConstraintFunction(),i)," in ",MOI.get(b,MOI.ConstraintSet(),i)) for i in MOI.get(b,MOI.ListOfConstraintIndices{F,S}())])
    end
    F=MOI.get(b,MOI.ObjectiveFunctionType())
    return (JuMP.num_variables(m),rows,string(MOI.get(b,MOI.ObjectiveFunction{F}())),MOI.get(b,MOI.ObjectiveSense()))
end
@testset "DCP common-builder regression against pre-AC implementation" begin
    data=_ap2_fixture();_FP.scale_paper_a_costs!(data)
    current=_ap2_model(deepcopy(data));before=algebra(current.model)
    Base.include(_FP,ARGS[1])
    old=_ap2_model(deepcopy(data));after=algebra(old.model)
    @test before==after
    _ap2_solve!(current);_ap2_solve!(old)
    @test JuMP.objective_value(current.model) ≈ JuMP.objective_value(old.model) atol=1e-7
end
# Native backend readback uses a deliberately asymmetric 2x2 affine PSD block
# and a rotated cone; offdiagonal values differ from diagonal values so scaling
# errors cannot disappear in a dimension-only check.
@testset "Small G0 native affine PSD readback" begin
    m=JuMP.Model(JuMP.optimizer_with_attributes(Clarabel.Optimizer,
        "equilibrate_enable"=>false,"presolve_enable"=>false,
        "chordal_decomposition_enable"=>false));JuMP.set_silent(m)
    @variable(m,x);@variable(m,y)
    M=[2x+3 0.375x-1.25;0.375x-1.25 y+4]
    row=@constraint(m,Symmetric(M) in PSDCone())
    @objective(m,Min,x+y)
    JuMP.optimize!(m)
    @test JuMP.termination_status(m)==MOI.OPTIMAL
    native=JuMP.unsafe_backend(m);data=native.solver.data
    # Clarabel consumes svec, with sqrt(2) on offdiagonal coordinates.
    # Read its actual unscaled native A,b, after disabling transformations.
    @test Matrix(data.A) ≈ -[2. 0.;sqrt(2)*.375 0.;0. 1.] atol=1e-15
    @test data.b ≈ [3.,-1.25sqrt(2),4.] atol=1e-15
    @test minimum(eigvals(Symmetric(JuMP.value.(M)))) >= -1e-6
end
@testset "Small G3 native quadratic bridge readback" begin
    m=JuMP.Model(Gurobi.Optimizer);JuMP.set_silent(m)
    @variable(m,u>=0);@variable(m,v>=0)
    row=@constraint(m,[.5u,v,1.25] in RotatedSecondOrderCone())
    @objective(m,Min,u+v)
    JuMP.optimize!(m)
    @test JuMP.termination_status(m)==MOI.OPTIMAL
    native=JuMP.unsafe_backend(m);count=Ref{Cint}(0)
    @test Gurobi.GRBgetintattr(native,"NumQConstrs",count)==0
    @test count[]==1
    nq=Ref{Cint}(0);nl=Ref{Cint}(0)
    @test Gurobi.GRBgetqconstr(native,0,nl,C_NULL,C_NULL,nq,C_NULL,C_NULL,C_NULL)==0
    li=zeros(Cint,nl[]);lv=zeros(nl[]);qi=zeros(Cint,nq[]);qj=similar(qi);qv=zeros(nq[])
    @test Gurobi.GRBgetqconstr(native,0,nl,li,lv,nq,qi,qj,qv)==0
    @test sort(qv)==[-1.,-1.,1.]
    @test JuMP.value(u)*JuMP.value(v)>=1.25^2-1e-6
end
@testset "Original-angle negative control before and after in-place scaling" begin
    m=JuMP.Model();@variable(m,a);@variable(m,b)
    row=@constraint(m,tan(pi/2)*a-b<=0)
    point=v->v==a ? 1e-20 : 0.
    original=JuMP.primal_feasibility_report(point,m;atol=1e-8)
    @test maximum(values(original))>1e-6
    expr=JuMP.constraint_object(row).func
    for (coef,var) in JuMP.linear_terms(expr)
        JuMP.set_normalized_coefficient(row,var,ldexp(coef,-26))
    end
    transformed=JuMP.primal_feasibility_report(point,m;atol=1e-8)
    @test isempty(transformed)
    @test tan(pi/2)*point(a)-point(b)>1e-6
    println("NEGATIVE_CONTROL: scaled feasibility report hides a violated original angle row; original replay remains mandatory")
end
