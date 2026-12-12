# Candidate WK08 DCP-C construction only. No optimizer or output writer.
isdefined(@__MODULE__, :read_registered_kw08_parent) || include("prepare_registered_d24.jl")
isdefined(@__MODULE__, :RegisteredD24Renewables) || include("RegisteredD24Renewables.jl")
isdefined(@__MODULE__, :RegisteredD24Expansion) || include("RegisteredD24Expansion.jl")
isdefined(@__MODULE__, :WeekStrengthAdmission) || include("WeekStrengthAdmission.jl")
import JuMP
import PowerModels as PM

const WK08_HISTORICAL_BASE_RECEIPT_SHA = "e6e61cbb2dbf5f6bffcc80fec455a3888ce28ceb656e31206685d287f715379c"

const WK08_AUTHORITY = "669d01d26705a3653a3ee7540041b3f095054ba2"
const WK08_G1_FROZEN_BASE_CONSUMER = "faa9739829d4a5c2e41d99b65ea4a0401e2cbcf1"
const WK08_G1_SHARED_D1_ADMISSION_SHA = "25f81d455d44e8c355a4d686f2ee7810b5760d8df469f1712cba1fec7387bb83"
const WK08_G1_FROZEN_BASE_READBACK_SHA = "447a1ac3171314e84c6af58449d801ed4a8b4af7fad0f72db4ee93b9ab87f3e1"
const WK08_HISTORICAL_PORTABLE_READBACK_SHA = "b75213511017d3ba0a8563f7b0ea990a6d19f20010bacf1bb80a19cc419f2a3a"
const WK08_APPROVED_PORTABLE_COMPARISON_SHA = "8e516c92a45ed7b2ac7eb1afd9639beb152d26119ab359118e24170111d40ab5"
const WK08_REDUCED_PRIORITY = "bdd774f0fdd4e74a5cb90d0aeaa83846fc161a83"
const WK08_REGISTER_BLOB = "31f84f509ac4bf4582436ce680b1fd609fea2755"
const WK08_GATE27_BLOB = "4c7a1ebfdd1aaf740c9b9605229c8667a215a74f"
const WK08_OLD_CONSUMER = "1edcc857036cec3703a581f2704a51dbcc886586"
const WK08_COMMON_SHA = "40eb3f9d55289f031ba2f6ed965b9bb4beee5a5b7dda408cd4b8390cab435d9b"
const WK08_JOINT_SHA = "37cbb440910d9f0b80ecab9cc5a7cc2b080298c3c05e898d85ca5c5ad7120cb3"
const WK08_SELECTION_SHA = "88d30f72eb2e8edb176fb7eb75b413a99d6b14228005b3792753365eb990d9d3"
const WK08_QREF_SHA = "971c4bac09ed5f859a7a4a07d378a4fa8a8d5314f12284a1ef57290be7f06b34"
const WK08_ROUTES = Dict("BASE" => "AFFINE_DCP_NO_STRENGTH", "G1" => "AFFINE_D_GE_ALPHA_P",
    "G0" => "EXACT_PSD", "LOCAL" => "EXACT_PSD", "M0-ALL" => "MCCORMICK_OUTER_PLUS_QUALIFIED_POINT")

wk08_sha(path) = open(io -> bytes2hex(sha256(io)), path)
function wk08_artifact(binding)
    path = realpath(binding["path"])
    digest = wk08_sha(path)
    digest == binding["sha256"] || error("WK08 evidence bytes differ")
    return (; path, digest)
end

function wk08_json(binding)
    artifact = wk08_artifact(binding)
    bytes = read(artifact.path)
    bytes2hex(sha256(bytes)) == artifact.digest || error("WK08 receipt changed during read")
    return JSON.parse(String(bytes))
end

function verify_wk08_authority(record)
    record["authority"] == WK08_AUTHORITY && record["register_blob"] == WK08_REGISTER_BLOB &&
        record["reduced_authority"] == WK08_REDUCED_PRIORITY || error("WK08 authority identity differs")
