using Test, JuMP, LinearAlgebra
include(joinpath(@__DIR__,"..","scripts","paper_a","RegisteredD24Replay.jl"))
include(joinpath(@__DIR__,"..","scripts","paper_a","RegisteredD24Comparisons.jl"))
include(joinpath(@__DIR__,"..","scripts","paper_a","RegisteredD24Evidence.jl"))

@testset "D24 original-coordinate negative controls" begin
    m = Model()
    @variable(m, x, Int)
    @variable(m, z >= 0)
    @constraint(m, x + z == 2)
    @constraint(m, Symmetric([x -0.5; -0.5 z]) in PSDCone())
    @objective(m, Min, 3x + z)
    good = RegisteredD24Replay.audit(m,Dict(x=>1.0,z=>1.0))
    @test good.passes
    @test good.objective == 4
    @test any(r->r.kind==:integrality && !r.passes,
        RegisteredD24Replay.audit(m,Dict(x=>0.9,z=>1.1)).rows)
    @test any(r->r.kind==:spectral && !r.passes,
        RegisteredD24Replay.audit(m,Dict(x=>0.0,z=>2.0)).rows)
    @test any(r->r.kind==:row && !r.passes,
        RegisteredD24Replay.audit(m,Dict(x=>1.0,z=>1.001)).rows)
    mktemp() do path, io
        close(io)
        write(path,"variable_index,value\n1,1\n2,1\n")
        @test RegisteredD24Replay.read_point(path,m)==Dict(x=>1.0,z=>1.0)
        write(path,"variable_index,value\n1,1\n")
        @test_throws ErrorException RegisteredD24Replay.read_point(path,m)
        write(path,"variable_index,value\n1,1\n1,1\n2,1\n")
        @test_throws ErrorException RegisteredD24Replay.read_point(path,m)
        write(path,"variable_index,value\n1,1\n2,NaN\n")
        @test_throws ErrorException RegisteredD24Replay.read_point(path,m)
    end
end

@testset "D24 registered cost differences" begin
    endpoint(lo,hi; identity="matched",exact=false) = (;lower=lo,upper=hi,identity,exact)
    compare = RegisteredD24Comparisons.difference
    band = compare(endpoint(9,12),endpoint(10,11))
    @test (band.raw_lower,band.raw_upper)==(-2,2)
    @test band.exact_or_numerical=="NUMERICAL"
    @test compare(endpoint(7,8;exact=true),endpoint(10,11;exact=true)).status=="NEGATIVE_UPPER_CONFLICT"
    @test compare(endpoint(nothing,8),endpoint(10,11)).status=="MISSING_QUALIFIED_ENDPOINT"
    @test_throws ErrorException compare(endpoint(1,2;identity="other"),endpoint(10,11))
end

@testset "D24 dispatched source aggregation" begin
    portfolio = [(;asset_id="wind1",carrier="onwind"),(;asset_id="wind2",carrier="onwind")]
    operation = [(;asset_id="wind1",dispatch_P=3.0,dt=1.0,curtailment=1.0,available_power=4.0,
                   startup=missing,shutdown=missing,online_blocks=2.,credited_strength=missing),
                 (;asset_id="wind2",dispatch_P=5.0,dt=1.0,curtailment=missing,available_power=missing,
                   startup=missing,shutdown=missing,online_blocks=missing,credited_strength=missing)]
    row = only(RegisteredD24Evidence.dispatch_summary(portfolio,operation,"fixture"))
    @test row.generation==8
    @test row.online_block_hours==2
    @test ismissing(row.startup) && ismissing(row.credited_strength_integral)
end
