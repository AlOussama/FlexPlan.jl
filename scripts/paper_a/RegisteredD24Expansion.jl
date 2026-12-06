module RegisteredD24Expansion

import FlexPlan as FP
import JuMP
import PowerModels as PM

"""Attach the nominal q70 expansion, common cost objective and deferred strength.

The caller must use the authenticated D24 input and the existing grouped UC,
cyclic storage and DCP builder. This helper does not invoke an optimizer.
"""
function attach!(pm, input;reactive=false)
    hours = sort!(collect(PM.nw_ids(pm)))
    hours == collect(1:24) || throw(ArgumentError("registered D24 hours required"))
    pm.data["baseMVA"] == 100 || throw(ArgumentError("expected 100 MVA case"))
    chronology = pm.data["paper_a_temporal"]
    input.stamps == [row["snapshot_id"] for row in chronology] &&
        all(row -> row["delta_t_h"] == row["event_weight"] == row["dispatch_weight"] == 1,
            chronology) || throw(ArgumentError("D24 timing and weights differ"))
    get(pm.ext, :paper_a_strength_pending, false) === true ||
        throw(ArgumentError("build must defer strength before adding exposure"))
    length(input.projects) == 74 || throw(ArgumentError("D24 project roster differs"))

    model = pm.model
    base = pm.data["baseMVA"]
    buses = Dict(bus["name"] => id for (id, bus) in PM.ref(pm, 1, :bus))
    exposure = Dict(t => Dict(region => JuMP.AffExpr(0.0)
        for region in PM.ref(pm,t,:paper_a_regional).regions) for t in hours)
    quota, operating, capital = (JuMP.AffExpr(0.0) for _ in 1:3)
    projects = map(input.projects) do project
        name = project.name
        bus = buses[project.bus]
        installed = JuMP.@variable(model, lower_bound=0.0,
            upper_bound=project.added_maximum_MW, base_name="added_MW[$name]")
        dispatch = JuMP.@variable(model, [hours], lower_bound=0.0,
            base_name="added_dispatch_pu[$name]")
        reactive_dispatch = reactive ? JuMP.@variable(model,[hours],base_name="added_dispatch_q_pu[$name]") : nothing
        reactive_rows = reactive ? Dict{Int,Tuple{JuMP.ConstraintRef,JuMP.ConstraintRef}}() : nothing
        JuMP.add_to_expression!(capital,project.capex_EUR2025_per_MW_year,installed)
        for t in hours
            available = min(project.availability[t],1.0) / base
            JuMP.@constraint(model, dispatch[t] <= available * installed)
            balance = PM.sol(pm,t,:bus,bus)[:lam_kcl_r]
            JuMP.constraint_object(balance).set isa JuMP.MOI.EqualTo ||
                error("D24 dispatch requires an equality nodal balance")
            generators = PM.ref(pm,t,:bus_gens,bus)
            isempty(generators) ||
                JuMP.normalized_coefficient(balance,PM.var(pm,t,:pg,first(generators))) == -1 ||
                error("D24 native generation sign differs from incremental dispatch")
            JuMP.set_normalized_coefficient(balance,dispatch[t],-1.0)
            if reactive
                q=reactive_dispatch[t]
                limit=0.4*installed/base
                lower=JuMP.@constraint(model,q>=-limit)
                upper=JuMP.@constraint(model,q<=limit)
                reactive_rows[t]=(lower,upper)
                q_balance=PM.sol(pm,t,:bus,bus)[:lam_kcl_i]
                JuMP.constraint_object(q_balance).set isa JuMP.MOI.EqualTo ||
                    error("D24 reactive dispatch requires an equality nodal balance")
                isempty(generators) ||
                    JuMP.normalized_coefficient(q_balance,PM.var(pm,t,:qg,first(generators))) == -1 ||
                    error("D24 native reactive generation sign differs from incremental dispatch")
                JuMP.set_normalized_coefficient(q_balance,q,-1.0)
            end
            region = PM.ref(pm,t,:paper_a_regional).bus_to_region[project.bus]
            JuMP.add_to_expression!(exposure[t][region],available,installed)
            JuMP.add_to_expression!(quota,base,dispatch[t])
            JuMP.add_to_expression!(operating,project.marginal_EUR2025_per_MWh * base,dispatch[t])
        end
        return (;project,installed,dispatch,reactive_dispatch,reactive_rows)
    end
    native_carriers = ("onwind","offwind-ac","offwind-dc","solar")
    demand = sum(load["pd"] * base for t in hours for load in values(PM.ref(pm,t,:load)))
    for t in hours, (id, generator) in PM.ref(pm,t,:gen)
        generator["carrier"] in native_carriers || continue
        JuMP.add_to_expression!(quota,base,PM.var(pm,t,:pg,id))
    end
    quota_row = JuMP.@constraint(model, quota >= 0.70 * demand)
    FP.finalize_paper_a_strength!(pm;additional_gfl=exposure)
    generation = sum(FP.calc_gen_cost(pm,t) for t in hours) + operating
    storage = sum(FP._paper_a_storage_operation_cost(pm,t) for t in hours)
    events = FP.calc_uc_gscr_block_startup_shutdown_cost(pm)
    investment = FP.calc_uc_gscr_block_investment_cost(pm) + capital
    JuMP.@objective(model,Min,investment + 365.0 * (generation + storage + events))
    return (; projects, demand, quota, quota_row, investment, generation, storage, events)
end

end