end

function wk08_source_provenance(native_csv_dir, selection_path, qref_path, attachment_hashes)
    selection = wk08_json(Dict("path" => selection_path, "sha256" => WK08_SELECTION_SHA))
    qref = wk08_json(Dict("path" => qref_path, "sha256" => WK08_QREF_SHA))
    week = only(w for w in selection["selected"] if w["iso_week"] == 8)
    week["source_first"] == 1153 && week["source_last"] == 1320 &&
        week["first"] == string(WEEK_FIRST) && week["last"] == string(WEEK_FIRST + Hour(167)) &&
        qref["selected_QREF_quota_pct"] == 70 && qref["derived_AP2_sha256"] == PARENT_CASE_SHA &&
        qref["derived_profile_sha256"] == PARENT_PROFILE_SHA || error("WK08 selection or quota provenance differs")
    inputs = copy(attachment_hashes)
    for (name, expected) in selection["source_hashes"]
        digest = wk08_artifact(Dict("path" => joinpath(native_csv_dir, name), "sha256" => expected)).digest
        get(inputs, name, digest) == digest || error("WK08 attachment and selection input disagree")
        inputs[name] = digest
    end
    return merge(inputs, Dict("week_selection.json" => WK08_SELECTION_SHA,
        "independent_QREF_result_selection.json" => WK08_QREF_SHA))
end

function verify_wk08_custody(record)
    verify_wk08_authority(record)
    record["operative_27_blob"] == WK08_GATE27_BLOB && record["scope"] == "WK08-DCP-C-Q70" &&
        record["source_rights"] == "VERIFIED_LOCAL" && record["source_custody"] == "VERIFIED" &&
        all(k -> !isempty(strip(record[k])), ("custodian", "reviewer", "observed_utc")) &&
        record["parent_case_sha256"] == PARENT_CASE_SHA &&
        record["custodian_access_verified"] === true && record["reviewer_read_access_verified"] === true ||
        error("WK08 current local source custody or reviewer access has not been verified")
end

function wk08_base_readback(receipt, expected_commit, expected_profile)
    receipt["consumer_commit"] == expected_commit && receipt["profile_sha256"] == expected_profile &&
        receipt["columns"] == 311395 && receipt["discrete_columns"] == 0 &&
        receipt["strength_rows"] == 0 && receipt["optimizer_calls"] == 0 &&
        receipt["native_reopened"] === true && receipt["original_coordinate_bijection"] === true &&
        receipt["all_operating_rows_bounds_and_objective_match_native"] === true ||
        error("WK08 BASE lacks complete current or archived original-coordinate readback")
    evidence = receipt["evidence"]
    for key in ("jump_model", "profile_manifest")
        wk08_artifact(evidence[key])
    end
    return (;
        original_operating_coefficients_sha256=wk08_artifact(evidence["canonical_operating_coefficients"]).digest,
        native_model_sha256=wk08_artifact(evidence["native_model"]).digest,
        coordinate_map_sha256=wk08_artifact(evidence["coordinate_map"]).digest)
end

