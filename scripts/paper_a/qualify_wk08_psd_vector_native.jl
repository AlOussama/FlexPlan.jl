# Solver-free, WK08 DCP-C G0 and M0-ALL only. No LOCAL or result certification.
include("qualify_wk08_base_native.jl")

const WK08_VECTOR_ROWS = 168 * 37

function wk08_g0_original_triangle!(path,built,index)
    pm = built.pm
    certificates = pm.ext[:paper_a_certificates]
    hours = collect(1:168)
    sort!(collect(keys(certificates))) == hours || error("WK08 G0 hour roster differs")
    column(v) = index.ids[JuMP.index(v).value]
    open(path,"w") do io
        println(io,JSON.json(("WK08-DCP-C-G0-ORIGINAL-TRIANGLE-v1",built.alpha,built.operating_region_order)))
        for t in hours
            c = certificates[t]
            c.kind == "G0" && JuMP.is_valid(pm.model,c.psd) || error("Wrong original G0 block")
            set = JuMP.constraint_object(c.psd).set
            set isa NativeMOI.PositiveSemidefiniteConeTriangle && NativeMOI.side_dimension(set) == 37 ||
                error("WK08 G0 requires an order-37 unscaled original PSD block")
            x = pm.ext[:paper_a_online][t]
            L = PM.ref(pm,t,:paper_a_regional).B0
            x.regions == built.operating_region_order && FP._uc_gscr_g_min(pm,t) == built.alpha ||
                error("WK08 G0 original region/threshold differs")
            matrix = psd_matrix(c)
            for j in 1:37, i in 1:j
                expected = JuMP.AffExpr(L[i,j])
                i == j && (expected += x.b_src[i] - built.alpha*x.p_fl[i])
                JuMP.isequal_canonical(matrix[i,j],expected) ||
                    error("WK08 G0 coefficient mismatch at $t/$i/$j")
                println(io,JSON.json((t,i,j,wk08_expression_record(matrix[i,j],column))))
            end
        end
    end
    length(unique(c.psd for c in values(certificates))) == 168 || error("Shared G0 PSD reference")
    return nothing
end

function wk08_credit_caps(pm,t)
    caps = Dict{JuMP.VariableRef,Int}()
    active = PM.var(pm,t,:na_block)
    for (key,coefficient) in PM.ref(pm,t,:paper_a_coefficients)
        iszero(coefficient.strength) && continue
        dev = PM.ref(pm,t,key...)
        nmax = dev["nmax"]
        isfinite(nmax) && isinteger(nmax) && nmax >= 0 && 0 <= dev["a_conn"] <= 1 ||
            error("WK08 M0 credited source count bound differs at $t/$key")
        count = FP._paper_a_strength_count(pm,t,key,active[key])
        get!(caps,count,Int(nmax)) == nmax || error("Inconsistent source count cap")
    end
    return caps
end

function wk08_m0_scalar_record(row,role,column)
    object = JuMP.constraint_object(row)
    lo,hi = scalar_bounds(object.set)
    constant,terms = wk08_expression_record(object.func,column)
    rhs = object.set isa NativeMOI.LessThan ? hi : lo
    return (role,String(nameof(typeof(object.set))),JuMP.index(row).value,
        wk08_bits(rhs-Float64(object.func.constant)),constant,terms)
end

