using CSV, Dates, Gurobi, JSON, JuMP, SHA, PowerModels
import FlexPlan as FP

function sha_file(path)
    open(path, "r") do io
        bytes2hex(sha256(io))
    end
end

function report(stage, value)
    JSON.print(stdout, Dict("stage"=>stage, "value"=>value))
    println()
    flush(stdout)
end

const expected_week = Dict("kind"=>"technical_kw03_2013_v1","source_first"=>313,"source_last"=>480,
    "first"=>"2013-01-14T00:00:00","last"=>"2013-01-20T23:00:00","hours"=>168,
    "operation_factor"=>52,"investment_factor"=>1)

function replace_validator(file, name, edits)
    pin="58af8e217fe0b20a96ec82a55eba853a53d60f58"
    repo=dirname(dirname(pathof(FP)))
    # AP3 diagnostics and the detached device helper are outside this DCP run.
    paths = ["src","Project.toml","Manifest-v1.10.toml",":(exclude)src/FlexPlan.jl",
        ":(exclude)src/core/paper_a_diagnostics.jl",":(exclude)src/core/paper_a_pq_contract.jl",
        ":(exclude)src/core/paper_a_pq_capability.jl"]
    success(Cmd(["git","-C",repo,"diff","--quiet",pin,"--",paths...])) ||
        error("Installed consumer model differs from the pinned model")
    entrypoint = replace(read(pathof(FP),String),"\r\n"=>"\n")
    for line in ("include(\"core/paper_a_pq_contract.jl\")",
        "Base.include(PaperAPQCapability, joinpath(@__DIR__, \"core\", \"paper_a_pq_capability.jl\"))")
        entrypoint = replace(entrypoint,line*"\n"=>"";count=1)
    end
    entrypoint == read(Cmd(["git","-C",repo,"show",pin*":src/FlexPlan.jl"]),String) ||
        error("Installed package entrypoint differs from the pinned runtime")
    raw=read(Cmd(["git","-C",repo,"show",pin*":"*file]),String)
    candidate=match(Regex("(?ms)^function " * name * "\\(.*?^end\\r?\$"),raw).match
    for (old,new) in edits
        length(findall(old,candidate))==1 || error("Nonunique validator anchor: $old")
        candidate=replace(candidate,old=>new;count=1)
    end
    report("validator_executed_sha256",Dict("file"=>file,"function"=>name,"sha256"=>bytes2hex(sha256(candidate))))
    Base.include_string(FP,candidate,joinpath(@__DIR__,basename(file)))
end

function initialize_week_validators()
    replace_validator("src/core/paper_a_full37.jl","_paper_a_validate_full37",(
        "_PAPER_A_FULL37_G2_NUMERIC_SHA" => "\"5fee28dc98c8384c4c4c35edeef29a59210e1f84629428db6ff845036e390939\"",
        "length(snapshots)==8760" => "get(spec,\"technical_week\",nothing)==Main.expected_week && length(snapshots)==168",
        "Full37 requires 8760 snapshots on the 100 MVA case base" => "KW 3 requires 168 snapshots on the 100 MVA case base",
    ))
    replace_validator("src/core/paper_a_owner_scenario.jl","_paper_a_validate_owner_case",(
        "length(temporal)==8760 && dt==1 &&" => "length(temporal)==168 && dt==1 && segment===nothing &&",
        "tryparse(Dates.DateTime,replace(first(temporal)[\"snapshot_id\"],' '=>'T'))==Dates.DateTime(2013,1,1)" =>
        "[replace(time[\"snapshot_id\"],' '=>'T') for time in temporal]==[string(t) for t in Dates.DateTime(2013,1,14):Dates.Hour(1):Dates.DateTime(2013,1,20,23)]",
        "Owner scenario requires the full hourly 2013 chronology" => "KW 3 requires the original 168 hourly snapshot identities",
    ))
end

