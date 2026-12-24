using Test, JuMP, Clarabel, JSON, SHA
import FlexPlan
const TestPQ=FlexPlan.PaperAPQCapability
registry=get(ENV,"PAPER_A_PQ_REGISTRY","")
sidecar=get(ENV,"PAPER_A_PQ_TEST_SIDECAR","")
if !isempty(registry) && !isempty(sidecar)
    id=bytes2hex(SHA.sha256(read(sidecar)))
    caps=TestPQ.load_pq_sidecar(sidecar,id,registry)
@testset "Source-bound device P/Q geometry" begin
    witnesses=[
        [(20,10,1,true),(-20,10,1,true),(20,-10,1,true),(-20,-10,1,true),
         (25,10,1,false),(-25,10,1,false),(25,0,1,true),(-25,0,1,true),(0,0,0,true),(0,1,0,false),(40,20,2,true)],
        [(25,0,1,true),(25,1,1,false),(25,-1,1,false),(20,15,1,true),(20,-10,1,true)],
        [(0,5,1,false),(2.5,5,1,true),(27,0,1,false)],
        [(10,10*tan(acos(.95)),1,true),(10,10*tan(acos(.95))+.05,1,false),(0,1,1,false)]]
    for (cap, cases) in zip(caps,witnesses), (p,q,u,expected) in cases, base in (1,100,250)
        m=Model(Clarabel.Optimizer)
        set_silent(m)
        @variable(m,x)
        @variable(m,y)
        fix(x,p/base)
        fix(y,q/base)
        TestPQ.add_pq_capability_constraints!(m,x,y,u,cap;S_base_MVA=base)
        optimize!(m)
        @test (termination_status(m) in (MOI.OPTIMAL,MOI.ALMOST_OPTIMAL)) == expected
    end
    m=Model()
    @variable(m,p)
    @variable(m,q)
    @variable(m,u,Int)
    TestPQ.add_pq_capability_constraints!(m,p,q,u,caps[3])
    @test is_integer(u)
    @variable(m,continuous)
    @test_throws ArgumentError TestPQ.add_pq_capability_constraints!(m,p,q,continuous,caps[1])
    @test_throws ArgumentError TestPQ.add_pq_capability_constraints!(m,p^2,q,u,caps[1])
    @test_throws ArgumentError TestPQ.add_pq_capability_constraints!(m,p,q,u,caps[1];S_base_MVA=nextfloat(0.))
    @test_throws ArgumentError TestPQ.load_pq_sidecar(sidecar,repeat("0",64),registry)
    raw=JSON.parsefile(sidecar)
    tampered=deepcopy(raw["records"][1])
    tampered["q_linear_halfspaces"][1][3]=0.5
    @test_throws ArgumentError TestPQ.Capability(tampered,registry)
    bad=deepcopy(raw["records"][1]);bad["Srated_block_MVA"]=27.5
    @test_throws ArgumentError TestPQ.Capability(bad,registry)
    sc=deepcopy(raw["records"][2]);sc["carrier"]="SC"
    @test_throws ArgumentError TestPQ.Capability(sc,registry)
    @test_throws ArgumentError TestPQ.add_pq_capability_constraints!(m,p,q,1.5,caps[1])
    @test_throws ArgumentError TestPQ.add_pq_capability_constraints!(m,p,q,2,caps[3])
    other=Model()
    @variable(other,foreign)
    n=num_constraints(m;count_variable_in_set_constraints=true)
    @test_throws JuMP.VariableNotOwned TestPQ.add_pq_capability_constraints!(m,foreign,q,u,caps[1])
    @test num_constraints(m;count_variable_in_set_constraints=true)==n
    @test TestPQ.add_pq_capability_constraints!(m,0,0,0,caps[1]).online===nothing
end
end