function wk08_m0_original_outer!(path,built,original,index)
    pm, model = built.pm, built.pm.model
    certificates = pm.ext[:paper_a_certificates]
    hours = collect(1:168)
    sort!(collect(keys(certificates))) == hours || error("WK08 M0 hour roster differs")
    domains = expected_domains(model)
    auxiliary = NamedTuple[]
    rho_vars = Set{JuMP.VariableRef}()
    z_vars = Set{JuMP.VariableRef}()
    excluded = Set{JuMP.ConstraintRef}()
    cells = NamedTuple[]
    for t in hours
        c = certificates[t]
        c.kind == "M0-ALL" && c.route == "MCCORMICK_OUTER" &&
            length(c.rows) == length(c.rho) == 37 || error("Wrong original M0 outer block")
        x = pm.ext[:paper_a_online][t]
        L = PM.ref(pm,t,:paper_a_regional).B0
        x.regions == built.operating_region_order && FP._uc_gscr_g_min(pm,t) == built.alpha ||
            error("WK08 M0 original region/threshold differs")
        caps = wk08_credit_caps(pm,t)
        for (i,region) in enumerate(x.regions)
            rho = c.rho[i]
            domains[rho] == (0.0,1.0,'C') && !(rho in original || rho in rho_vars || rho in z_vars) ||
                error("Invalid or duplicate original M0 burden coordinate")
            push!(rho_vars,rho)
            equality = c.rows[i]
            row = JuMP.constraint_object(equality)
            row.set isa NativeMOI.EqualTo{Float64} && !(equality in excluded) ||
                error("Missing or repeated M0 burden equality")
            base = sum(L[i,j]*c.rho[j] for j in 1:37) - built.alpha*x.p_fl[i]
            product = row.func - row.set.value - base
            only_one = [(v,a) for (a,v) in JuMP.linear_terms(product) if !iszero(a)]
            iszero(product.constant) && length(only_one) == 1 ||
                error("Wrong original M0 equality coefficients at $t/$region")
            z,a = only(only_one)
            a == 1.0 && domains[z] == (0.0,Inf,'C') &&
                !(z in original || z in rho_vars || z in z_vars || z in c.rho) ||
                error("Invalid original M0 nonnegative product auxiliary")
            push!(z_vars,z); push!(excluded,equality)
            d = x.b_src[i]
            isfinite(d.constant) && d.constant >= 0 &&
                all(isfinite(a) && a>=0 && haskey(caps,v) for (a,v) in JuMP.linear_terms(d)) ||
                error("M0 source affine coefficients lack original nonnegative finite bounds")
            exact_cap = Rational{BigInt}(d.constant) +
                sum(Rational{BigInt}(a)*caps[v] for (a,v) in JuMP.linear_terms(d);init=big(0)//big(1))
            cap = Float64(exact_cap,RoundUp)
            isfinite(cap) || error("Original M0 aggregate cap overflow")
            cap_terms = [(index.ids[JuMP.index(v).value],wk08_bits(a),caps[v])
                for (a,v) in JuMP.linear_terms(d) if !iszero(a)]
            sort!(cap_terms;by=first)
            push!(cells,(;t,region,rho,z,d,cap,cap_terms,equality))
            for (v,role) in ((rho,"rho"),(z,"product"))
                push!(auxiliary,(; variable=v, hour=t,region,role))
            end
        end
    end

    linked = Dict(z=>JuMP.ConstraintRef[] for z in z_vars)
    for S in (NativeMOI.LessThan{Float64},NativeMOI.GreaterThan{Float64}),
        row in JuMP.all_constraints(model,JuMP.AffExpr,S)
        obj = JuMP.constraint_object(row)
        for (a,v) in JuMP.linear_terms(obj.func)
            !iszero(a) && haskey(linked,v) && push!(linked[v],row)
        end
    end
    first_aux = length(index.ids)+1
    auxiliary_ids = Dict(a.variable=>i for (i,a) in zip(first_aux:first_aux+length(auxiliary)-1,auxiliary))
    column(v) = haskey(auxiliary_ids,v) ? auxiliary_ids[v] : index.ids[JuMP.index(v).value]
    open(path,"w") do io
        println(io,JSON.json(("WK08-DCP-C-M0-OUTER-ROWS-v2",built.alpha,built.operating_region_order,
            ("hour","region","rho","product","cap","rows"),("column","juMP_index"),
            ("cap_bits","source_constant_bits","source_terms"),("column","coefficient_bits","nmax"),
            ("role","moi_set","juMP_constraint_index","normalized_rhs_bits","lhs_constant_bits","terms"),
            "CAP_EXACT_BINARY64_INPUTS_ROUND_UP")))
        for c in cells
            found = linked[c.z]
            length(found) == 3 || error("M0 must have exactly three explicit product envelope facets")
            expected = [("z_le_d",NativeMOI.LessThan,c.z-c.d),
                ("z_le_cap_rho",NativeMOI.LessThan,c.z-c.cap*c.rho),
                ("z_ge_d_minus_cap_one_minus_rho",NativeMOI.GreaterThan,c.z-c.d+c.cap*(1-c.rho))]
            rows = [wk08_m0_scalar_record(c.equality,"burden",column)]
            for (role,kind,wanted) in expected
                i = findfirst(found) do row
                    object = JuMP.constraint_object(row)
                    bound = object.set isa NativeMOI.LessThan ? object.set.upper : object.set.lower
                    object.set isa kind && JuMP.isequal_canonical(object.func-bound,wanted)
                end
                i === nothing && error("Incorrect original M0 McCormick facet at $(c.t)/$(c.region)")
                row = splice!(found,i)
                row in excluded && error("Shared original M0 facet")
                push!(excluded,row)
                push!(rows,wk08_m0_scalar_record(row,role,column))
            end
            println(io,JSON.json((c.t,c.region,(column(c.rho),JuMP.index(c.rho).value),
                (column(c.z),JuMP.index(c.z).value),(wk08_bits(c.cap),wk08_bits(c.d.constant),c.cap_terms),rows)))
        end
    end
    length(rho_vars) == length(z_vars) == WK08_VECTOR_ROWS &&
        length(excluded) == 4*WK08_VECTOR_ROWS ||
        error("Original M0 burden/product/facet roster differs")
    return (; auxiliary, excluded)
end

function wk08_g0_native_map!(out,index,report)
    report["mapped_original_variables"] == WK08_ORIGINAL_COLUMNS &&
        report["route"] == "unscaled_bar_variables_scalar_equality_links" ||
        error("WK08 G0 did not transmit all original scalar columns using the unscaled BAR route")
    directory = joinpath(out,"native")
    readback = JSON.parsefile(joinpath(directory,"native_psd_readback.json"))
    readback["bar_dimensions"] == fill(37,168) && readback["bar_triplet_count"] == 118104 &&
        readback["native_ACC_count"] == readback["afe_bar_triplet_count"] ==
        readback["bar_objective_triplet_count"] == 0 || error("WK08 G0 reopened native triangle roster differs")
    rows = [(; original_coordinate_index=index.ids[row.jump_index],
        original_jump_index=row.jump_index,native_column_one_based=row.native_column)
        for row in CSV.File(joinpath(directory,"native_columns.csv");types=Int,strict=true)]
    length(rows) == WK08_ORIGINAL_COLUMNS &&
        Set(row.original_jump_index for row in rows) == Set(keys(index.ids)) &&
        Set(row.native_column_one_based for row in rows) == Set(1:WK08_ORIGINAL_COLUMNS) ||
        error("Incomplete WK08 G0 original native coordinate bijection")
    path = joinpath(out,"original_semantic_native_map.csv")
    CSV.write(path,sort!(rows;by=r->r.original_coordinate_index))
    return path
end

function wk08_outer_native_map!(out,index,report,auxiliary)
    by_index = Dict(JuMP.index(x.variable).value=>x for x in auxiliary)
    raw = CSV.File(joinpath(out,"native","native_columns.csv");types=Int,strict=true)
    original, outer = NamedTuple[], NamedTuple[]
    for row in raw
        i = row.jump_index
        if haskey(index.ids,i)
            push!(original,(; original_coordinate_index=index.ids[i],
                original_jump_index=i,native_column_zero_based=row.native_column))
        else
            a = by_index[i]
            push!(outer,(; jump_index=i,native_column_zero_based=row.native_column,a.hour,a.region,a.role))
        end
    end
    bridge_path = joinpath(out,"native","native_interval_projection.json")
    bridges = JSON.parsefile(bridge_path)
    bridge_columns = [Int(row["native_column_zero_based"]) for row in bridges]
    columns = vcat([x.native_column_zero_based for x in original],
        [x.native_column_zero_based for x in outer],bridge_columns)
    length(original) == WK08_ORIGINAL_COLUMNS && length(outer) == length(auxiliary) &&
        length(bridges) == report["native_interval_slacks_exact"] &&
        Set(x.original_jump_index for x in original) == Set(keys(index.ids)) &&
        Set(x.jump_index for x in outer) == Set(keys(by_index)) &&
        allunique(columns) && Set(columns) == Set(0:(length(columns)-1)) ||
        error("Original, McCormick auxiliary, and native interval columns do not partition the LP")
    map_path = joinpath(out,"original_semantic_native_map.csv")
    auxiliary_path = joinpath(out,"m0_auxiliary_native_map.csv")
    CSV.write(map_path,sort!(original;by=x->x.original_coordinate_index))
    CSV.write(auxiliary_path,sort!(outer;by=x->(x.hour,x.region,x.role)))
    return (; map_path,bridge_path,auxiliary_path,interval_count=length(bridges))
end

function qualify_wk08_psd_vector(config)
    consumer = config["consumer_commit"]
    target, alpha = config["target"], config["alpha"]
    target in ("G0","M0-ALL") && alpha isa Integer && !(alpha isa Bool) && alpha in (2,3) ||
        error("WK08 qualifier supports only G0/M0-ALL at alpha 2 or 3")
    is_g0 = target == "G0"
    candidate = "P-Q70-WK08-DCP-C-$target-A$alpha-PSD"
    settings = wk08_json(config["native_settings"])
    settings["candidate_id"] == candidate && settings["consumer_commit"] == consumer &&
        settings["backend"] == (is_g0 ? "mosek" : "gurobi") || error("Current WK08 settings are not bound")
    (; out,account,forecast,resources) = wk08_native_destination(config)
    built = build_registered_wk08_dcp_c(config["parent_case"],config["native_csv"],config["cost_bridge"],target,alpha;
        consumer_commit=consumer,selection_path=config["selection"],qref_path=config["qref"],custody=config["custody"],
        admitted_base=config["admitted_base"],admitted_a2=get(config,"admitted_a2",nothing))
    model = built.pm.model
    coordinates = RegisteredOriginalCoordinates.original_coordinates(built)
    vars = Dict(JuMP.index(v).value=>v for v in JuMP.all_variables(model))
    strength_path = joinpath(out,"original_strength_coefficients.jsonl")
    if is_g0
        index = wk08_semantic_index(coordinates,model)
        wk08_g0_original_triangle!(strength_path,built,index)
        partition = (; auxiliary=NamedTuple[], excluded=Set{JuMP.ConstraintRef}())
    else
        original_variables = Set(vars[a.variable_index] for a in coordinates)
        unmapped = setdiff(Set(values(vars)),original_variables)
        index = wk08_semantic_index(coordinates,model; auxiliary=unmapped)
        partition = wk08_m0_original_outer!(strength_path,built,original_variables,index)
        Set(x.variable for x in partition.auxiliary) == unmapped ||
            error("M0 recovered auxiliaries must cover the non-operating columns")
    end
    aux = Set(x.variable for x in partition.auxiliary)
    push!(resources,wk08_base_resources(account,forecast,"before_canonical_export"))
    original = wk08_operating_coefficients!(out,built,index;excluded_strength_rows=partition.excluded,auxiliary=aux)
    frozen = built.operating
    native_sha(original.aliases) == frozen.projection.aliases_sha256 &&
        native_sha(original.model_path) == frozen.original_operating_coefficients_sha256 &&
        native_sha(original.cost_path) == frozen.projection.cost_sha256 &&
        original.rows == frozen.projection.original_scalar_rows ||
        error("WK08 original operating projection differs from admitted frozen D1 BASE")

    stored = sum(filesize(joinpath(out,name)) for name in readdir(out);init=0)
    push!(resources,wk08_base_resources(account,max(0,forecast-stored),"before_native_export"))
    optimizer = JuMP.optimizer_with_attributes(is_g0 ? MosekTools.Optimizer : Gurobi.Optimizer,settings["attributes"]...)
    divisor = is_g0 ? Float64(settings["objective_divisor"]) : 1.0
    probe = probe_d24_native!(built,joinpath(out,"native");case_sha256=built.parent_case_sha256,
        optimizer,objective_divisor=divisor,retain_interval_map=!is_g0)
    probe.receipt["optimization_performed"] === false &&
        probe.receipt["mapped_scalar_rows"] == original.rows+length(partition.excluded) ||
        error("WK08 native original scalar rows differ")
    evidence = Dict("native_model"=>wk08_evidence(joinpath(out,"native",probe.receipt["native_file"])),
        "original_strength_coefficients"=>wk08_evidence(strength_path),
        "original_semantic_aliases"=>wk08_evidence(original.aliases),
        "canonical_operating_coefficients"=>wk08_evidence(original.model_path),
        "original_cost_coefficients"=>wk08_evidence(original.cost_path))
    if is_g0
        options = Dict(name=>JuMP.get_optimizer_attribute(model,name) for name in keys(settings["attributes"]))
        options == settings["attributes"] || error("WK08 effective MOSEK attributes differ")
        libraries = unique(realpath(path) for path in Libdl.dllist()
            if isfile(path) && occursin(r"^mosek64_.*\.dll$"i,basename(path)))
        length(libraries) == 1 && native_sha(only(libraries)) == settings["solver_library_sha256"] ||
            error("Actual MOSEK library differs from the current settings")
        evidence["coordinate_map"] = wk08_evidence(wk08_g0_native_map!(out,index,probe.receipt))
        evidence["expected_psd"] = wk08_evidence(joinpath(out,"native","expected_psd.json"))
        evidence["native_psd_readback"] = wk08_evidence(joinpath(out,"native","native_psd_readback.json"))
    else
        transport = wk08_verify_native_lp!(out,model,settings,index,original.rows+length(partition.excluded),
            probe.receipt; expected_variables=WK08_ORIGINAL_COLUMNS+length(aux),
            map_columns=(dir,idx,report)->wk08_outer_native_map!(dir,idx,report,partition.auxiliary))
        options = transport.native_options
        evidence["coordinate_map"] = wk08_evidence(transport.mapping.map_path)
        evidence["native_interval_projection"] = wk08_evidence(transport.mapping.bridge_path)
        evidence["outer_auxiliary_coordinate_map"] = wk08_evidence(transport.mapping.auxiliary_path)
    end
    push!(resources,wk08_base_resources(account,0,"after_native_readback"))
    receipt = Dict("status"=>"CURRENT_WK08_NATIVE_TRANSMISSION_ONLY","candidate_id"=>candidate,"target"=>target,
        "stage"=>built.stage,"alpha"=>alpha,"family"=>built.family,"consumer_commit"=>consumer,
        "profile_sha256"=>built.profile,"parent_case_sha256"=>built.parent_case_sha256,"source_hashes"=>built.source_hashes,
        "custody_sha256"=>built.custody_sha256,"frozen_base_consumer_commit"=>frozen.base_consumer,
        "frozen_base_readback_sha256"=>frozen.current_readback_sha256,"base_operating_admission_sha256"=>frozen.admission_sha256,
        "operating_projection_exact_to_frozen_base"=>true,"original_operating_scalar_rows"=>original.rows,
        "original_strength_coefficients_verified"=>true,"columns"=>WK08_ORIGINAL_COLUMNS,
        "auxiliary_columns"=>length(aux),"discrete_columns"=>0,"optimizer_calls"=>0,"native_reopened"=>true,
        "native_attributes"=>options,"native_settings_sha256"=>config["native_settings"]["sha256"],
        "solver_library_sha256"=>settings["solver_library_sha256"],"native_transport"=>probe.receipt,
        "runtime"=>wk08_native_runtime(),"resources"=>resources,"evidence"=>evidence,
        "independent_psd_triangle_review"=>is_g0 ? "REQUIRED" : nothing,
        "true_m0_upper_endpoint_oracle"=>is_g0 ? nothing : "SEPARATE_ORIGINAL_POINT_CHECK_REQUIRED",
        "qualifier_sha256"=>native_sha(@__FILE__),"independent_admission"=>"PENDING")
    native_json(joinpath(out,"current_wk08_native_technical_readback.json"),receipt)
    return receipt
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) == 1 || error("Usage: qualify_wk08_psd_vector_native.jl CONTROLLED_P1_CONFIG.json")
    qualify_wk08_psd_vector(JSON.parsefile(only(ARGS)))
end
