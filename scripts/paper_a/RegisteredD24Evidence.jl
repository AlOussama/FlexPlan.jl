module RegisteredD24Evidence

using CSV, JSON, JuMP
import PowerModels as PM
include("AP3Pipeline.jl")

"""Persist solver-returned original coordinates and cost components for replay.

These are source records. Original feasibility and bound qualification belong
to the independent reviewer. The caller supplies the admitted run directory.
"""
function export_point!(directory, built, run_id; evaluate=JuMP.value, allow_bplus_d=false)
    model = built.pm.model
    evaluate!==JuMP.value || JuMP.has_values(model) || throw(ArgumentError("no primal values to export"))
    root = realpath(directory)
    prefix = allow_bplus_d ?
        "D:/RESEARCHRESULTS/FLEXPLAN_UC_GSCR/M2A_S3_S4_BPLUS_669D01D_20261205/BPLUS_CORE_ATTEMPTS/" : "E:/"
    startswith(uppercase(replace(root,'\\'=>'/')),prefix) ||
        throw(ArgumentError("point records are outside the authorized location"))
    paths = Dict(name => joinpath(root,name)
        for name in ("full_primal.csv","variable_coordinates.csv","physical_point.json","cost.csv",
            "asset_plan.csv","operation_hour.csv","dispatch_summary.csv"))
    any(ispath,values(paths)) && throw(ArgumentError("point records already exist"))
    variables = JuMP.all_variables(model)
    all(v -> isfinite(evaluate(v)),variables) || error("non-finite primal coordinate")
    CSV.write(paths["full_primal.csv"], [
        (; variable_index=JuMP.index(v).value, value=evaluate(v),
          lower_bound=JuMP.has_lower_bound(v) ? JuMP.lower_bound(v) : missing,
          upper_bound=JuMP.has_upper_bound(v) ? JuMP.upper_bound(v) : missing,
          fixed_value=JuMP.is_fixed(v) ? JuMP.fix_value(v) : missing,
          is_integer=JuMP.is_integer(v), is_binary=JuMP.is_binary(v)) for v in variables])

    pm = built.pm
    hours = sort!(collect(PM.nw_ids(pm)))
    coordinates = original_coordinates(built)
    point = AP3Pipeline.extract(pm;evaluate)
    point["run_id"] = run_id
    point["renewable_capacity_MW"] = Dict{String,Float64}()
    for t in hours
        snap = point["snapshots"][string(t)]
        snap["renewable_dispatch_MW"] = Dict{String,Float64}()
        snap["dcline_flows_MW"] = Dict(string(i)=>[
            pm.data["baseMVA"] * evaluate(PM.var(pm,t,:p_dc,(i,line["f_bus"],line["t_bus"]))),
            pm.data["baseMVA"] * evaluate(PM.var(pm,t,:p_dc,(i,line["t_bus"],line["f_bus"])))]
            for (i,line) in PM.ref(pm,t,:dcline))
    end
    for project in built.expansion.projects
        name = project.project.name
        point["renewable_capacity_MW"][name] = evaluate(project.installed)
        for t in hours
            point["snapshots"][string(t)]["renewable_dispatch_MW"][name] =
                pm.data["baseMVA"] * evaluate(project.dispatch[t])
            if project.reactive_dispatch!==nothing
                snapshot=point["snapshots"][string(t)]
                reactive=get!(snapshot,"renewable_reactive_dispatch_Mvar",Dict{String,Float64}())
                reactive[name]=pm.data["baseMVA"]*evaluate(project.reactive_dispatch[t])
            end
        end
    end
    CSV.write(paths["variable_coordinates.csv"],coordinates)
    open(io->JSON.print(io,point),paths["physical_point.json"],"w")
    components = built.expansion
    rows = NamedTuple[(;run_id,component="investment",raw_period_cost=missing,weight=1.0,
        weighted_cost=missing,annual_capital=evaluate(components.investment),
        objective_contribution=evaluate(components.investment),point_status="SOLVER_RETURNED_UNQUALIFIED")]
    for (component,cost) in (("generation",components.generation),("storage",components.storage),("events",components.events))
        push!(rows,(;run_id,component,raw_period_cost=evaluate(cost),weight=365.0,
         weighted_cost=365 * evaluate(cost),annual_capital=missing,
         objective_contribution=365 * evaluate(cost),point_status="SOLVER_RETURNED_UNQUALIFIED"))
    end
    CSV.write(paths["cost.csv"],rows)
    portfolio,operation = asset_tables(built,point,run_id)
    CSV.write(paths["asset_plan.csv"],portfolio)
    CSV.write(paths["operation_hour.csv"],operation)
    CSV.write(paths["dispatch_summary.csv"],dispatch_summary(portfolio,operation,run_id))
    return paths
end

function dispatch_summary(portfolio, operation, run_id)
    by_carrier = Dict{String,Vector{NamedTuple}}()
    labels = Dict(plan.asset_id=>plan.carrier for plan in portfolio)
    for row in operation
        haskey(labels,row.asset_id) || continue
        push!(get!(by_carrier,labels[row.asset_id],NamedTuple[]),row)
    end
    sum_known(values) = begin
        finite = collect(skipmissing(values))
        isempty(finite) ? missing : sum(finite)
    end
    return [(
        ;run_id,carrier,generation=sum_known(r.dispatch_P*r.dt for r in rows),
        curtailment=sum_known(r.curtailment*r.dt for r in rows),
        available_energy=sum_known(r.available_power*r.dt for r in rows),
        startup=sum_known(r.startup for r in rows),shutdown=sum_known(r.shutdown for r in rows),
        online_hours=missing,
        online_block_hours=sum_known(r.online_blocks*r.dt for r in rows),
        credited_strength_integral=sum_known(r.credited_strength*r.dt for r in rows)
    ) for (carrier,rows) in sort!(collect(by_carrier);by=first)]