function require_wk08_operating_base(binding, consumer_commit, base_profile, source_hashes, custody; target)
    r = wk08_json(binding)
    verify_wk08_authority(r)
    r["status"] == "READY_VERIFIED_REGISTERED" && r["stage"] == "D1" &&
        r["candidate_id"] == "P-Q70-WK08-DCP-C-BASE-NA-PSD" && r["route"] == WK08_ROUTES["BASE"] &&
        r["parent_case_sha256"] == PARENT_CASE_SHA && r["parent_profile_sha256"] == PARENT_PROFILE_SHA &&
        r["source_hashes"] == source_hashes && r["source_rights_and_custody_sha256"] == custody["sha256"] &&
        !isempty(strip(r["independent_reviewer"])) && r["independent_reviewer"] != r["producer"] ||
        error("WK08 current BASE independent technical admission, source or custody differs")
    readback_binding = r["evidence"]["current_readback"]
    current = wk08_json(readback_binding)
    on_frozen_base = target in ("G1","G0","M0-ALL")
    base_consumer = on_frozen_base ? WK08_G1_FROZEN_BASE_CONSUMER : consumer_commit
    if on_frozen_base
        binding["sha256"] == WK08_G1_SHARED_D1_ADMISSION_SHA &&
            readback_binding["sha256"] == WK08_G1_FROZEN_BASE_READBACK_SHA &&
            r["current_base_consumer_commit"] == base_consumer &&
            r["current_base_profile_sha256"] == base_profile &&
            r["source_rights"] == "VERIFIED_LOCAL" && r["source_custody"] == "VERIFIED" &&
            all(reviewer -> !isempty(strip(reviewer)) && reviewer != r["producer"],
                (r["historical_original_independent_reviewer"], r["current_native_independent_reviewer"])) ||
            error("WK08 strength requires the exact independently admitted frozen D1 BASE and current native readback")
    end
    operating = wk08_base_readback(current, base_consumer, base_profile)
    operating.original_operating_coefficients_sha256 == r["original_operating_coefficients_sha256"] ||
        error("WK08 admitted current BASE operating coefficients differ")
    regions = String.(current["operating_region_order"])
    length(regions) == 37 && allunique(regions) && all(!isempty, regions) ||
        error("WK08 admitted current BASE region order is incomplete")

    if r["endpoint_route"] == "EXACT_HISTORICAL_REUSE"
        r["historical_candidate_receipt_sha256"] == WK08_HISTORICAL_BASE_RECEIPT_SHA &&
            r["historical_run_common_sha256"] == WK08_COMMON_SHA && r["historical_joint_runner_sha256"] == WK08_JOINT_SHA ||
            error("WK08 historical reuse source differs")
        archived = wk08_json(r["evidence"]["historical_reconstructed_readback"])
        archived_binding = r["evidence"]["historical_reconstructed_readback"]
        portable_binding = r["evidence"]["portable_comparison"]
        archived_binding["sha256"] == WK08_HISTORICAL_PORTABLE_READBACK_SHA &&
            portable_binding["sha256"] == WK08_APPROVED_PORTABLE_COMPARISON_SHA ||
            error("WK08 independently admitted portable reuse evidence differs")
        archived["status"] == "HISTORICAL_ORIGINAL_CONSTRUCTION_ONLY" &&
            archived["consumer_commit"] == WK08_OLD_CONSUMER &&
            archived["AP2_sha256"] == PARENT_CASE_SHA && archived["profile_sha256"] == PARENT_PROFILE_SHA &&
            archived["columns"] == 311395 && archived["discrete_columns"] == 0 &&
            archived["optimizer_calls"] == 0 && archived["strength_rows"] == 0 &&
            archived["historical_g1_diagnostics_removed"] == 6216 &&
            archived["original_coordinate_bijection"] === true && archived["portable_reopened_exact"] === true ||
            error("WK08 archived portable original BASE identity differs")
        portable = wk08_json(portable_binding)
        inputs = portable["input_sha256"]
        evidence = current["evidence"]
        sides = ("historical_mof","current_mof","current_ledger")
        equal_group(key) = all(side -> portable[key][side] == portable[key]["current_ledger"], sides)
        portable["status"] == "EXACT_PORTABLE_ORIGINAL_OPERATING_MATCH" &&
            portable["historical_receipt_bound"] === true && portable["current_receipt_bound"] === true &&
            portable["optimizer_calls"] == 0 && portable["original_columns"] == 311395 &&
            portable["aliases"] == portable["verified_archive_aliases"] == 370346 &&
            current["semantic_aliases"] == portable["aliases"] && portable["different_row_signatures"] == 0 &&
            all(side -> portable["row_counts"][side] == current["original_scalar_rows"], sides) &&
            all(equal_group, ("affine_rows_and_multiplicity_sha256","bounds_sha256",
                "objective_sense_constant_coefficients_sha256")) &&
            inputs["historical_construction_receipt"] == archived_binding["sha256"] &&
            inputs["historical_mof"] == archived["jump_model_sha256"] &&
            inputs["historical_coordinates"] == archived["coordinate_map_sha256"] &&
            inputs["current_native_technical_receipt"] == readback_binding["sha256"] &&
            inputs["current_mof"] == evidence["jump_model"]["sha256"] &&
            inputs["current_aliases"] == evidence["original_semantic_aliases"]["sha256"] &&
            inputs["current_ledger"] == operating.original_operating_coefficients_sha256 ||
            error("WK08 exact portable BASE comparison does not bind both admitted originals")
    elseif r["endpoint_route"] == "ADMITTED_D1_FALLBACK"
        d1 = wk08_json(r["evidence"]["existing_d1_fallback_admission"])
        verify_wk08_authority(d1)
        d1["status"] == "READY_VERIFIED_REGISTERED" && d1["stage"] == "D1" &&
            d1["candidate_id"] == r["candidate_id"] && d1["route"] == r["route"] &&
            d1["current_base_readback_sha256"] == readback_binding["sha256"] &&
            d1["current_native_model_sha256"] == operating.native_model_sha256 &&
            d1["comparable_study_model_verified"] === true && d1["missing_endpoint_demonstrated"] === true &&
            !isempty(strip(d1["independent_reviewer"])) && d1["independent_reviewer"] != d1["producer"] ||
            error("WK08 fallback requires the existing separately admitted D1 BASE and a demonstrated missing endpoint")
        wk08_artifact(d1["evidence"]["missing_endpoint_basis"])
    else
        error("WK08 BASE endpoint route must be exact historical reuse or the existing admitted D1 fallback")
    end
    projection = if on_frozen_base
        evidence = current["evidence"]
        (; aliases_sha256=wk08_artifact(evidence["original_semantic_aliases"]).digest,
            cost_sha256=wk08_artifact(evidence["original_cost_coefficients"]).digest,
            original_scalar_rows=current["original_scalar_rows"])
    else
        nothing
    end
    return (; operating..., projection, regions, base_consumer, admission_sha256=binding["sha256"],
        current_readback_sha256=readback_binding["sha256"])
