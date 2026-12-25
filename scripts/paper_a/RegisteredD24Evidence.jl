module RegisteredD24Evidence

using CSV, JSON, JuMP
import PowerModels as PM
include("AP3Pipeline.jl")
include("RegisteredOriginalCoordinates.jl")
using .RegisteredOriginalCoordinates: original_coordinates

const T02_PRODUCTION_ROOT = "D:/ResearchResults/FlexPlan_UC_GSCR/T02_OPERATIONAL_CLOSEOUT_20261214"
const R1A_PRODUCTION_ROOTS = (
    "D:/<CONTROLLED_LOCAL_CUSTODY_01>",
    "E:/<CONTROLLED_LOCAL_CUSTODY_02>",
)
const R1B_PRODUCTION_ROOTS = (
    "D:/<CONTROLLED_LOCAL_CUSTODY_03>",
    "E:/<CONTROLLED_LOCAL_CUSTODY_04>",
)

r1a_path_key(path) = uppercase(replace(path,'\\'=>'/'))

function t01_primal_export(primal_status, export_point)
    primal_status in (JuMP.MOI.FEASIBLE_POINT,JuMP.MOI.NEARLY_FEASIBLE_POINT) ||
        return (;files=nothing,reason="NO_ORIGINAL_POINT_FOR_RESULT_STATUS")
    return (;files=export_point(),reason=nothing)
end

function t01_cost_reconciliation(economic, physical, offset)
    offset == -21762790566.57935 || error("T01 original objective offset differs")
    all(isfinite,(economic,physical)) || error("T01 original objective or physical components unavailable")
    return (;original_eur2025=economic,physical_components_eur2025=physical,
        offset_in_objective_eur2025=offset,divisor=1,reconciliation_residual_eur2025=economic-physical,
        status="PENDING_INDEPENDENT_ORIGINAL_CHECK")
end

function r1a_production_root(path; resolve=realpath, roots=R1A_PRODUCTION_ROOTS)
    key=r1a_path_key(path)
    key in r1a_path_key.(roots) ||
        throw(ArgumentError("R1A production root is outside the registered D: and E: locations"))
    root=resolve(path)
    r1a_path_key(root)==key || throw(ArgumentError("R1A production root resolves elsewhere"))
    return root
end

function t02_custody_directory(directory)
    root = realpath(T02_PRODUCTION_ROOT)
    upper_path(path) = uppercase(replace(path,'\\'=>'/'))
    resolved = realpath(directory)
    upper_path(root)==upper_path(T02_PRODUCTION_ROOT) &&
        startswith(upper_path(resolved),upper_path(root)*"/") ||
        throw(ArgumentError("T02 output is outside the dedicated D: custody"))
    return resolved
end