function run()
    length(ARGS) == 9 || error("usage: CASE CASE_SHA PARENT PARENT_SHA VARIANT QUOTA OUTPUT SEED_DIRECTORY SOLVER_SECONDS")
    case_path, expected_case_sha, scientific_path, expected_scientific_sha = ARGS[1:4]
    sha_file(scientific_path) == expected_scientific_sha || error("scientific case SHA mismatch")
    specs = JSON.parsefile(scientific_path)
    source_dir = dirname(scientific_path)
    for (filename, field) in [("SCENARIO.json", "scenario_sha"), ("SOURCE_MAPPING.json", "source_mapping_sha"),
                              ("ONLINE_SELECTORS.json", "online_selector_sha256"), ("PARAMETERS_AND_MATRICES.json", "parameter_sha")]
        sha_file(joinpath(source_dir, filename)) == specs[field] || error("scientific spec child SHA mismatch: $filename")
    end
    physical = JSON.parsefile(joinpath(source_dir, "PARAMETERS_AND_MATRICES.json"))
    declared = JSON.parsefile(joinpath(dirname(case_path), "case_manifest.json"))["full37_specification"]
    for (emitted, requested) in (("scenario_sha256", "scenario_sha"), ("source_mapping_sha256", "source_mapping_sha"),
                                  ("online_selector_sha256", "online_selector_sha256"), ("parameter_sha256", "parameter_sha"),
                                  ("phs_mode_sha256", "phs_mode_sha"))
        declared[emitted] == specs[requested] || error("binding mismatch: $emitted")
    end
    declared["case_manifest_sha256"] == expected_scientific_sha || error("unregistered scientific case")
    declared["dispatch_policy"] == "reservoir_no_gscr_oil_coal_minimum_v1" || error("Wrong dispatch policy")
    report("before_AP2_parse", Dict("case_bytes"=>filesize(case_path)))
    data = nothing
    read_stats = @timed data = FP.parse_file(case_path; expected_case_sha256=expected_case_sha)
    report("consumer_read", Dict("wall_s"=>read_stats.time,"allocated_B"=>read_stats.bytes,"hours"=>length(data["nw"])))
    read_stats = nothing
    length(data["nw"]) == 168 || error("not the 168-hour test")
    data["paper_a_extension"]["full37_specification"] == declared || error("AP1 export lost its scientific identity")
    get(declared,"technical_week",nothing)==expected_week || error("KW 3 test scope mismatch")
    variant = declared["variant"]
    variant["formulation"]=="G1" && variant["alpha"]==1 && variant["battery_mode"]=="MIXED" &&
        variant["bess_duration_h"]==4 && variant["bess_gfm_premium"]==0.2 || error("Wrong KW 3 test variant")
    FP.add_dimension!(data, :hour, 168)
    FP.add_dimension!(data, :scenario, Dict(1=>Dict{String,Any}("probability"=>1.)))
    FP.add_dimension!(data, :year, 1; metadata=Dict{String,Any}("scale_factor"=>1.))
    f = FP.GershgorinGSCR()
    assignments = Dict{Tuple{Symbol,Any},FP.AbstractBlockDeviceFormulation}()
    for table in ("gen","storage","ne_storage"), dev in values(get(data["nw"]["1"],table,Dict()))
        haskey(dev,"source_class") || continue
        selector = table != "gen" ? FP.BlockStorageParticipation() :
                   haskey(dev,"paper_a_carrier_uc") ? FP.BlockThermalCommitment() : FP.BlockRenewableParticipation()
        key = (Symbol(table),dev["carrier"])
        if haskey(assignments,key)
            assignments[key] == selector || error("inconsistent selector within carrier")
        end
        assignments[key] = selector
    end
    template = FP.UCGSCRBlockTemplate(assignments,f;storage_cost_policy=:discharge)
    FP.scale_paper_a_costs!(data)
    report("before_AP2_instantiate", Dict("hours"=>length(data["nw"])))
    build_stats = @timed PowerModels.instantiate_model(
        data,PowerModels.DCPPowerModel,
        pm->FP.build_uc_gscr_block_integration(pm;template,relax_block_variables=false,storage_terminal_policy=:none);
        setting=Dict("output"=>Dict("duals"=>true)),ref_extensions=[FP.ref_add_gen!,FP.ref_add_storage!,FP.ref_add_ne_storage!,
                        (r,d)->FP.ref_add_uc_gscr_block!(r,d)])
    oracle = physical["passive_B0"]["artifact"]
    sha_file(oracle["path"]) == oracle["sha256"] || error("passive oracle SHA mismatch")
    passive = JSON.parsefile(oracle["path"])["passive"]
    parse_ratio(x) = begin
        parts = split(x, '/')
        Float64(parse(BigInt, first(parts)) // (length(parts) == 1 ? BigInt(1) : parse(BigInt,last(parts))))
    end
    oracle_matrix = reduce(vcat,permutedims.([[parse_ratio(x) for x in row] for row in passive["B0_exact"]]))
    regional = PowerModels.ref(build_stats.value,1,:paper_a_regional)
    passive["retained"] == regional.retained || error("built passive order mismatch")
    B0_residual = maximum(abs.(oracle_matrix-regional.B0))
    B0_residual < 1e-7 || error("built passive B0 residual exceeds AP3 tolerance")
    model = build_stats.value.model
    sizes = Dict(string(F)*" in "*string(S)=>JuMP.num_constraints(model,F,S) for (F,S) in JuMP.list_of_constraint_types(model))
    report("consumer_model",Dict("wall_s"=>build_stats.time,"allocated_B"=>build_stats.bytes,
           "variables"=>JuMP.num_variables(model),"passive_B0_max_abs_residual_pu"=>B0_residual,"constraints"=>sizes,"scientific_sha"=>expected_scientific_sha,
           "case_sha"=>expected_case_sha,"variant"=>variant,"stage_precedes_solver"=>true))
    GC.gc(true)
    solve_quota(build_stats.value,expected_case_sha,expected_scientific_sha,B0_residual)
end

const quota_carriers=("onwind","offwind-ac","offwind-dc","solar")

function source_file(path,expected)
    sha_file(path)==expected || error("Source hash mismatch: $path")
    return path
end

function renewable_inputs()
    raw=get(ENV,"PAPER_A_NATIVE_CSV","D:/Projekte/Code/pypsatomatpowerx/data/elec_s_37_csv")
    native=source_file(joinpath(raw,"generators.csv"),"20441d5bd67103b90838e728affa0da332e5112dcce532c8119eb5e50116abb8")
    profile=source_file(joinpath(raw,"generators-p_max_pu.csv"),"45336cff93e75ffc9a1a5aae2bc3e8ad8f7054b2f8bcb267d25607c73cc45f46")
    timeline=source_file(joinpath(raw,"snapshots.csv"),"1dbf7e7d9522f6e43223b21a9e3a4a9a1c9314ef4866897a632c26512d95ddd4")
    bridge=source_file(get(ENV,"PAPER_A_COST_BRIDGE","E:/ResearchResults/FlexPlan_UC_GSCR/DEV01_20261109_01/public-cost/paper_a_2040_cost_bridge_candidate.csv"),
        "ec344ecd4c191595b054f5d66474b82f8079069ee6fa2ef0c7e1223de436d8e5")
    tar=Dict(String(row.technology)=>row for row in CSV.File(bridge))
    prof=CSV.File(profile;select=(i,n)->i==1 || endswith(String(n)," onwind") || endswith(String(n)," solar"))
    dates=CSV.File(timeline)
    ids=Set(String(r.name) for r in CSV.File(native) if r.carrier in ("onwind","solar"))
    profiles=Dict(String(col)=>getproperty(prof,col)[313:480] for col in propertynames(prof) if String(col) in ids)
    profile_indices=getproperty(prof,first(propertynames(prof)))
    snapshot_col=getproperty(dates,first(propertynames(dates)))
    time_col=:snapshot
    stamps=String[replace(string(getproperty(dates,time_col)[i]),'T'=>' ') for i in 313:480]
    all(i->profile_indices[i]==snapshot_col[i],313:480) || error("Native profile keys differ")
    assets=filter(a->String(a.name) in keys(profiles),collect(CSV.File(native)))
    length(profiles)==length(assets)==74 || error("Profile roster")
    all(a->a.p_nom_extendable==true && 0<=a.p_nom<=a.p_nom_max<Inf,assets) || error("Native cap")
    all(p->all(x->0<=x<=nextfloat(1.),p),values(profiles)) || error("Native availability")
    return (;tar,profiles,assets,stamps,source_hashes=Dict(basename(f)=>sha_file(f) for f in (native,profile,timeline,bridge)))
end

function solve_quota(pm,case_sha,parent_sha,b0)
    input=renewable_inputs()
    input.stamps==[t["snapshot_id"] for t in pm.data["paper_a_temporal"]] || error("Native timeline differs")
    model=pm.model
    fp=PowerModels
    buses=Dict(String(b["name"])=>i for (i,b) in fp.ref(pm,1,:bus))
    cap,inc,quota=JuMP.AffExpr(0.),JuMP.AffExpr(0.),JuMP.AffExpr(0.)
    projects=NamedTuple[]
    kcl_sources=Dict{Tuple{Int,Int},Vector{JuMP.VariableRef}}()
    coeffs=Dict{Tuple{Int,String},Vector{Tuple{Float64,JuMP.VariableRef}}}()
    base=pm.data["baseMVA"]
    for asset in input.assets
        carrier=String(asset.carrier)
        carrier in ("solar","onwind") || continue
        name,bus=String(asset.name),String(asset.bus)
        haskey(input.profiles,name) || continue
        exist,limit=Float64(asset.p_nom),Float64(asset.p_nom_max)
        asset.p_nom_extendable && isfinite(limit) && limit>=exist>=0 || error("Invalid native cap: $name")
        availability=Float64.(input.profiles[name])
        all(p->0<=p<=nextfloat(1.),availability) || error("Invalid availability")
        map!(p->min(p,1.),availability,availability)
        price=input.tar[carrier]
        price.cost_year==2040 && price.currency_base=="EUR2025" && price.capacity_basis=="MW" ||
            error("Investment cost basis mismatch")
        installed=JuMP.@variable(model,lower_bound=0.,upper_bound=limit-exist,base_name="add_MW[$name]")
        JuMP.add_to_expression!(cap,price.cost_inv_per_mw,installed)
        gen=JuMP.@variable(model,[t=1:168],lower_bound=0.,base_name="new_gen_pu[$name]")
        push!(projects,(;name,bus,carrier,exist,limit,availability,price,installed,gen))
        for t in 1:168
            JuMP.@constraint(model,gen[t]<=availability[t]/base*installed)
            JuMP.add_to_expression!(inc,price.marginal_cost_EUR_per_MWh*base,gen[t])
            JuMP.add_to_expression!(quota,base,gen[t])
            push!(get!(kcl_sources,(t,buses[bus]),JuMP.VariableRef[]),gen[t])
            region=fp.ref(pm,t,:paper_a_regional).bus_to_region[bus]
            alpha=FP._uc_gscr_g_min(pm,t)
            push!(get!(coeffs,(t,region),Tuple{Float64,JuMP.VariableRef}[]),(-alpha*availability[t]/base,installed))
        end
    end
    length(projects)==74 || error("Wind/PV native candidate count changed")
    for ((t,bus),vars) in kcl_sources
        constr=fp.sol(pm,t,:bus,bus)[:lam_kcl_r]
        obj=JuMP.constraint_object(constr)
        obj.set isa JuMP.MOI.EqualTo || error("Not a nodal balance")
        refs=fp.ref(pm,t)
        existing=first(refs[:bus_gens][bus],min(1,length(refs[:bus_gens][bus])))
        if !isempty(existing)
            JuMP.normalized_coefficient(constr,fp.var(pm,t,:pg,only(existing)))==-1 ||
                error("Unexpected sign in existing nodal generation")
        end
        for v in vars
            JuMP.set_normalized_coefficient(constr,v,-1.)
        end
    end
    for ((t,region),terms) in coeffs
        row=fp.con(pm,t)[:gscr_gershgorin_sufficient][region]
        for (coef,v) in terms
            JuMP.set_normalized_coefficient(row,v,coef)
        end
    end
    demand=0.0
    for t in 1:168
        pm.data["paper_a_temporal"][t]["delta_t_h"]==1 || error("Nonhourly case")
        demand+=sum(l["pd"]*base for l in values(fp.ref(pm,t,:load));init=0.)
        for (id,dev) in fp.ref(pm,t,:gen)
            dev["carrier"] in quota_carriers || continue
            JuMP.add_to_expression!(quota,base,fp.var(pm,t,:pg,id))
        end
    end
    gscr_rows=[row for t in 1:168 for row in values(fp.con(pm,t)[:gscr_gershgorin_sufficient])]
    length(gscr_rows)==6216 || error("Unexpected G1 row count")
    margins=[let obj=JuMP.constraint_object(row); obj.func-obj.set.lower; end for row in gscr_rows]
    removed=0
    if ARGS[5]=="without_gscr"
        foreach(c->JuMP.delete(model,c),gscr_rows)
        all(c->!JuMP.is_valid(model,c),gscr_rows) || error("G1 row removal failed")
        removed=length(gscr_rows)
    else
        ARGS[5]=="with_gscr" || error("Unknown variant")
    end
    minimum_generation=JuMP.@constraint(model,quota>=0.5*demand)
    investment=FP.calc_uc_gscr_block_investment_cost(pm)+cap
    events=FP.calc_uc_gscr_block_startup_shutdown_cost(pm)
    gen=sum(FP.calc_gen_cost(pm,t) for t in 1:168)+inc
    storage=sum(FP._paper_a_storage_operation_cost(pm,t) for t in 1:168)
    operation=gen+storage+events
    JuMP.@objective(model,Min,investment+52*operation)
    JuMP.set_optimizer(model,Gurobi.Optimizer)
    with_gscr=ARGS[5]=="with_gscr"
    for (key,val) in (("Threads",3),("Seed",1),("Method",2),("MIPFocus",1),
         ("TimeLimit",parse(Float64,ARGS[9])),("NoRelHeurTime",180.),("MIPGap",0.005),("Cuts",with_gscr ? 0 : -1),("Heuristics",with_gscr ? 0.35 : 0.05),("RINS",with_gscr ? 5 : -1),("NodefileStart",0.5),
         ("NodefileDir",ARGS[7]))
        JuMP.set_optimizer_attribute(model,key,val)
    end
    for x in JuMP.all_variables(model)
        JuMP.set_start_value(x,nothing)
    end
    pct=parse(Int,ARGS[6])
    pct in (50,60,70) || error("Unsupported quota")
    out=abspath(ARGS[7])
    startswith(uppercase(out),"E:") && isdir(out) || error("Output must be a prepared E: directory")
    isfile(joinpath(out,"run_summary.json")) && error("Output already exists")
    JuMP.set_normalized_rhs(minimum_generation,pct/100*demand)
    JuMP.set_optimizer_attribute(model,"LogFile",joinpath(out,"gurobi.log"))
    report("quota_solve_start",Dict("pct"=>pct,"load_MWh"=>demand,"min_MWh"=>pct/100*demand))
    seed=prepare_start!(pm,minimum_generation,quota,ARGS[8])
    JuMP.optimize!(model)
    result=Dict{String,Any}("quota_pct"=>pct,"solver_time_limit_s"=>parse(Float64,ARGS[9]),"case_sha256"=>case_sha,"parent_sha256"=>parent_sha,
        "gscr"=>ARGS[5],"gscr_rows_removed"=>removed,"annualization_factor"=>52,"annual_load_MWh"=>52*demand,
        "load_MWh"=>demand,"status"=>string(JuMP.termination_status(model)),"primal_status"=>string(JuMP.primal_status(model)),
        "result_count"=>JuMP.result_count(model),"best_bound_EUR2025"=>JuMP.objective_bound(model),
        "solve_time_s"=>JuMP.solve_time(model),"wind_candidates"=>count(p->p.carrier=="onwind",projects),
        "solar_candidates"=>count(p->p.carrier=="solar",projects),"B0_residual_pu"=>b0,
        "source_sha256"=>input.source_hashes,"warm_start"=>seed,
        "operation_factor"=>52,"investment_factor"=>1)
    if JuMP.has_values(model)
        val=JuMP.value
        obj,capex,opex=JuMP.objective_value(model),val(investment),val(operation)
        save_integer_schedule(pm,out)
        merge!(result,Dict("objective_EUR2025"=>obj,"relative_gap"=>JuMP.relative_gap(model),
            "annualized_capex_EUR2025"=>capex,"weekly_opex_EUR2025"=>opex,
            "scaled_opex_EUR2025"=>52*opex,"annualized_renewables_capex_EUR2025"=>val(cap),
            "weighted_objective_residual_EUR2025"=>abs(obj-capex-52*opex),
            "wind_pv_MWh"=>val(quota),"wind_pv_actual_pct"=>100*val(quota)/demand))
        save_summary(out,result)
        vref=fp.var(pm,1,:n_block)
        ek=[(;carrier=fp.ref(pm,1,key...)["carrier"],name=fp.ref(pm,1,key...)["name"],
            new_blocks=round(Int,val(vref[key]))-Int(fp.ref(pm,1,key...)["n0"]),
            block_MW=fp.ref(pm,1,key...)["p_block_max_MW"]) for key in axes(vref,1)]
        CSV.write(joinpath(out,"block_expansion.csv"),ek)
        CSV.write(joinpath(out,"renewable_expansion.csv"),
            [(;p.name,p.bus,p.carrier,existing_MW=p.exist,native_cap_MW=p.limit,added_MW=val(p.installed),
               generation_MWh=base*sum(val,p.gen),annualized_capex_EUR2025=val(p.installed)*p.price.cost_inv_per_mw) for p in projects])
        fill_dispatch(pm,projects,base,out)
        gscr=val.(margins)
        result["minimum_gscr_slack_pu"]=minimum(gscr)
        result["negative_gscr_rows"]=count(<(-1e-6),gscr)
        result["annual_wind_pv_MWh"]=52*val(quota)
        result["max_primal_feasibility_violation_model_units"]=maximum(values(JuMP.primal_feasibility_report(model;atol=0.)),init=0.)
    end
    save_summary(out,result)
    report("quota_result",result)
end

save_summary(out,result)=open(io->JSON.print(io,result,2),joinpath(out,"run_summary.json"),"w")

function integer_entries(pm)
    var=PowerModels.var
    out=Dict{Tuple{Int,String,Symbol,Int},JuMP.VariableRef}()
    installed=var(pm,1,:n_block)
    for (table,id) in axes(installed,1)
        out[(0,"n_block",table,id)]=installed[(table,id)]
    end
    for t in 1:168, family in (:na_block,:su_block,:sd_block,:paper_a_strength_blocks,:paper_a_pump_blocks)
        arr=var(pm,t,family)
        for (table,id) in (arr isa AbstractDict ? keys(arr) : axes(arr,1))
            out[(t,string(family),table,id)]=arr[(table,id)]
        end
    end
    length(out)==count(JuMP.is_integer,JuMP.all_variables(pm.model)) || error("Integer schedule incomplete")
    return out
end

function save_integer_schedule(pm,out)
    entries=sort!(collect(integer_entries(pm));by=first)
    values=[(;t,family,table,id,count=JuMP.value(v)) for ((t,family,table,id),v) in entries]
    maximum(abs(x.count-round(x.count)) for x in values) <= 1e-5 || error("Integer residual exceeds tolerance")
    CSV.write(joinpath(out,"integer_schedule.csv"),values)
end

function read_reference_schedule(pm,root,entries)
    dispatch=Dict((r.timestamp,Symbol(r.table),r.id)=>r for r in
        CSV.File(joinpath(root,"gurobi_feas_dispatch.csv");types=Dict(:timestamp=>String)))
    installed=Dict((Symbol(r.table),r.id)=>r.installed_blocks for r in CSV.File(joinpath(root,"gurobi_feas_expansion.csv")))
    cols=Dict("na_block"=>:active_blocks,"su_block"=>:startup_blocks,"sd_block"=>:shutdown_blocks,
              "paper_a_strength_blocks"=>:gscr_strength_blocks)
    counts=Dict{JuMP.VariableRef,Float64}()
    for ((t,family,table,id),v) in entries
        if t==0
            counts[v]=installed[(table,id)]
            continue
        end
        timestamp=pm.data["paper_a_temporal"][t]["snapshot_id"]
        row=dispatch[(timestamp,table,id)]
        if family=="paper_a_pump_blocks"
            d=PowerModels.ref(pm,t,table,id)
            cap=-d["paper_a_storage_unit"]["p_min_pu"]*d["p_block_max_MW"]
            counts[v]=row.charge_MW<=1e-7 ? 0 : ceil(row.charge_MW/cap-1e-7)
        else
            counts[v]=getproperty(row,cols[family])
        end
    end
    counts
end

function prepare_start!(pm,quota_row,quota,seed)
    model=pm.model
    entries=integer_entries(pm)
    dispatch_sha=sha_file(joinpath(seed,"gurobi_feas_dispatch.csv"))
    expansion_sha=sha_file(joinpath(seed,"gurobi_feas_expansion.csv"))
    dispatch_sha=="614b8e46e76846622f3640bb5a6951497719e5b2f8dcc4ab03760c22b99d9209" &&
        expansion_sha=="dd2bbfd948631071997d6ccba87b3db2c9b18d02d4f7cc6e038434d9b6dfb628" ||
        error("Start schedule differs from the original KW-3 witness")
    counts=read_reference_schedule(pm,seed,entries)
    minimum_generation=JuMP.normalized_rhs(quota_row)
    variables=JuMP.all_variables(model)
    original_sense=JuMP.objective_sense(model)
    original_objective=JuMP.objective_function(model)
    undo=JuMP.fix_discrete_variables(v->counts[v],model)
    with_gscr=ARGS[5]=="with_gscr"
    JuMP.set_optimizer_attribute(model,"TimeLimit",with_gscr ? 420. : 240.)
    JuMP.set_optimizer_attribute(model,"Crossover",0)
    if !with_gscr
        # Match the 50% no-gSCR start procedure.
        JuMP.set_normalized_rhs(quota_row,0.)
        JuMP.@objective(model,Max,quota)
    end
    JuMP.optimize!(model)
    energy=JuMP.has_values(model) ? JuMP.value(quota) : nothing
    candidate=energy!==nothing && energy>=minimum_generation-1e-4 ? JuMP.value.(variables) : nothing
    repair_status=string(JuMP.termination_status(model))
    undo()
    JuMP.set_normalized_rhs(quota_row,minimum_generation)
    JuMP.set_objective(model,original_sense,original_objective)
    JuMP.set_optimizer_attribute(model,"TimeLimit",parse(Float64,ARGS[9]))
    JuMP.set_optimizer_attribute(model,"Crossover",-1)
    if candidate!==nothing
        for (v,x) in zip(variables,candidate)
            JuMP.set_start_value(v,get(counts,v,x))
        end
        JuMP.set_optimizer_attribute(model,"NoRelHeurTime",0.)
    end
    receipt=Dict("source"=>"original_KW03_with_gscr","branch"=>ARGS[5],"repair_feasible"=>candidate!==nothing,
        "repair_status"=>repair_status,"repair_wind_pv_MWh"=>energy,
        "dispatch_sha256"=>dispatch_sha,"expansion_sha256"=>expansion_sha)
    report("warm_start_repair",receipt)
    return receipt
end
function fill_dispatch(pm,projects,base,out)
    rows=NamedTuple[]
    for t in 1:168
        ts=pm.data["paper_a_temporal"][t]["snapshot_id"]
        r=PowerModels.ref(pm,t)
        v=PowerModels.var(pm,t)
        for (id,g) in r[:gen]
            push!(rows,(;ts,carrier=g["carrier"],name=g["name"],new=false,gen_MW=base*JuMP.value(v[:pg][id]),
                charge_MW=0.,discharge_MW=0.))
        end
        for (id,s) in r[:storage]
            push!(rows,(;ts,carrier=s["carrier"],name=s["name"],new=false,gen_MW=0.,
                charge_MW=base*JuMP.value(v[:sc][id]),discharge_MW=base*JuMP.value(v[:sd][id])))
        end
        for p in projects
            push!(rows,(;ts,p.carrier,p.name,new=true,gen_MW=base*JuMP.value(p.gen[t]),charge_MW=0.,discharge_MW=0.))
        end
    end
    CSV.write(joinpath(out,"dispatch.csv"),rows)
end
if ARGS==["inputs"]
    inputs=renewable_inputs()
    report("verified inputs",Dict("profiles"=>length(inputs.assets),"first"=>first(inputs.stamps),"last"=>last(inputs.stamps),"source_sha256"=>inputs.source_hashes))
else
    renewable_inputs()
    initialize_week_validators()
    Base.invokelatest(run)
end