end

function require_wk08_same_family_a2(binding, family)
    a2 = wk08_json(binding)
    verify_wk08_authority(a2)
    a2["status"] == "READY_VERIFIED_REGISTERED" && a2["stage"] == "D1" &&
        a2["candidate_id"] == "P-Q70-WK08-DCP-C-" * family["target"] * "-A2-PSD" &&
        a2["alpha"] == 2 && a2["family"] == family &&
        !isempty(strip(a2["independent_reviewer"])) && a2["independent_reviewer"] != a2["producer"] ||
        error("WK08 A3 requires the exact admitted same-family A2")
    evidence = a2["evidence"]
    readback = wk08_json(evidence["independent_native_review"])
    readback["candidate_id"] == a2["candidate_id"] && readback["alpha"] == 2 &&
        readback["family"] == family && readback["original_strength_coefficients_verified"] === true &&
        readback["native_reopened"] === true && readback["optimizer_calls"] == 0 &&
        readback["discrete_columns"] == 0 || error("WK08 A2 original-coefficient gate differs")
    artifacts = readback["evidence"]
    for key in ("native_model", "coordinate_map", "original_strength_coefficients")
        wk08_artifact(artifacts[key])
    end
    if family["target"] == "G0"
        psd = wk08_json(artifacts["exact_psd_triangle_review"])
        psd["status"] == "PASS" && psd["blocks"] == 168 && psd["positions"] == 118104 &&
            psd["dimensions"] == Dict("37"=>168) && psd["sqrt2_used"] === false &&
            psd["native_task_sha256"] == artifacts["native_model"]["sha256"] &&
            psd["expected_psd_sha256"] == wk08_artifact(artifacts["expected_psd"]).digest &&
            psd["input_sha256"] == wk08_artifact(artifacts["native_psd_readback"]).digest ||
            error("WK08 paired G0 A2 independent unscaled triangle review differs")
    end
    return nothing
