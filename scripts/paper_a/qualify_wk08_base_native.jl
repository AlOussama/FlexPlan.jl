# The caller supplies the authorized P1 configuration. Construction and native attach/reopen only.
include("probe_registered_d24_native.jl")
include("build_registered_wk08_dcp_c.jl")
include("RegisteredOriginalCoordinates.jl")
import Libdl

const WK08_BASE_ID = "P-Q70-WK08-DCP-C-BASE-NA-PSD"
const WK08_REDUCED_ACCOUNT = "E:/ResearchResults/FlexPlan_UC_GSCR/M2A_S3_S4_BPLUS_REDUCED_20261211"
const WK08_ORIGINAL_COLUMNS = 311395
const WK08_DISK_FLOOR = 8 * 2^30
const WK08_RETENTION_CAP = 24 * 2^30

function wk08_base_resources(account, reservations, phase)
    historical = "E:/ResearchResults/FlexPlan_UC_GSCR/M2A_S3_S4_BPLUS_669D01D_20261205"
    custody = (account, historical, replace(historical, "E:" => "D:"; count=1))
    retained = sum(filesize(joinpath(directory,name)) for root in custody
        for (directory,_,names) in walkdir(root) for name in names; init=0)
    free = diskstat(account).available
    free >= WK08_DISK_FLOOR + reservations && retained + reservations <= WK08_RETENTION_CAP ||
        error("WK08 disk/retention headroom is insufficient at $phase")
    return (; phase, retained_bytes=retained, available_bytes=free,
        pending_reserved_bytes=reservations, host_free_ram_bytes=Sys.free_memory())
end

function wk08_semantic_index(coordinates, model; auxiliary=())
    aliases = sort!(coordinates;by=x->(x.snapshot,x.container,x.coordinate))
    ids = Dict{Int,Int}()
    seen = Set{Tuple{Int,String,String}}()
    semantic = map(aliases) do x
        address = (x.snapshot,x.container,x.coordinate)
        address in seen && error("Duplicate WK08 original semantic address")
        push!(seen,address)
        sid = get!(ids,x.variable_index) do
            length(ids)+1
        end
        (; coordinate_index=sid, x.snapshot, x.container, x.coordinate)
    end
    model_variables = JuMP.all_variables(model)
    all(v -> JuMP.is_valid(model,v),auxiliary) || error("Unknown WK08 auxiliary variable")
    variables = Set(JuMP.index(v).value for v in model_variables if !(v in auxiliary))
    length(ids) == WK08_ORIGINAL_COLUMNS && Set(keys(ids)) == variables ||
        error("WK08 original semantic index does not cover exactly 311395 distinct JuMP columns")
    return (; ids, semantic)
end

# Ordered arrays and exact binary64 coefficient encodings are portable across consumer/runtime index orders.
function wk08_bits(x)
    isnan(x) && error("Undefined WK08 original coefficient or bound")
    return string(reinterpret(UInt64,Float64(iszero(x) ? 0.0 : x));base=16,pad=16)
end

function wk08_expression_record(expression,column)
    terms,constant = G3Readback.coefficients(expression,column)
    return [wk08_bits(constant), [[i,wk08_bits(a)] for (i,a) in sort!(collect(terms);by=first)]]
end

