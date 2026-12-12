# Solver-free WK08 DCP-C G1 qualification. BASE admission and the paired A2 gate stay external.
include("qualify_wk08_base_native.jl")

function wk08_g1_original_rows!(path, built, index)
    pm = built.pm
    alpha = built.alpha
    hours = sort!(collect(PM.nw_ids(pm)))
    model = pm.model
    column(v) = index.ids[JuMP.index(v).value]
    allowed = (NativeMOI.EqualTo{Float64}, NativeMOI.LessThan{Float64},
        NativeMOI.GreaterThan{Float64}, NativeMOI.Interval{Float64})
    hours == collect(1:168) && alpha in (2,3) && FP._paper_a_series(pm.data) && isempty(strength_blocks(pm)) &&
        all(F <: Union{JuMP.VariableRef,JuMP.AffExpr} && S in allowed
            for (F,S) in JuMP.list_of_constraint_types(model)) ||
        error("WK08 G1 must have 168 affine continuous SERIES_V1 hours")
    regions = built.operating_region_order
    length(regions) == 37 || error("WK08 G1 region count differs")
    rows = Set{JuMP.ConstraintRef}()
    open(path,"w") do io
        println(io,JSON.json(("WK08-DCP-C-G1-ORIGINAL-ROWS-v1",alpha,regions)))
        for t in hours
            attached = PM.con(pm,t,:gscr_gershgorin_sufficient)
            x = pm.ext[:paper_a_online][t]
            FP._uc_gscr_g_min(pm,t) == alpha && x.regions == regions && Set(keys(attached)) == Set(regions) ||
                error("WK08 G1 original threshold or region roster differs at hour $t")
            for (i,region) in enumerate(regions)
                row = attached[region]
                JuMP.is_valid(model,row) && !(row in rows) || error("Invalid or duplicate WK08 G1 row")
                push!(rows,row)
                obj = JuMP.constraint_object(row)
                obj.set isa NativeMOI.GreaterThan{Float64} &&
                    JuMP.isequal_canonical(obj.func-obj.set.lower,x.b_src[i]-alpha*x.p_fl[i]) ||
                    error("WK08 G1 original d-alpha*p coefficients differ at $t/$region")
                println(io,JSON.json((t,region,JuMP.index(row).value,
                    wk08_expression_record(obj.func-obj.set.lower,column))))
            end
        end
    end
    length(rows) == 6216 || error("Incomplete WK08 G1 original rows")
    return rows
end

