module RegisteredD24Evidence

using CSV, JSON, JuMP
import PowerModels as PM
include("AP3Pipeline.jl")

"""Persist solver-returned original coordinates and cost components for replay.

These are source records. Original feasibility and bound qualification belong
to the independent reviewer. The caller supplies the admitted E: run directory.
"""
function export_point!(directory, built, run_id)
    model = built.pm.model
    JuMP.has_values(model) || throw(ArgumentError("no primal values to export"))
    root = realpath(directory)
    startswith(uppercase(replace(root,'\\'=>'/')),"E:/") ||
        throw(ArgumentError("point records require E: storage"))
    paths = Dict(name => joinpath(root,name)
        for name in ("full_primal.csv","variable_coordinates.csv","physical_point.json","cost.csv"))
    any(ispath,values(paths)) && throw(ArgumentError("point records already exist"))
    variables = JuMP.all_variables(model)
    all(v -> isfinite(JuMP.value(v)),variables) || error("non-finite primal coordinate")
    CSV.write(paths["full_primal.csv"], [
        (; variable_index=JuMP.index(v).value, value=JuMP.value(v),
          lower_bound=JuMP.has_lower_bound(v) ? JuMP.lower_bound(v) : missing,
          upper_bound=JuMP.has_upper_bound(v) ? JuMP.upper_bound(v) : missing,
          fixed_value=JuMP.is_fixed(v) ? JuMP.fix_value(v) : missing,
          is_integer=JuMP.is_integer(v), is_binary=JuMP.is_binary(v)) for v in variables])

    pm = built.pm
    hours = sort!(collect(PM.nw_ids(pm)))
    coordinates = original_coordinates(built)
    point = AP3Pipeline.extract(pm)
    point["run_id"] = run_id
    point["renewable_capacity_MW"] = Dict{String,Float64}()
    for t in hours
        point["snapshots"][string(t)]["renewable_dispatch_MW"] = Dict{String,Float64}()
    end
    for project in built.expansion.projects
        name = project.project.name
        point["renewable_capacity_MW"][name] = JuMP.value(project.installed)
        for t in hours
            point["snapshots"][string(t)]["renewable_dispatch_MW"][name] =
                pm.data["baseMVA"] * JuMP.value(project.dispatch[t])
        end
    end
    CSV.write(paths["variable_coordinates.csv"],coordinates)
    open(io->JSON.print(io,point),paths["physical_point.json"],"w")
    components = built.expansion
    rows = NamedTuple[(;run_id,component="investment",raw_period_cost=missing,weight=1.0,
        weighted_cost=missing,annual_capital=value(components.investment),
        objective_contribution=value(components.investment),point_status="SOLVER_RETURNED_UNQUALIFIED")]
    for (component,cost) in (("generation",components.generation),("storage",components.storage),("events",components.events))
        push!(rows,(;run_id,component,raw_period_cost=value(cost),weight=365.0,
         weighted_cost=365 * value(cost),annual_capital=missing,
         objective_contribution=365 * value(cost),point_status="SOLVER_RETURNED_UNQUALIFIED"))
    end
    CSV.write(paths["cost.csv"],rows)
    return paths
end

function original_coordinates(built)
    pm = built.pm
    hours = sort!(collect(PM.nw_ids(pm)))
    coordinates = NamedTuple[]
    for t in hours, (sym, container) in PM.var(pm,t)
        entries = if container isa JuMP.Containers.DenseAxisArray
            ((repr(k),container[k...]) for k in Iterators.product(axes(container)...))
        elseif container isa AbstractDict || container isa AbstractArray
            ((repr(k),v) for (k,v) in pairs(container))
        else
            ()
        end
        for (key,v) in entries
            v isa JuMP.VariableRef || continue
            push!(coordinates,(;snapshot=t, container=string(sym), coordinate=key,
                variable_index=JuMP.index(v).value))
        end
    end
    for project in built.expansion.projects
        name = project.project.name
        push!(coordinates,(;snapshot=0,container="renewable_capacity",coordinate=name,
            variable_index=JuMP.index(project.installed).value))
        for t in hours
            push!(coordinates,(;snapshot=t,container="renewable_dispatch",coordinate=name,
                variable_index=JuMP.index(project.dispatch[t]).value))
        end
    end
    for (t,certificate) in get(pm.ext,:paper_a_certificates,Dict())
        blocks = certificate.kind=="LOCAL" ? certificate.blocks : [certificate]
        for (block,cert) in enumerate(blocks)
            cert.kind=="G3" || continue
            for (edge,(from,to)) in enumerate(cert.edges), side in 1:2
                push!(coordinates,(;snapshot=t,container="edge_q",coordinate=repr((block,from,to,side)),
                    variable_index=JuMP.index(cert.q[edge,side]).value))
            end
        end
    end
    return sort!(coordinates;by=x->(x.snapshot,x.container,x.coordinate,x.variable_index))
end

end