function wk08_operating_coefficients!(out, built, index; excluded_strength_rows=(), auxiliary=())
    model = built.pm.model
    column(v) = index.ids[JuMP.index(v).value]
    aliases = joinpath(out,"original_semantic_aliases.csv")
    CSV.write(aliases,index.semantic)
    rows = isempty(auxiliary) ? expected_scalar_rows(model,column) :
        expected_scalar_rows(model,column;excluded_refs=excluded_strength_rows)
    for row in (isempty(auxiliary) ? excluded_strength_rows : ())
        object = JuMP.constraint_object(row)
        terms, constant = G3Readback.coefficients(object.func,column)
        lo, hi = scalar_bounds(object.set)
        signature = row_signature(terms,lo-constant,hi-constant)
        count = get(rows,signature,0)
        count > 0 || error("WK08 exclusion is not an attached original affine row")
        count == 1 ? delete!(rows,signature) : (rows[signature] = count-1)
    end
    row_payloads = Dict{String,Int}()
    for ((terms,lo,hi),duplicates) in rows
        all(isfinite(a) for (_,a) in terms) || error("Nonfinite WK08 operating coefficient")
        payload = JSON.json(([[i,wk08_bits(a)] for (i,a) in terms],wk08_bits(lo),wk08_bits(hi)))
        row_payloads[payload] = get(row_payloads,payload,0) + duplicates
    end
    bounds = sort!([(column(v),wk08_bits(lo),wk08_bits(hi),string(kind))
        for (v,(lo,hi,kind)) in expected_domains(model) if !(v in auxiliary)];by=first)
    all(row->row[4]=="C",bounds) || error("Noncontinuous WK08 original column")
    objective = JuMP.objective_function(model)
    expansion = built.expansion
    annual = 8760/168
    JuMP.objective_sense(model) == NativeMOI.MIN_SENSE &&
        JuMP.isequal_canonical(objective,
            expansion.investment + annual * (expansion.generation+expansion.storage+expansion.events)) ||
        error("WK08 original annual equivalent cost coefficients differ")
    quota = JuMP.constraint_object(expansion.quota_row)
    quota.set isa NativeMOI.GreaterThan &&
        JuMP.isequal_canonical(quota.func - quota.set.lower,
            expansion.quota - 0.70 * expansion.demand) ||
        error("WK08 original q70 energy coefficients differ")
    cost_path = joinpath(out,"original_cost_coefficients.jsonl")
    open(cost_path,"w") do io
        println(io,JSON.json(("WK08-DCP-C-ORIGINAL-COST-v1",wk08_bits(annual),wk08_bits(1.0))))
        for key in (:investment,:generation,:storage,:events)
            println(io,JSON.json((String(key),wk08_expression_record(getproperty(expansion,key),column))))
        end
        println(io,JSON.json(("quota_numerator",wk08_expression_record(expansion.quota,column))))
        println(io,JSON.json(("demand_MWh",wk08_bits(expansion.demand),"quota_fraction",wk08_bits(0.70))))
    end
    model_path = joinpath(out,"canonical_operating_coefficients.jsonl")
    open(model_path,"w") do io
        println(io,JSON.json(("WK08-DCP-C-ORIGINAL-OPERATING-v1",native_sha(aliases),length(bounds))))
        println(io,JSON.json(("objective","MIN",wk08_expression_record(objective,column))))
        for row in bounds
            println(io,JSON.json(("bound",row)))
        end
        for row in sort!(collect(keys(row_payloads)))
            println(io,'[',row,',',row_payloads[row],']')
        end
    end
    return (; aliases, model_path, cost_path, rows=sum(values(rows)))
end

wk08_evidence(path) = Dict("path"=>realpath(path),"sha256"=>native_sha(path))

function wk08_base_column_map!(out, index, transport)
    native_path = joinpath(out,"native","native_columns.csv")
    bridge_path = joinpath(out,"native","native_interval_projection.json")
    map = [(; original_coordinate_index=index.ids[row.jump_index],
            original_jump_index=row.jump_index,native_column_zero_based=row.native_column)
        for row in CSV.File(native_path;types=Int,strict=true)]
    original = Set(row.native_column_zero_based for row in map)
    Set(row.original_jump_index for row in map) == Set(keys(index.ids)) &&
        length(map) == length(original) == WK08_ORIGINAL_COLUMNS ||
        error("Native original map is not a 311395-column bijection")
    bridges = JSON.parsefile(bridge_path)
    bridge_columns = Set(Int(row["native_column_zero_based"]) for row in bridges)
    length(bridges) == length(bridge_columns) == transport["native_interval_slacks_exact"] &&
        isempty(intersect(original,bridge_columns)) &&
        union(original,bridge_columns) == Set(0:(length(map)+length(bridges)-1)) ||
        error("Original and interval bridge columns are not a complete native partition")
    map_path = joinpath(out,"original_semantic_native_map.csv")
    CSV.write(map_path,sort!(map;by=x->x.original_coordinate_index))
    return (; map_path, bridge_path, interval_count=length(bridges))
end