function qualify_wk08_g1(config)
    consumer = config["consumer_commit"]
    alpha = config["alpha"]
    alpha isa Integer && !(alpha isa Bool) && alpha in (2,3) || error("WK08 G1 alpha must be 2 or 3")
    candidate = "P-Q70-WK08-DCP-C-G1-A$alpha-PSD"
    settings = wk08_json(config["native_settings"])
    settings["candidate_id"] == candidate && settings["consumer_commit"] == consumer &&
        settings["backend"] == "gurobi" || error("Current WK08 G1 native LP settings are not bound")
    (; out,account,forecast,resources) = wk08_native_destination(config)
    built = build_registered_wk08_dcp_c(config["parent_case"],config["native_csv"],config["cost_bridge"],"G1",alpha;
        consumer_commit=consumer,selection_path=config["selection"],qref_path=config["qref"],custody=config["custody"],
        admitted_base=config["admitted_base"],admitted_a2=get(config,"admitted_a2",nothing))
    model = built.pm.model
    index = wk08_semantic_index(RegisteredOriginalCoordinates.original_coordinates(built),model)
    push!(resources,wk08_base_resources(account,forecast,"before_canonical_export"))
    original_strength = joinpath(out,"original_g1_coefficients.jsonl")
    strength = wk08_g1_original_rows!(original_strength,built,index)
    original = wk08_operating_coefficients!(out,built,index;excluded_strength_rows=strength)
    frozen = built.operating
    native_sha(original.aliases) == frozen.projection.aliases_sha256 &&
        native_sha(original.model_path) == frozen.original_operating_coefficients_sha256 &&
        native_sha(original.cost_path) == frozen.projection.cost_sha256 &&
        original.rows == frozen.projection.original_scalar_rows ||
        error("WK08 G1 affine operating projection differs from admitted frozen BASE")

    stored = sum(filesize(joinpath(out,name)) for name in readdir(out);init=0)
    push!(resources,wk08_base_resources(account,max(0,forecast-stored),"before_native_export"))
    optimizer = JuMP.optimizer_with_attributes(Gurobi.Optimizer,settings["attributes"]...)
    probe = probe_d24_native!(built,joinpath(out,"native");case_sha256=built.parent_case_sha256,
        optimizer,objective_divisor=1.0,retain_interval_map=true)
    transport = wk08_verify_native_lp!(out,model,settings,index,original.rows+length(strength),probe.receipt)
    push!(resources,wk08_base_resources(account,0,"after_native_readback"))
    evidence = Dict("coordinate_map"=>wk08_evidence(transport.mapping.map_path),
        "native_model"=>wk08_evidence(joinpath(out,"native",transport.report["native_file"])),
        "native_interval_projection"=>wk08_evidence(transport.mapping.bridge_path),
        "original_strength_coefficients"=>wk08_evidence(original_strength),
        "original_semantic_aliases"=>wk08_evidence(original.aliases),
        "canonical_operating_coefficients"=>wk08_evidence(original.model_path),
        "original_cost_coefficients"=>wk08_evidence(original.cost_path))
    receipt = Dict("status"=>"CURRENT_WK08_G1_NATIVE_TRANSMISSION_ONLY",
        "candidate_id"=>candidate,"stage"=>built.stage,"alpha"=>alpha,"target"=>"G1",
        "family"=>built.family,"consumer_commit"=>consumer,"profile_sha256"=>built.profile,
        "parent_case_sha256"=>built.parent_case_sha256,"source_hashes"=>built.source_hashes,
        "custody_sha256"=>built.custody_sha256,
        "base_operating_admission_sha256"=>frozen.admission_sha256,
        "frozen_base_consumer_commit"=>frozen.base_consumer,"frozen_base_readback_sha256"=>frozen.current_readback_sha256,
        "a2_admission_sha256"=>alpha==3 ? config["admitted_a2"]["sha256"] : nothing,
        "operating_projection_exact_to_frozen_base"=>true,
        "original_operating_scalar_rows"=>original.rows,"strength_rows"=>length(strength),
        "original_strength_coefficients_verified"=>true,"columns"=>WK08_ORIGINAL_COLUMNS,
        "discrete_columns"=>0,"optimizer_calls"=>0,"native_reopened"=>true,
        "native_interval_bridge_columns"=>transport.mapping.interval_count,
        "native_settings_sha256"=>config["native_settings"]["sha256"],
        "native_attributes"=>transport.native_options,"solver_library_sha256"=>settings["solver_library_sha256"],
        "solver_version"=>string(Gurobi._GUROBI_VERSION),"runtime"=>wk08_native_runtime(),
        "qualifier_sha256"=>native_sha(@__FILE__),"base_helper_sha256"=>native_sha(joinpath(@__DIR__,"qualify_wk08_base_native.jl")),
        "probe_source_sha256"=>NATIVE_PROBE_SOURCE_SHA,"resources"=>resources,
        "native_transport"=>transport.report,"evidence"=>evidence,"independent_admission"=>"PENDING")
    native_json(joinpath(out,"current_g1_native_technical_readback.json"),receipt)
    return receipt
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) == 1 || error("Usage: qualify_wk08_g1_native.jl CONTROLLED_P1_CONFIG.json")
    qualify_wk08_g1(JSON.parsefile(only(ARGS)))
end
