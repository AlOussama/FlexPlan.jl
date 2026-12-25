using Test
import JSON

const SCRIPTS = joinpath(@__DIR__,"..","scripts","paper_a")
include(joinpath(SCRIPTS,"T01TechnicalContract.jl"))
include(joinpath(SCRIPTS,"SeriesBPlusResultEvidence.jl"))
const Contract = T01TechnicalContract
const Evidence = SeriesBPlusResultEvidence
const MOI = Evidence.MOI

@testset "Synthetic T01 identity and stage controls" begin
    gate = Dict{String,Any}("mode"=>Contract.MODE,"position"=>Contract.POSITION,"route"=>"unscaled_edge",
        "case_sha256"=>Contract.CASE_SHA,"profile_sha256"=>Contract.PROFILE_SHA,
        "powerflow"=>"DCP","target"=>"G0","alpha"=>2,"quota_pct"=>70,"hours"=>24,
        "operator"=>"SERIES_V1","source_row"=>4,"route_instance"=>"R0972","integer"=>false,
        "allow_optimize"=>false,"allow_presolve"=>false,"productive_admission"=>false)
    @test Contract.identity_matches(gate)
    for (name,value) in ("integer"=>true,"powerflow"=>"SOC-WR","target"=>"G1","route"=>"EXACT_PSD",
            "case_sha256"=>repeat("a",64),"profile_sha256"=>repeat("a",64),"alpha"=>3,
            "allow_optimize"=>true,"allow_presolve"=>true,"productive_admission"=>true,
            "attempt_id"=>nothing,"resource_account"=>nothing)
        @test !Contract.identity_matches(merge(gate,Dict(name=>value)))
    end
    F, R = Contract.FLOOR, Contract.RETENTION
    @test Contract.check_headroom(F+10,8,2,R-9,11,11)===nothing
    @test_throws ErrorException Contract.check_headroom(F-1,8,2,0,11,11)
    @test_throws ErrorException Contract.check_headroom(F+9,8,2,0,11,11)
    @test_throws ErrorException Contract.check_headroom(F+10,8,2,R-7,11,11)
    @test_throws ErrorException Contract.check_headroom(F+10,8,2,0,10,11)
    @test_throws ErrorException Contract.check_headroom(F+10,true,2,0,11,11)
    @test Contract.require_ordinals([0,2,1],3)===nothing
    @test_throws ErrorException Contract.require_ordinals([0,1,1],3)
    @test_throws ErrorException Contract.require_ordinals([0,1,3],3)
    @test_throws ErrorException Contract.require_ordinals([0,1],3)
end

@testset "Synthetic Gurobi result availability without optimizer entry" begin
    dims = (;columns=2,linear_rows=3,quadratic_rows=1)
    calls = String[]
    reader = (name,n)->(push!(calls,name); fill(1.0,n))
    ok,no,ray = MOI.FEASIBLE_POINT,MOI.NO_SOLUTION,MOI.INFEASIBILITY_CERTIFICATE
    both = Evidence.t01_native_arrays(reader,dims,1,ok,ok)
    @test Set(calls)==Set(["X","Pi","RC","QCPi"])
    @test both.arrays["Pi"].value==[1.0,1.0,1.0]
    @test both.index_base==0
    empty!(calls)
    @test Evidence.t01_native_arrays(reader,dims,1,ok,no).arrays["Pi"].value===nothing
    @test calls==["X"]
    empty!(calls)
    @test Evidence.t01_native_arrays(reader,dims,1,no,ok).arrays["X"].value===nothing
    @test Set(calls)==Set(["Pi","RC","QCPi"])
    empty!(calls)
    @test Evidence.t01_native_arrays(reader,dims,1,no,no).availability=="NO_AVAILABLE_ARRAYS"
    @test Evidence.t01_native_arrays(reader,dims,2,ok,ok).arrays===nothing
    @test isempty(calls)
    @test Evidence.t01_native_arrays(reader,dims,1,ray,no).arrays["UnbdRay"].value==[1.0,1.0]
    @test Evidence.t01_native_arrays(reader,dims,1,no,ray).arrays["FarkasDual"].expected_count==3
    partial = Evidence.t01_native_arrays(dims,1,ok,ok) do name,n
        name=="Pi" && throw(ErrorException("Gurobi Error 10005: unavailable"))
        name=="RC" && return [1.0]
        name=="QCPi" && return [NaN]
        return fill(1.0,n)
    end
    @test partial.arrays["X"].value==[1.0,1.0]
    @test partial.arrays["Pi"].reason=="GUROBI_DATA_NOT_AVAILABLE"
    @test partial.arrays["RC"].reason=="NATIVE_ARRAY_LENGTH_MISMATCH"
    @test partial.arrays["QCPi"].reason=="NONFINITE_NATIVE_ARRAY"
    failed = Evidence.t01_native_arrays((n,k)->error("synthetic attribute error"),dims,1,ok,no)
    @test failed.arrays["X"].value===nothing
    @test failed.arrays["X"].reason=="NATIVE_ATTRIBUTE_ERROR:ErrorException"
end

@testset "Synthetic atomic persistence, collision and interruption" begin
    mktempdir() do directory
        path = joinpath(directory,"result.json")
        fixture = (;scope="SYNTHETIC_T01_FIXTURE",value=nothing,reason="NO_RESULT")
        @test Evidence.atomic_evidence(path,fixture)==path
        @test JSON.parsefile(path)==Dict("scope"=>fixture.scope,"value"=>nothing,"reason"=>fixture.reason)
        @test !ispath(path*".pending")
        @test_throws ErrorException Evidence.atomic_evidence(path,fixture)
        failure = joinpath(directory,"interrupted.json")
        @test_throws ErrorException Evidence.atomic_evidence(failure,fixture;emit=(io,_)->begin
            write(io,"partial")
            error("synthetic interruption")
        end)
        @test !ispath(failure)
        @test read(failure*".pending",String)=="partial"
        @test_throws ErrorException Evidence.atomic_evidence(failure,fixture)
    end
end