end

function build_registered_wk08_dcp_c(parent_path, native_csv_dir, cost_bridge, target, alpha;
                                      consumer_commit, selection_path, qref_path, custody,
                                      admitted_base=nothing, admitted_a2=nothing)
    target in ("BASE", "G1", "G0", "LOCAL", "M0-ALL") &&
        (target == "BASE" ? alpha == 1 : alpha in (2, 3)) ||
        error("Unregistered WK08 DCP-C technical comparison")
    occursin(r"\A[0-9a-f]{40}\z", consumer_commit) || error("Pin the current consumer commit")
    checkout = normpath(joinpath(@__DIR__, "..", ".."))
    readchomp(`git -C $checkout rev-parse HEAD`) == consumer_commit || error("WK08 consumer commit differs")
    isempty(readchomp(`git -C $checkout status --porcelain --untracked-files=no`)) ||
        error("WK08 requires the pinned tracked source without local edits")

    rights = wk08_json(custody)
    verify_wk08_custody(rights)
    data = read_registered_kw08_parent(parent_path)
    FP.paper_a_profile_identity(data) == PARENT_PROFILE_SHA || error("WK08 parent projected profile differs")
    spec = FP._paper_a_full37(data)
    variant = spec["variant"]
    week = spec["technical_week"]
    week["source_first"] == 1153 && week["source_last"] == 1320 &&
        variant["formulation"] == "G1" && variant["alpha"] == 1 &&
        get(data, "paper_a_ac_terminal_policy", nothing) === nothing || error("Original WK08 identity differs")
    week["operation_factor"] = 8760 / 168
    spec["registered_wk08_dcp_c"] = Dict("parent_case_sha256" => PARENT_CASE_SHA, "quota_pct" => 70,
        "domain" => "C", "powerflow" => "DCP")
    set_variant!(method, a) = begin
        variant["hours"], variant["alpha"], variant["formulation"] = 168, Float64(a), method
        spec["variant_sha256"] = FP._paper_a_full37_variant_digest(variant)
        for network in values(data["nw"])
            network["g_min"] = Float64(a)
            network["paper_a_extension"]["full37_specification"] = deepcopy(spec)
        end
        FP.paper_a_profile_identity(data)
    end
    base_profile = set_variant!("BASE", 1)
    input = RegisteredD24Renewables.load_wk08_inputs(native_csv_dir, cost_bridge, week)
    source_hashes = wk08_source_provenance(native_csv_dir, selection_path, qref_path, input.source_hashes)
    rights["source_hashes"] == source_hashes || error("WK08 source payload differs from the verified custody scope")

    family = nothing
    operating = nothing
    profile = base_profile
    if target != "BASE"
        admitted_base !== nothing || error("WK08 strength requires the independently admitted current BASE operating identity")
        operating = require_wk08_operating_base(admitted_base, consumer_commit, base_profile, source_hashes, custody; target)
        data["_paper_a_series_v1"] = true
        a2_profile = set_variant!(target, 2)
        reference = target == "G1" ? FP._paper_a_canonical_digest(
            Dict("regions" => operating.regions, "r" => ones(length(operating.regions)))) : nothing
        family = Dict("target" => target, "domain" => "C", "powerflow" => "DCP", "quota_pct" => 70,
            "operator" => "SERIES_V1", "policy" => "SERIES_PSD", "route" => WK08_ROUTES[target],
            "parent_case_sha256" => PARENT_CASE_SHA, "parent_profile_sha256" => PARENT_PROFILE_SHA,
            "a2_profile_sha256" => a2_profile, "base_profile_sha256" => base_profile,
            "base_operating_admission_sha256" => operating.admission_sha256,
            "current_base_readback_sha256" => operating.current_readback_sha256,
            "current_base_native_sha256" => operating.native_model_sha256,
            "current_base_coordinate_map_sha256" => operating.coordinate_map_sha256,
            "operating_region_order_sha256" => FP._paper_a_canonical_digest(operating.regions),
            "reference_sha256" => reference,
            "original_operating_coefficients_sha256" => operating.original_operating_coefficients_sha256,
            "source_hashes" => source_hashes,
            "consumer_commit" => consumer_commit)
        target in ("G1","G0","M0-ALL") && (family["frozen_base_consumer_commit"] = operating.base_consumer)
        if alpha == 3
            admitted_a2 !== nothing || error("WK08 A3 requires a pinned admitted A2")
            require_wk08_same_family_a2(admitted_a2, family)
            profile = set_variant!(target, 3)
        else
            profile = a2_profile
        end
    end

    data[FP._PAPER_A_PROFILE_KEY] = FP._PaperAProfileBinding("ap2:sha256:" * PARENT_CASE_SHA, profile)
    FP.prepare_paper_a_data!(data)
    FP.add_dimension!(data, :hour, 168)
    FP.add_dimension!(data, :scenario, Dict(1 => Dict{String,Any}("probability" => 1.0)))
    FP.add_dimension!(data, :year, 1; metadata=Dict{String,Any}("scale_factor" => 1.0))
    formulation = if target == "BASE"
        FP.NoGSCR()
    elseif target == "G1"
        FP.GershgorinGSCR()
    elseif target == "G0"
        FP.ExactPSDGSCR()
    elseif target == "LOCAL"
        FP.LocalRankOneGSCR(FP.ExactPSDGSCR())
    else
        FP.SeriesVectorGSCR(false)
    end
    template = RegisteredD24Expansion.operating_template(data, formulation)
    FP.scale_paper_a_costs!(data)
    model = JuMP.Model()
    JuMP.set_string_names_on_creation(model, false)
    pm = PM.instantiate_model(data, PM.DCPPowerModel,
        p -> FP.build_uc_gscr_block_integration(p; objective=false, template,
            defer_paper_a_strength=true, relax_block_variables=false, storage_terminal_policy=:none);
        jump_model=model, setting=Dict("output" => Dict("duals" => true)),
        ref_extensions=[FP.ref_add_gen!, FP.ref_add_storage!, FP.ref_add_ne_storage!, FP.ref_add_uc_gscr_block!])
    operating_region_order = copy(PM.ref(pm, 1, :paper_a_regional).regions)
    all(t -> PM.ref(pm, t, :paper_a_regional).regions == operating_region_order, PM.nw_ids(pm)) &&
        (operating === nothing || operating.regions == operating_region_order) ||
        error("WK08 constructed operating region order differs from the admitted BASE")
    expansion = RegisteredD24Expansion.attach!(pm, input)
    JuMP.relax_integrality(model)
    inventory = WeekStrengthAdmission.inventory(JuMP.backend(model); continuous=true)
    stage = alpha == 3 ? "D3" : "D1"
    return (; pm, expansion, profile, family, operating, target, route=WK08_ROUTES[target], stage, operating_region_order,
        alpha=target == "BASE" ? nothing : alpha, inventory, source_hashes,
        integer=false, pf="DCP", scenario="nominal", model_formulation=target,
        parent_case_sha256=PARENT_CASE_SHA, custody_sha256=custody["sha256"], solver_calls=0,
        rights="VERIFIED_LOCAL; PUBLIC_EXPORT_UNCLEARED")
end
