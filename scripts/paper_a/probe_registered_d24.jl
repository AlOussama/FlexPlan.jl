include("build_registered_d24.jl")

function main(args)
    length(args) == 5 || error("Usage: d24 case.json sha native_csv_dir cost_bridge BASE|LOCAL|G0|G1|G2|strength|sensitivity")
    case_path, case_sha, sources, bridge, target = args
    positions = target=="strength" ? [
        (method,alpha,integer,"nominal") for (alpha,integer) in ((1,false),(1,true),(2,false),(3,false))
        for method in ("LOCAL","G0","G1","G2")
    ] : target=="sensitivity" ? [
        (method,1,false,scenario)
        for (scenario,methods) in (("gfm_x_025",("G0","G2")),("incremental_nameplate",("G0","G2")),
            ("gfm_premium_40",("BASE","G0","G2"))) for method in methods
    ] : [(target,1,integer,"nominal") for integer in (false,true)]
    for (method,alpha,integer,scenario) in positions
        println("D24 build ",method," alpha=",alpha," integer=",integer," scenario=",scenario)
        flush(stdout)
        built = build_prepared_d24(case_path,case_sha,sources,bridge,method,alpha,integer;scenario)
        model = built.pm.model
        discrete = count(v -> JuMP.is_integer(v) || JuMP.is_binary(v), JuMP.all_variables(model))
        (discrete>0) == integer || error("D24 explicit variable domain mismatch")
        println(JSON.json(Dict("target"=>method,"model_formulation"=>built.model_formulation,
            "alpha"=>built.alpha,"scenario"=>scenario,"domain"=>integer ? "mixed_integer" : "continuous",
            "variables"=>JuMP.num_variables(model),"discrete_variables"=>discrete,
            "constraint_types"=>Dict(string((f,s))=>JuMP.num_constraints(model,f,s)
                for (f,s) in JuMP.list_of_constraint_types(model)),
            "demand_MWh"=>built.expansion.demand,"case_sha256"=>case_sha,
            "variant_profile_sha256"=>built.profile,"source_hashes"=>built.source_hashes,
            "scenario_delta"=>hasproperty(built,:scenario_delta) ? built.scenario_delta : nothing,
            "status"=>"JUMP_BUILT_NO_SOLVE")))
        flush(stdout)
        built = model = nothing
        GC.gc()
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    main(ARGS)
end
