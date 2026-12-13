include("prepare_registered_d24.jl")
include("RegisteredD24Renewables.jl")
include("RegisteredD24Expansion.jl")
include("RegisteredD24Premium.jl")
import JuMP
import PowerModels as PM

"""Build one nominal registered position from the authenticated parent without solving."""
function build_registered_d24(parent_path, native_csv_dir, cost_bridge, target, alpha, integer)
    data, chronology = prepare_registered_d24(parent_path)
    input = RegisteredD24Renewables.load_inputs(native_csv_dir,cost_bridge,chronology)
    return _build_d24_variant(data,chronology,input,target,alpha,integer)
end

const BPLUS_D24_LOCAL_REFERENCE_SHA = "91f1244d7e2f7909677f8ab4c9b79b8f2004372dffd2c487535945871bb1588f"
const BPLUS_D24_LOCAL_REFERENCE_ACCEPTANCE_SHA = "c3fac1af23a1c82862b463d9cd30c40f43968ba0c9acfd59d25762a4e8f4fbb9"

function registered_d24_local_reference(path, case_sha, data)
    bytes = read(path)
    bytes2hex(sha256(bytes)) == BPLUS_D24_LOCAL_REFERENCE_SHA ||
        error("L-GERSH requires the independently qualified fixed reference")
    acceptance = read(joinpath(dirname(path),"independent_reference_receipt.json"))
    bytes2hex(sha256(acceptance)) == BPLUS_D24_LOCAL_REFERENCE_ACCEPTANCE_SHA ||
        error("L-GERSH independent reference acceptance differs")
    review = JSON.parse(String(acceptance))["L_GERSH"]
    review["verdict"]=="REFERENCE_QUALIFIED_ONLY" &&
        review["approved_candidate_sha256"]==BPLUS_D24_LOCAL_REFERENCE_SHA ||
        error("L-GERSH reference scope was not independently qualified")
    record = JSON.parse(String(bytes))
    record["case_sha256"] == case_sha && record["operator"] == "SERIES_V1" &&
        record["policy"] == "SERIES_PSD" && record["alpha_ref"] == 2 ||
        error("L-GERSH reference scope differs")
    regions = String.(record["region_order"])
    regions == FP._paper_a_full37(data)["g2_bus_order"] || error("L-GERSH reference bus order differs")
    roster = Dict(r=>i for (i,r) in enumerate(regions))
    directions = zeros(Float64,length(regions),length(regions))
    vectors = record["vectors"]
    [v["focal"] for v in vectors] == regions || error("L-GERSH focal roster differs")
    for (i,direction) in enumerate(vectors)
        support = [roster[name] for name in direction["support"]]
        length(unique(support)) == length(support) && length(direction["r"]) == length(support) &&
            all(r->isfinite(r) && r>0,direction["r"]) ||
            error("invalid L-GERSH fixed direction")
        directions[support,i] .= direction["r"]
    end
    rows = record["full_row_compression"]
    parse_row(row) = parse(BigInt,row["rational_numerator"]) // parse(BigInt,row["rational_denominator"])
    focal = Rational{BigInt}[parse_row(row) for row in rows["focal"]]
    background = Union{Nothing,Rational{BigInt}}[
        row===nothing ? nothing : parse_row(row) for row in rows["background"]]
    length(focal) == length(background) == length(regions) || error("L-GERSH row roster differs")
    return FP.FixedLocalScalingGSCR(regions,directions,focal,background,BPLUS_D24_LOCAL_REFERENCE_SHA)
end

"""Read a separately verified prepared slice using its recorded raw-byte digest."""
function build_prepared_d24(case_path, expected_case_sha, native_csv_dir, cost_bridge, target, alpha, integer;
                            scenario="nominal", series=false, anchor=nothing, bplus_core=false, pf="DCP",
                            local_reference_path=nothing, macro2_route=nothing)
    if pf!="DCP"
        expected_case_sha=="d6e00d50680ee2e03581123ec07ff47f139005e9e6897176c742891bc8df7dde" ||
            error("B+ P/Q requires the independently qualified D24 QBOX case identity")
    end
    if macro2_route!==nothing && pf=="DCP"
        expected_case_sha=="89d9cab1a8005ba411edfa76ddd5149357caa9dc6ebe63d75001cd92f779c5d3" ||
            error("Macro 2 DCP requires the ratified prepared case identity")
    end
    bytes = read(case_path)
    bytes2hex(sha256(bytes)) == expected_case_sha || error("prepared D24 case SHA-256 mismatch")
    data = JSON.parse(String(bytes);dicttype=Dict{String,Any})
    FP._paper_a_registered_d24(data) || error("prepared D24 marker required")
    chronology = data["paper_a_registered_d24"]
    input = RegisteredD24Renewables.load_inputs(native_csv_dir,cost_bridge,chronology)
    anchor===nothing || (anchor isa FP.SeriesIslandAnchor && anchor.case_sha256==expected_case_sha) ||
        error("SERIES_ANCHOR prepared case identity mismatch")
    (target=="L-GERSH") == !isnothing(local_reference_path) ||
        error("L-GERSH requires its fixed reference path")
    local_reference = isnothing(local_reference_path) ? nothing :
        registered_d24_local_reference(local_reference_path,expected_case_sha,data)
    return _build_d24_variant(data,chronology,input,target,alpha,integer;scenario,series,anchor,bplus_core,pf,
        local_reference,macro2_route)
