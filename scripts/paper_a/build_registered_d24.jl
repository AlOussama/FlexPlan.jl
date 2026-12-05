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

"""Read a separately verified prepared slice using its recorded raw-byte digest."""
function build_prepared_d24(case_path, expected_case_sha, native_csv_dir, cost_bridge, target, alpha, integer;
                            scenario="nominal", series=false, anchor=nothing, bplus_core=false)
    bytes = read(case_path)
    bytes2hex(sha256(bytes)) == expected_case_sha || error("prepared D24 case SHA-256 mismatch")
    data = JSON.parse(String(bytes);dicttype=Dict{String,Any})
    FP._paper_a_registered_d24(data) || error("prepared D24 marker required")
    chronology = data["paper_a_registered_d24"]
    input = RegisteredD24Renewables.load_inputs(native_csv_dir,cost_bridge,chronology)
    anchor===nothing || (anchor isa FP.SeriesIslandAnchor && anchor.case_sha256==expected_case_sha) ||
        error("SERIES_ANCHOR prepared case identity mismatch")
    return _build_d24_variant(data,chronology,input,target,alpha,integer;scenario,series,anchor,bplus_core)
end
# Internal entry point for batches prepared once by the authenticated parent reader.
function _build_d24_variant(common, chronology, input, target, alpha, integer;
                            scenario="nominal", series=false, anchor=nothing, bplus_core=false)
    (target in ("BASE","LOCAL","G0","G1","G2") || (series && target in ("M0-ALL","L-COL"))) ||
        error("unregistered D24 target")
    if bplus_core
        series && scenario=="nominal" && alpha==2 && anchor===nothing &&
            target in ("LOCAL","G0","M0-ALL","G1","G2") || error("invalid B+ D24 A2 route")
    else
        !series || (scenario=="nominal" && alpha==1) || error("SERIES_V1 requires nominal D24 A1")
    end
    anchor===nothing || (series && target in ("LOCAL","L-COL")) ||
        error("SERIES_ANCHOR requires the selected LOCAL domain comparison")
    target!="L-COL" || anchor!==nothing || error("L-COL requires a qualified anchor")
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
    route = integer ? FP.ExactEdgeSOCGSCR() : FP.ExactPSDGSCR()
    formulation = if target=="BASE"
        FP.NoGSCR()
    elseif target=="LOCAL"
        FP.LocalRankOneGSCR(route)
    elseif target=="G0"
        route
    elseif target=="G1"
        FP.GershgorinGSCR()
    elseif target=="M0-ALL"
        FP.SeriesVectorGSCR(integer)
    elseif target=="L-COL"
        FP.SeriesColumnGSCR()
    else
        FP.FixedScalingGSCR(spec["g2_r"];provenance=spec["g2_r_sha256"])
    end
    model_formulation = target=="G0" && integer ? "G3" : target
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
    pm = PM.instantiate_model(data,PM.DCPPowerModel,
        p->FP.build_uc_gscr_block_integration(p;objective=false,template,
            defer_paper_a_strength=true,relax_block_variables=false,storage_terminal_policy=:none);
        jump_model=JuMP.Model(),
        setting=Dict("output"=>Dict("duals"=>true)),
        ref_extensions=[FP.ref_add_gen!,FP.ref_add_storage!,FP.ref_add_ne_storage!,FP.ref_add_uc_gscr_block!])
    expansion = RegisteredD24Expansion.attach!(pm,input)
    integer || JuMP.relax_integrality(pm.model)
    return (;pm,expansion,profile,chronology=data["paper_a_registered_d24"],model_formulation,target,scenario,
        alpha=target=="BASE" ? nothing : alpha,integer,source_hashes=input.source_hashes)
end