function wk08_native_destination(config)
    parent = realpath(dirname(abspath(config["output"])))
    account = realpath(WK08_REDUCED_ACCOUNT)
    normwindows(path) = uppercase(replace(normpath(path),'\\'=>'/'))
    normwindows(account) == normwindows(WK08_REDUCED_ACCOUNT) &&
        (normwindows(parent) == normwindows(account) || startswith(normwindows(parent),normwindows(account)*"/")) ||
        error("WK08 native qualification output custody differs")
    forecast = config["minimum_free_bytes"] - WK08_DISK_FLOOR
    forecast > 0 || error("WK08 requires an explicit positive artifact reserve above the disk floor")
    monitor = realpath(get(ENV, "PAPER_A_BPLUS_MEASURED_OUTPUT", ""))
    startswith(normwindows(monitor),normwindows(account)*"/") ||
        error("WK08 BASE requires the existing E: B+ process monitor")
    resources = [wk08_base_resources(account,forecast,"before_build")]
    out = joinpath(parent,basename(config["output"]))
    !ispath(out) && !islink(out) || error("WK08 qualification output must be new")
    mkdir(out)
    normwindows(realpath(out)) == normwindows(out) || error("WK08 output resolved elsewhere")
    return (; out,account,forecast,resources)
end

function wk08_attach_native_lp!(out,model,settings,index,expected_rows)
    optimizer = JuMP.optimizer_with_attributes(Gurobi.Optimizer,settings["attributes"]...)
    native_dir = joinpath(out,"native")
    mkdir(native_dir)
    JuMP.set_optimizer(model,optimizer)
    report = probe_gurobi!(native_dir,model,[],optimizer;retain_interval_map=true)
    return wk08_verify_native_lp!(out,model,settings,index,expected_rows,report)
end

function wk08_verify_native_lp!(out,model,settings,index,expected_rows,report;
                                expected_variables=WK08_ORIGINAL_COLUMNS,map_columns=wk08_base_column_map!)
    native = JuMP.unsafe_backend(model)
    for name in ("IsMIP","IsQCP","IsQP","SolCount")
        value = Ref{Cint}()
        G3Readback.ok(Gurobi.GRBgetintattr(native,name,value))
        value[] == 0 || error("WK08 native BASE is not an unsolved LP: $name")
    end
    libraries = unique(realpath(path) for path in Libdl.dllist()
        if isfile(path) && occursin(r"^gurobi\d+\.dll$"i,basename(path)))
    length(libraries) == 1 && native_sha(only(libraries)) == settings["solver_library_sha256"] ||
        error("Actual Gurobi library differs from the current LP settings")
    native_options = Dict(name => JuMP.get_optimizer_attribute(model,name)
        for name in keys(settings["attributes"]))
    native_options == settings["attributes"] || error("WK08 effective Gurobi attributes differ")
    report["reopened_binary64_equal"] === true && report["mapped_scalar_rows"] == expected_rows &&
        report["mapped_original_variables"] == expected_variables ||
        error("WK08 native LP readback is incomplete")
    mapping = map_columns(out,index,report)
    return (; report,mapping,native_options)
end

function wk08_native_runtime()
    project = Base.active_project()
    manifest = joinpath(dirname(project),"Manifest-v$(VERSION.major).$(VERSION.minor).toml")
    runtime = Dict("julia_version"=>string(VERSION),
        "executable_sha256"=>native_sha(joinpath(Sys.BINDIR,Base.julia_exename())),
        "project_sha256"=>native_sha(project),"manifest_sha256"=>native_sha(manifest))
    return runtime
end

