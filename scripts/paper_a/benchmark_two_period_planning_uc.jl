# Synthetic public benchmark. See LICENSE.md for redistribution terms.
import FlexPlan as _FP
import PowerModels as _PM
using JuMP
using Test: @test

include(joinpath(@__DIR__, "..", "..", "test", "uc_gscr_block_test_utils.jl"))
include(joinpath(@__DIR__, "..", "..", "test", "paper_a_fixtures.jl"))

function benchmark_model(strength)
    data = _ap2_fixture(;hours=2, alpha=4.0)
    for snapshot in values(data["nw"])
        snapshot["gen"]["2"]["nmax"] = 4
    end
    _FP.scale_paper_a_costs!(data)
    template = _FP.UCGSCRBlockTemplate(Dict(
        (:gen,"GFL") => _FP.BlockFixedInstalled(),
        (:gen,"SYN") => _FP.BlockThermalCommitment(),
        (:storage,"GFM") => _FP.BlockFixedInstalled(),
    ), strength; paper_a_validation_scope=:synthetic_regression)
    pm = _ap2_model(data; template, relax_block_variables=false,
        storage_terminal_policy=:fixed_initial)
    for t in (1, 2)
        # Keep the fixture's storage energy fixed to isolate the commitment
        # and expansion economics while retaining the modeled GFM credit.
        JuMP.fix(_PM.var(pm,t,:sc,1), 0.0; force=true)
        JuMP.fix(_PM.var(pm,t,:sd,1), 0.0; force=true)
    end
    return pm
end

function benchmark_witness(pm, blocks, expected_objective)
    point = Dict(variable => 0.0 for variable in JuMP.all_variables(pm.model))
    for t in (1, 2)
        point[_PM.var(pm,t,:pg,1)] = (100 - 2.5 * blocks) / 250
        point[_PM.var(pm,t,:pg,2)] = 2.5 * blocks / 250
        point[_PM.var(pm,t,:se,1)] = 75 / 250
        for (key, count) in (((:gen,1),1), ((:gen,2),blocks), ((:storage,1),1))
            point[_PM.var(pm,t,:n_block,key)] = count
            point[_PM.var(pm,t,:na_block,key)] = count
        end
        point[_PM.var(pm,t,:su_block,(:gen,2))] = t == 1 ? blocks : 0
    end
    violations = JuMP.primal_feasibility_report(pm.model, point; atol=1e-8)
    isempty(violations) || error("Analytic witness violates the built model: $violations")
    objective = JuMP.value(v -> point[v], JuMP.objective_function(pm.model))
    isapprox(objective, expected_objective; atol=1e-8, rtol=0) ||
        error("Built objective $objective differs from analytic result $expected_objective")
    return objective
end

function benchmark()
    # Exact arithmetic from the fixture's declared source bases, multipliers
    # and exposures, evaluated independently of the attached SDP constraint.
    # The second bus has no source or exposure. The Schur reduction of
    # [10+margin -10; -10 10] is precisely the first-bus margin.
    margin(n) = 1//10 + (3//4)*n - 4*(8//25)
    feasible = filter(n -> margin(n) >= 0, 0:4)
    feasible == [2,3,4] || error("Unexpected analytic feasible set")
    cost(n) = (25*10)*n + (25*2*2)*n +
        (2*3)*(100 - (5//2)*n + 20*(5//2)*n)
    base_n = 0
    strong_n = argmin(cost, feasible)
    for (label, strength, n) in (("BASE", _FP.NoGSCR(), base_n),
        ("G0", _FP.ExactPSDGSCR(), strong_n))
        pm = benchmark_model(strength)
        objective = benchmark_witness(pm, n, cost(n))
        println("$label installed_SYN=$n starts=$(n),0 objective=$objective")
    end
    println("G0 integer feasible online counts=$feasible")
    return nothing
end

if abspath(PROGRAM_FILE) == @__FILE__
    benchmark()
end