end
# Internal entry point for batches prepared once by the authenticated parent reader.
function _build_d24_variant(common, chronology, input, target, alpha, integer;
                            scenario="nominal", series=false, anchor=nothing, bplus_core=false, pf="DCP",
                            local_reference=nothing,macro2_route=nothing)
    (target in ("BASE","LOCAL","G0","G1","G2") || (series && target in ("M0-ALL","L-COL","L-GERSH"))) ||
        error("unregistered D24 target")
    if bplus_core
        base_ac = target=="BASE" && (pf in ("LPACC","SOC-WR") || (pf=="QCRM" && !integer)) && !series && alpha==1
        series_a2 = series && alpha==2 &&
            (pf=="DCP" && target in ("LOCAL","G0","M0-ALL","G1","G2","L-GERSH") ||
             pf=="LPACC" && target in ("G1","G0","LOCAL","M0-ALL","G2") ||
             pf=="SOC-WR" && target in ("G1","G0","LOCAL","M0-ALL","G2") ||
             pf=="QCRM" && !integer && target in ("G1","G0","LOCAL","M0-ALL"))
        (base_ac || series_a2) && scenario=="nominal" && anchor===nothing ||
            error("invalid B+ D24 target")
    else
        !series || (scenario=="nominal" && alpha==1) || error("SERIES_V1 requires nominal D24 A1")
    end
    anchor===nothing || (series && target in ("LOCAL","L-COL")) ||
        error("SERIES_ANCHOR requires the selected LOCAL domain comparison")
    if macro2_route!==nothing
        bplus_core && series && scenario=="nominal" && !integer && alpha==2 && anchor===nothing &&
            ((macro2_route==:unscaled_edge && target=="G0" && pf in ("DCP","SOC-WR")) ||
             (macro2_route==:island_local_lift && target=="LOCAL" && pf=="DCP")) ||
            error("Macro 2 route is outside its registered D24 target")
    end
    target!="L-COL" || anchor!==nothing || error("L-COL requires a qualified anchor")
    reactive = pf!="DCP"
    q_policy = get(common,"paper_a_ac_terminal_policy",nothing)
    if reactive
        bplus_core && q_policy=="online_q_box" && target!="L-GERSH" || error("B+ P/Q requires the authenticated QBOX derivation")
    else
        q_policy===nothing || error("DCP must retain its admitted original input")
    end
    model_type = if pf=="QCRM"
        PM.QCRMPowerModel
    elseif pf=="SOC-WR"
        PM.SOCWRConicPowerModel
    elseif reactive
        PM.LPACCPowerModel
    else
        PM.DCPPowerModel
    end
    if target=="L-GERSH"
        bplus_core && local_reference isa FP.FixedLocalScalingGSCR &&
            local_reference.provenance==BPLUS_D24_LOCAL_REFERENCE_SHA ||
            error("L-GERSH requires the admitted B+ reference")
    end
    alpha in (1,2,3) && (!integer || alpha==1 || bplus_core) && (target!="BASE" || alpha==1) ||
        error("unregistered D24 threshold or domain")
    scenario=="incremental_nameplate" && error("BLOCKED_MISSING_CONNECTION_EVIDENCE")
    scenario=="nominal" ||
        (scenario=="gfm_x_025" && target in ("G0","G2") && alpha==1 && !integer) ||
        (scenario=="gfm_premium_40" && target in ("BASE","G0","G2") && alpha==1 && !integer) ||
        error("unregistered D24 scenario and target")
    if scenario=="gfm_premium_40"
        nominal = _build_d24_variant(common,chronology,input,target,alpha,integer)
        return RegisteredD24Premium.apply!(nominal)
    end
    data = deepcopy(common)
    series && (data["_paper_a_series_v1"] = true)
    anchor===nothing || (data["_paper_a_series_anchor"] = anchor)
    scenario=="nominal" || (data["paper_a_registered_d24"]["scenario"] = scenario)
    spec = FP._paper_a_full37(data)
    if reactive
        spec["registered_d24_powerflow"] = pf
    end
    edge_strength = macro2_route==:unscaled_edge || integer || (pf=="LPACC" && target in ("G0","LOCAL")) ||
        (pf in ("SOC-WR","QCRM") && target=="LOCAL")
    route = edge_strength ? FP.ExactEdgeSOCGSCR() : FP.ExactPSDGSCR()
    formulation = if target=="BASE"
        FP.NoGSCR()
    elseif target=="LOCAL"
        macro2_route==:island_local_lift ? FP.IslandLocalLiftGSCR() : FP.LocalRankOneGSCR(route)
    elseif target=="G0"
        route
    elseif target=="G1"
        FP.GershgorinGSCR()
    elseif target=="M0-ALL"
        FP.SeriesVectorGSCR(integer)
    elseif target=="L-COL"
        FP.SeriesColumnGSCR()
    elseif target=="L-GERSH"
        spec["local_fixed_reference_sha256"] = local_reference.provenance
        local_reference
    else
        FP.FixedScalingGSCR(spec["g2_r"];provenance=spec["g2_r_sha256"])
    end
    model_formulation = target=="G0" && edge_strength ? "G3" : target
    variant = spec["variant"]
    variant["hours"], variant["alpha"], variant["formulation"] = 24, Float64(alpha), model_formulation
    spec["variant_sha256"] = FP._paper_a_full37_variant_digest(variant)
    if scenario=="gfm_x_025"
        spec["technical_gfm_source_proxy"]["x_device_pu"] = 0.25
        for network in values(data["nw"]), table in ("storage","ne_storage"), dev in values(get(network,table,Dict()))
            get(dev,"source_class",nothing)=="GFM" || continue
            FP._paper_a_validate_gfm_proxy_device(dev)
            dev["x_src"] = dev["x_src_block_base"] = 0.25
            dev["b_block"] = dev["source_b_block_pu_reference"] =
                FP.PaperARegional.source_b_block(25.,100.,0.25,0.0015)
        end
    end
    for network in values(data["nw"])
        network["g_min"] = Float64(alpha)
        network["paper_a_extension"]["full37_specification"] = deepcopy(spec)
    end
    profile = FP.paper_a_profile_identity(data)
    data[FP._PAPER_A_PROFILE_KEY] = FP._PaperAProfileBinding("ap2:sha256:" * PARENT_CASE_SHA,profile)
    FP.prepare_paper_a_data!(data)
    FP.add_dimension!(data,:hour,24)
    FP.add_dimension!(data,:scenario,Dict(1=>Dict{String,Any}("probability"=>1.0)))
    FP.add_dimension!(data,:year,1;metadata=Dict{String,Any}("scale_factor"=>1.0))
    assignments = Dict{Tuple{Symbol,Any},FP.AbstractBlockDeviceFormulation}()
    for table in ("gen","storage","ne_storage"), device in values(get(data["nw"]["1"],table,Dict()))
        haskey(device,"source_class") || continue
        selector = table!="gen" ? FP.BlockStorageParticipation() :
            haskey(device,"paper_a_carrier_uc") ? FP.BlockThermalCommitment() : FP.BlockRenewableParticipation()
        key = (Symbol(table),device["carrier"])
        get(assignments,key,selector)==selector || error("inconsistent carrier selector")
        assignments[key]=selector
    end
    template = FP.UCGSCRBlockTemplate(assignments,formulation;storage_cost_policy=:discharge)
    FP.scale_paper_a_costs!(data)
    build_operation = reactive ? FP.build_paper_a_ac_network : FP.build_uc_gscr_block_integration
    pm = PM.instantiate_model(data,model_type,
        p->build_operation(p;objective=false,template,
            defer_paper_a_strength=true,relax_block_variables=false,storage_terminal_policy=:none);
        jump_model=JuMP.Model(),
        setting=Dict("output"=>Dict("duals"=>true)),
        ref_extensions=[FP.ref_add_gen!,FP.ref_add_storage!,FP.ref_add_ne_storage!,FP.ref_add_uc_gscr_block!])
    expansion = RegisteredD24Expansion.attach!(pm,input;reactive)
    integer || JuMP.relax_integrality(pm.model)
    built = (;pm,expansion,profile,chronology=data["paper_a_registered_d24"],model_formulation,target,scenario,pf,
        alpha=target=="BASE" ? nothing : alpha,integer,source_hashes=input.source_hashes)
    return isnothing(macro2_route) ? built : merge(built,(;macro2_route))
end