function qualify_wk08_base(config)
    consumer = config["consumer_commit"]
    settings = wk08_json(config["native_settings"])
    settings["candidate_id"] == WK08_BASE_ID && settings["consumer_commit"] == consumer &&
        settings["backend"] == "gurobi" || error("Current WK08 native LP settings are not bound")
    (; out,account,forecast,resources) = wk08_native_destination(config)
    built = build_registered_wk08_dcp_c(config["parent_case"],config["native_csv"],config["cost_bridge"],"BASE",1;
        consumer_commit=consumer,selection_path=config["selection"],qref_path=config["qref"],custody=config["custody"])
    model = built.pm.model
    hours = sort!(collect(PM.nw_ids(built.pm)))
    allowed = (NativeMOI.EqualTo{Float64},NativeMOI.LessThan{Float64},
        NativeMOI.GreaterThan{Float64},NativeMOI.Interval{Float64})
    hours == collect(1:168) && isempty(strength_blocks(built.pm)) &&
        all(F <: Union{JuMP.VariableRef,JuMP.AffExpr} && S in allowed
            for (F,S) in JuMP.list_of_constraint_types(model)) ||
        error("WK08 current BASE must be an affine strength-free 168-hour model")
    coordinates = RegisteredOriginalCoordinates.original_coordinates(built)
    index = wk08_semantic_index(coordinates,model)
    push!(resources,wk08_base_resources(account,forecast,"before_canonical_export"))
    operating = wk08_operating_coefficients!(out,built,index)

    original_path = joinpath(out,"current_base_original.mof.json")
    for v in JuMP.all_variables(model)
        JuMP.set_name(v,"wkcoord_" * string(index.ids[JuMP.index(v).value]))
    end
    JuMP.write_to_file(model,original_path)
    profile_path = joinpath(out,"current_base_profile_manifest.json")
    native_json(profile_path,Dict("consumer_commit"=>consumer,"profile_sha256"=>built.profile,
        "parent_case_sha256"=>built.parent_case_sha256,"source_hashes"=>built.source_hashes,
        "operating_region_order"=>built.operating_region_order,"hours"=>168,"quota_pct"=>70,
        "powerflow"=>"DCP","domain"=>"C","target"=>"BASE","alpha"=>nothing,
        "custody_sha256"=>built.custody_sha256))

    stored = sum(filesize(joinpath(out,name)) for name in readdir(out); init=0)
    push!(resources,wk08_base_resources(account,max(0,forecast-stored),"before_native_export"))
    transport = wk08_attach_native_lp!(out,model,settings,index,operating.rows)
    (; report,mapping,native_options) = transport
    native_dir = joinpath(out,"native")
    push!(resources,wk08_base_resources(account,0,"after_native_readback"))
    runtime = wk08_native_runtime()
    source_files = ("qualify_wk08_base_native.jl","build_registered_wk08_dcp_c.jl",
        "RegisteredOriginalCoordinates.jl","probe_registered_d24_native.jl",
        "RegisteredD24Expansion.jl","RegisteredD24Renewables.jl","prepare_registered_d24.jl")
    evidence = Dict("jump_model"=>wk08_evidence(original_path),
        "profile_manifest"=>wk08_evidence(profile_path),
        "coordinate_map"=>wk08_evidence(mapping.map_path),
        "original_semantic_aliases"=>wk08_evidence(operating.aliases),
        "native_model"=>wk08_evidence(joinpath(native_dir,report["native_file"])),
        "native_interval_projection"=>wk08_evidence(mapping.bridge_path),
        "canonical_operating_coefficients"=>wk08_evidence(operating.model_path),
        "original_cost_coefficients"=>wk08_evidence(operating.cost_path))
    receipt = Dict("status"=>"CURRENT_WK08_BASE_NATIVE_TRANSMISSION_ONLY","candidate_id"=>WK08_BASE_ID,
        "consumer_commit"=>consumer,"profile_sha256"=>built.profile,"source_hashes"=>built.source_hashes,
        "parent_case_sha256"=>built.parent_case_sha256,"operating_region_order"=>built.operating_region_order,
        "columns"=>WK08_ORIGINAL_COLUMNS,"semantic_aliases"=>length(index.semantic),
        "discrete_columns"=>0,"strength_rows"=>0,"optimizer_calls"=>0,"native_reopened"=>true,
        "original_coordinate_bijection"=>true,"all_operating_rows_bounds_and_objective_match_native"=>true,
        "original_scalar_rows"=>operating.rows,"native_interval_bridge_columns"=>mapping.interval_count,
        "native_settings_sha256"=>config["native_settings"]["sha256"],
        "native_attributes"=>native_options,"solver_version"=>string(Gurobi._GUROBI_VERSION),
        "solver_library_sha256"=>settings["solver_library_sha256"],"evidence"=>evidence,
        "runtime"=>runtime,"resources"=>resources,
        "source_file_hashes"=>Dict(name=>native_sha(joinpath(@__DIR__,name)) for name in source_files),
        "qualifier_sha256"=>native_sha(@__FILE__),"probe_source_sha256"=>NATIVE_PROBE_SOURCE_SHA,
        "native_transport"=>report,"historical_semantic_parity"=>"PENDING_SEPARATE_COMPARISON",
        "independent_admission"=>"PENDING")
    native_json(joinpath(out,"current_base_native_technical_readback.json"),receipt)
    return receipt
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) == 1 || error("Usage: qualify_wk08_base_native.jl CONTROLLED_P1_CONFIG.json")
    qualify_wk08_base(JSON.parsefile(only(ARGS)))
end