"""Persist solver-returned original coordinates and cost components for replay.

These are source records. Original feasibility and bound qualification belong
to the independent reviewer. The caller supplies the admitted run directory.
"""
function export_point!(directory, built, run_id; evaluate=JuMP.value, allow_bplus_d=false,
                       t02_production=false, r1a_root=nothing, r1b_root=nothing,
                       r1b_recovery=false,
                       original_variables=JuMP.all_variables(built.pm.model), t01_original=false,
                       t01_attempt=nothing, t01_result_index=nothing)
    model = built.pm.model
    if t01_original
        get(built,:macro2_route,nothing)==:unscaled_edge && built.pf=="DCP" && built.target=="G0" &&
            built.alpha==2 && !built.integer && built.profile=="51365907275f9506fab0e65715b7547da7450a58b5c8a36b05a8a34130c5f9f9" &&
            !allow_bplus_d && !t02_production && isnothing(r1a_root) && isnothing(r1b_root) ||
            error("T01 original export requires the exact continuous G0 Edge route")
    end
    evaluate!==JuMP.value || JuMP.has_values(model) || throw(ArgumentError("no primal values to export"))
    root = realpath(directory)
    prefix = allow_bplus_d ?
        "D:/<CONTROLLED_LOCAL_CUSTODY_06>/" : "E:/"
    if !isnothing(t01_attempt)
        attempt=realpath(t01_attempt)
        claim=JSON.parsefile(joinpath(attempt,"t01_single_claim.json"))
        t01_original && t01_result_index isa Int && t01_result_index>0 &&
            claim["status"]=="CONSUMED_PREOPTIMIZATION" && claim["attempt_id"]==run_id==basename(attempt) &&
            isfile(joinpath(attempt,"optimizer_entry.json")) &&
            r1a_path_key(root)==r1a_path_key(joinpath(attempt,"original_result_$t01_result_index.pending")) &&
            occursin(r"^D:/<CONTROLLED_LOCAL_CUSTODY_07>"i,r1a_path_key(attempt)) ||
            error("T01 original export must use the exact claimed production result path")
    elseif !isnothing(r1b_root)
        custody=r1a_production_root(r1b_root;roots=R1B_PRODUCTION_ROOTS)
        folder=r1b_recovery ? "T02-R1B-RECOVERY" : "T02-R1B"
        get(built,:macro2_route,nothing)==:island_local_lift &&
            r1a_path_key(root)==r1a_path_key(joinpath(custody,folder)) ||
            throw(ArgumentError("R1B export requires the registered island LOCAL lift attempt"))
    elseif !isnothing(r1a_root)
        custody=r1a_production_root(r1a_root)
        get(built,:macro2_route,nothing)==:island_local_lift &&
            r1a_path_key(root)==r1a_path_key(joinpath(custody,"T02-R1A")) ||
            throw(ArgumentError("R1A point export requires the registered island LOCAL lift attempt"))
    elseif t02_production
        get(built,:macro2_route,nothing)==:island_local_lift ||
            throw(ArgumentError("T02 point export requires the island LOCAL lift"))
        dirname(root)==joinpath(realpath(T02_PRODUCTION_ROOT),"BPLUS_CORE_ATTEMPTS") &&
            basename(root)=="T02" || throw(ArgumentError("T02 point export requires the single attempt directory"))
        t02_custody_directory(root)
    else
        startswith(uppercase(replace(root,'\\'=>'/')),prefix) ||
            throw(ArgumentError("point records are outside the authorized location"))
    end
    paths = Dict(name => joinpath(root,name)
        for name in ("full_primal.csv","variable_coordinates.csv","physical_point.json","cost.csv",
            "asset_plan.csv","operation_hour.csv","dispatch_summary.csv"))
    any(ispath,values(paths)) && throw(ArgumentError("point records already exist"))
    variables = original_variables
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
        if t01_original
            online = pm.ext[:paper_a_online][t]
            cert = pm.ext[:paper_a_certificates][t]
            snap["t01_strength"] = Dict("regions"=>online.regions,"d_pu"=>evaluate.(online.b_src),
                "p_pu"=>evaluate.(online.p_fl),"edges"=>cert.edges,"allocations"=>[
                    [evaluate(cert.q[k,side]) for side in 1:2] for k in eachindex(cert.edges)])
        end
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
    annual_factor = 8760.0 / length(hours)
    rows = NamedTuple[(;run_id,component="investment",raw_period_cost=missing,weight=1.0,
        weighted_cost=missing,annual_capital=evaluate(components.investment),
        objective_contribution=evaluate(components.investment),point_status="SOLVER_RETURNED_UNQUALIFIED")]
    for (component,cost) in (("generation",components.generation),("storage",components.storage),("events",components.events))
        weighted = annual_factor * evaluate(cost)
        push!(rows,(;run_id,component,raw_period_cost=evaluate(cost),weight=annual_factor,
         weighted_cost=weighted,annual_capital=missing,
         objective_contribution=weighted,point_status="SOLVER_RETURNED_UNQUALIFIED"))
    end
    CSV.write(paths["cost.csv"],rows)
    if t01_original
        objective = JuMP.objective_function(model)
        economic = evaluate(objective)
        physical = sum(row.objective_contribution for row in rows)
        check = t01_cost_reconciliation(economic,physical,objective.constant)
        path = joinpath(root,"t01_original_cost_reconciliation.json")
        pending = path*".pending"
        !ispath(path) && !ispath(pending) || error("T01 original cost evidence already exists")
        open(pending,"w") do io
            JSON.print(io,check)
        end
        mv(pending,path;force=false)
        paths[basename(path)] = path
    end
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

end
