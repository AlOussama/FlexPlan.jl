using Test, JuMP, LinearAlgebra
include(joinpath(@__DIR__,"..","scripts","paper_a","RegisteredD24Replay.jl"))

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
