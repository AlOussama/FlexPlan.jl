using Test
include(joinpath(@__DIR__,"..","scripts","paper_a","run_registered_d24.jl"))

function d24_gate_fixture()
    cells = Dict(id=>Dict{String,Any}("disposition"=>"BLOCKED",
        "reason"=>"BLOCKED_MISSING_CONNECTION_EVIDENCE") for id in D24_ORDER)
    cells["D24-C-BASE"] = Dict{String,Any}("disposition"=>D24_READY,"seconds_limit"=>1800,
        "specification"=>Dict("integer"=>false,"target"=>"BASE","build_alpha"=>1,"scenario"=>"nominal"))
    cells["D24-I-BASE"] = Dict{String,Any}("disposition"=>D24_READY,"seconds_limit"=>7200,
        "specification"=>Dict("integer"=>true,"target"=>"BASE","build_alpha"=>1,"scenario"=>"nominal"))
    return Dict("position_order"=>copy(D24_ORDER),"cells"=>cells)
end

@testset "Registered D24 no-solve runner guard" begin
    gate = d24_gate_fixture()
    @test check_d24_register(gate) === nothing
    wrong_order = deepcopy(gate)
    reverse!(wrong_order["position_order"])
    @test_throws ErrorException check_d24_register(wrong_order)
    wrong_exp = deepcopy(gate)
    wrong_exp["cells"]["D24-C-EXP-G0-A1"]["disposition"] = D24_READY
    @test_throws ErrorException check_d24_register(wrong_exp)
    wrong_method = deepcopy(gate)
    wrong_method["cells"]["D24-C-BASE"]["specification"]["target"] = "G0"
    @test_throws ErrorException check_d24_register(wrong_method)
    @test_throws ArgumentError read_d24_freeze("unused","bad","../outside")
    settings = NativeG3Solver.gurobi_options()
    @test check_d24_settings(settings,"gurobi",true,120) === nothing
    @test_throws ErrorException check_d24_settings(settings,"gurobi",true,121)
    settings["Threads"] = 9
    @test_throws ErrorException check_d24_settings(settings,"gurobi",true,120)
    settings["Threads"] = 1
    settings["FeasibilityTol"] = 1e-5
    @test_throws ErrorException check_d24_settings(settings,"gurobi",true,120)
    mktemp() do path, io
        hold = """{"status":"T_FREEZE_HOLD","independent_reviewer":"reviewer"}"""
        write(io,hold)
        close(io)
        @test_throws ErrorException read_d24_freeze(path,"bad","D24-C-BASE")
        @test_throws ErrorException read_d24_freeze(path,bytes2hex(sha256(hold)),"D24-C-BASE")
    end
    mktempdir() do attempts
        @test d24_budget(attempts,"D24-C-BASE",gate)==1800
        @test_throws ErrorException d24_budget(attempts,"D24-I-BASE",gate)
        prior = mkdir(joinpath(attempts,"D24-C-BASE"))
        native_json(joinpath(prior,"attempt.json"),Dict("position"=>"D24-C-BASE","seconds_limit"=>1800))
        @test_throws ErrorException d24_budget(attempts,"D24-C-BASE",gate)
        @test_throws ErrorException d24_budget(attempts,"D24-I-BASE",gate)
        termination = joinpath(prior,"termination.json")
        native_json(termination,Dict("elapsed_s"=>1200))
        @test d24_budget(attempts,"D24-I-BASE",gate)==7200
        gate["cells"]["D24-I-BASE"]["seconds_limit"] = 7201
        @test_throws ErrorException d24_budget(attempts,"D24-I-BASE",gate)
        gate["cells"]["D24-I-BASE"]["seconds_limit"] = 7200
        native_json(termination,Dict("elapsed_s"=>80000))
        @test_throws ErrorException d24_budget(attempts,"D24-I-BASE",gate)
        native_json(termination,Dict("elapsed_s"=>-1))
        @test_throws ErrorException d24_budget(attempts,"D24-I-BASE",gate)
    end
end