end

function asset_tables(built, point, run_id)
    pm = built.pm
    base = pm.data["baseMVA"]
    plans, operations = NamedTuple[],NamedTuple[]
    for t in sort!(collect(PM.nw_ids(pm)))
        snapshot = point["snapshots"][string(t)]
        timestamp = pm.data["paper_a_temporal"][t]["snapshot_id"]
        for (key,record) in sort!(collect(snapshot["assets"]);by=first)
            table_name,raw_id = split(key,':';limit=2)
            table,id = Symbol(table_name),parse(Int,raw_id)
            dev = PM.ref(pm,t,table,id)
            bus_id = PM.ref(pm,t,:bus,dev[table==:gen ? "gen_bus" : "storage_bus"])["name"]
            power_block = get(dev,"p_block_max_MW",missing)
            existing = get(dev,"n0",missing)
            installed = get(record,"installed",missing)
            online = get(record,"online",missing)
            connected_power = installed * power_block * get(dev,"a_conn",missing)
            available_power = connected_power * get(dev,"a_res",missing)
            exposure = get(dev,"source_class",nothing)=="GFL" ? dev["mu_fl"] * power_block * online : missing
            credited_blocks = get(record,"strength_blocks",online)
            credit = get(dev,"source_class",nothing) in ("SYN","GFM") ?
                dev["mu_str"] * dev["b_block"] * credited_blocks : missing
            dispatch = get(record,"dispatch_MW",missing)
            # Curtailment applies to available renewable generation, not storage or UC headroom.
            curtailment = dev["carrier"] in ("onwind","offwind-ac","offwind-dc","solar") ?
                available_power-dispatch : missing
            push!(operations,(;run_id,timestamp,asset_id=key,bus_id,online_blocks=online,
                connected_power,available_power,online_power=online*power_block,exposure,
                credited_power=get(record,"credited_dispatch_MW",missing),credited_strength=credit,
                dispatch_P=dispatch,dispatch_Q=missing,charge=get(record,"charge_MW",missing),
                discharge=table==:gen ? missing : dispatch,SOC=get(record,"energy_MWh",missing),
                curtailment,startup=get(record,"startup",missing),shutdown=get(record,"shutdown",missing),
                flow_from=missing,flow_to=missing,dt=1.0))
            if t==1
                energy_block = table==:gen ? missing : get(dev,"e_block",missing)*base
                added = installed-existing
                push!(plans,(;run_id,asset_id=key,bus_id,carrier=dev["carrier"],
                    control_mode=get(dev,"source_class",missing),installed_blocks=installed,added_blocks=added,
                    existing_power=existing*power_block,added_power=added*power_block,total_power=installed*power_block,
                    existing_energy=existing*energy_block,added_energy=added*energy_block,total_energy=installed*energy_block,
                    point_status="SOLVER_RETURNED_UNQUALIFIED"))
            end
        end
        for (table,field) in ((:branch,"branch_flows_MW"),(:dcline,"dcline_flows_MW"))
            for (id,flow) in sort!(collect(snapshot[field]);by=first)
                branch = PM.ref(pm,t,table,parse(Int,id))
                push!(operations,(;run_id,timestamp,asset_id="$table:$id",
                    bus_id=PM.ref(pm,t,:bus,branch["f_bus"])["name"],online_blocks=missing,
                    connected_power=missing,available_power=missing,online_power=missing,exposure=missing,
                    credited_power=missing,credited_strength=missing,dispatch_P=missing,dispatch_Q=missing,
                    charge=missing,discharge=missing,SOC=missing,curtailment=missing,startup=missing,
                    shutdown=missing,flow_from=flow[1],flow_to=flow[2],dt=1.0))
            end
        end
        for entry in built.expansion.projects
            project = entry.project
            added = point["renewable_capacity_MW"][project.name]
            dispatch = snapshot["renewable_dispatch_MW"][project.name]
            available = project.availability[t]*added
            key = "added_renewable:" * project.name
            push!(operations,(;run_id,timestamp,asset_id=key,bus_id=project.bus,online_blocks=missing,
                connected_power=missing,available_power=available,online_power=missing,exposure=available,
                credited_power=missing,credited_strength=missing,dispatch_P=dispatch,dispatch_Q=missing,
                charge=missing,discharge=missing,SOC=missing,curtailment=available-dispatch,
                startup=missing,shutdown=missing,flow_from=missing,flow_to=missing,dt=1.0))
            t==1 && push!(plans,(;run_id,asset_id=key,bus_id=project.bus,carrier=project.carrier,
                control_mode="GFL",installed_blocks=missing,added_blocks=missing,existing_power=0.0,
                added_power=added,total_power=added,existing_energy=missing,added_energy=missing,
                total_energy=missing,point_status="SOLVER_RETURNED_UNQUALIFIED"))
        end
    end
    return plans,operations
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
            if project.reactive_dispatch!==nothing
                push!(coordinates,(;snapshot=t,container="renewable_reactive_dispatch",coordinate=name,
                    variable_index=JuMP.index(project.reactive_dispatch[t]).value))
            end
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
