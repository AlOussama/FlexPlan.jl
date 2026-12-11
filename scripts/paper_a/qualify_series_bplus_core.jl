# Solver-free native qualification of one B+ D24 A2 core candidate.
include("qualify_series_s2.jl")
include("SeriesBPlusResultEvidence.jl")
include("RegisteredD24Evidence.jl")
using Dates: now, UTC

const BPLUS_CASE_SHA = "89d9cab1a8005ba411edfa76ddd5149357caa9dc6ebe63d75001cd92f779c5d3"
const BPLUS_HISTORICAL_NATIVE_ROOT =
    "E:/ResearchResults/FlexPlan_UC_GSCR/M2A_S3_S4_BPLUS_669D01D_20261205"
const BPLUS_BASE_OPERATIONAL = Dict(
    "C" => "faa05f695a180bc8cdf4a97b7df73f4078877a3f75c6f93f1e8140d9a7d68356",
    "I" => "2d670eb14b06dbd070ab1dcdff24b65277b69851707bffdd90fd9484817de169",
)
const BPLUS_BASE_COLUMNS = 44851
const BPLUS_LPACC_BASE_COLUMNS = 63691
const BPLUS_SOCWR_BASE_COLUMNS = 64051
const BPLUS_LPACC_BASE_QC_SHA = "2e4b7e58c8c8684d9470e116ea97cb415882171252c01822ea5c4b9ccde35b04"
const BPLUS_REFERENCE_SETTINGS_SHA = "55996d26ccda03bb840c44d48783e1771a89b720cf0bd3c674528c8da8975159"

function bplus_reference_options(path, domain, target;pf="DCP")
    if path === nothing
        return (;optimizer=nothing,objective_divisor=1.0,settings_reference_sha256=nothing)
    end
    native_sha(path)==BPLUS_REFERENCE_SETTINGS_SHA || error("historical settings digest mismatch")
    # Reuse the effective settings of the corresponding admitted backend and cell size.
    # Reading this receipt does not reuse an old execution ID or reservation.
    lpacc_edge = pf=="LPACC" && target in ("G0","LOCAL")
    lpacc_integer_strength = pf=="LPACC" && domain=="I" && target!="BASE"
    socwr_qcp = pf=="SOC-WR" && domain=="I" && target in ("G0","LOCAL","M0-ALL","G2")
    reference = if socwr_qcp || lpacc_integer_strength
        "D24-I-G0-A1"
    elseif pf in ("SOC-WR","QCRM")
        "D24-C-G0-A1"
    elseif lpacc_edge
        "D24-C-G1-A1"
    elseif target=="M0-ALL"
        domain=="C" ? "D24-C-BASE" : "D24-I-G0-A1"
    elseif target=="BASE"
        "D24-$domain-BASE"
    elseif target=="L-GERSH"
        "D24-$domain-G1-A1"
    else
        "D24-$domain-$target-A1"
    end
    cell=JSON.parsefile(path)["cells"][reference]
    solver=(pf in ("SOC-WR","QCRM") && !socwr_qcp) || (domain=="C" && target in ("LOCAL","G0") && !lpacc_edge) ?
        MosekTools.Optimizer : Gurobi.Optimizer
    settings=copy(cell["production_solver_settings"])
    if socwr_qcp || lpacc_integer_strength
        settings["MIPGap"]=1e-4
        settings["NumericFocus"]=2
    elseif pf in ("SOC-WR","QCRM")
        settings["MSK_DPAR_INTPNT_CO_TOL_REL_GAP"]=1e-4
        if domain=="I"
            settings["MSK_DPAR_OPTIMIZER_MAX_TIME"]=7200
            settings["MSK_DPAR_MIO_TOL_REL_GAP"]=1e-4
        end
    end
    if pf=="LPACC" && domain=="C"
        settings["QCPDual"]=1
    end
    # Use the largest binary divisor that keeps the smallest D24 cost (365) above the native floor.
    divisor = pf in ("SOC-WR","QCRM") || (pf=="LPACC" && target!="BASE") ? 2.0^16 : cell["objective_divisor"]
    return (;optimizer=JuMP.optimizer_with_attributes(solver,settings...),
        objective_divisor=divisor,settings_reference_sha256=BPLUS_REFERENCE_SETTINGS_SHA)
end

function verify_bplus_threshold(built;certificate_rows=NamedTuple[], original_columns=nothing)
    pm = built.pm
    built.target=="BASE" && return 0
    if built.target=="L-GERSH"
        certificates = pm.ext[:paper_a_certificates]
        sort!(collect(keys(certificates))) == collect(1:24) || error("incomplete L-GERSH hours")
        for nw in 1:24
            certificate = certificates[nw]
            certificate.kind=="L-GERSH" && length(certificate.rows)==71 ||
                error("incomplete L-GERSH focal or background rows")
            for (i,row) in enumerate(certificate.rows)
                object = JuMP.constraint_object(row)
                terms,constant = G3Readback.coefficients(object.func,column_id)
                iszero(constant) || error("L-GERSH configured row constant was not normalized")
                coefficients = [[column,value] for (column,value) in sort!(collect(terms);by=first)]
                push!(certificate_rows,(;hour=nw,role=i<=37 ? "focal" : "background",index=i,
                    coefficients,lower=object.set.lower))
            end
        end
        return length(certificate_rows)
    end
    if built.target in ("G1","G2")
        for nw in 1:24
            x = FP._paper_a_online_expressions!(pm,nw)
            rows,expected = if built.target=="G1"
                c = PM.con(pm,nw,:gscr_gershgorin_sufficient)
                ([c[r] for r in x.regions],x.b_src .- 2 .* x.p_fl)
            else
                weights=FP._paper_a_full37(pm.data)["g2_r"]
                passive=PM.ref(pm,nw,:paper_a_regional).B0
                any(!iszero(passive[i,j]) && weights[i]!=weights[j]
                    for j in eachindex(weights) for i in 1:(j-1)) ||
                    error("G2 weights are constant on every AC component")
                expressions=[sum(weights[j]*(x.B[i,j]-(i==j ? 2*x.p_fl[i] : 0.0))
                    for j in eachindex(weights)) for i in eachindex(weights)]
                (pm.ext[:paper_a_certificates][nw].rows,expressions)
            end
            all(JuMP.isequal_canonical(JuMP.constraint_object(row).func -
                JuMP.constraint_object(row).set.lower, expression)
                for (row,expression) in zip(rows,expected)) ||
                error("B+ original-coordinate certificate coefficients differ at $nw")
            length(rows)==length(expected)==37 || error("incomplete certificate at $nw")
            for (i,row) in enumerate(rows)
                object=JuMP.constraint_object(row)
                terms,constant=G3Readback.coefficients(object.func,column_id)
                coefficients=[[column,value] for (column,value) in sort!(collect(terms);by=first)]
                push!(certificate_rows,(;hour=nw,region_index=i,coefficients,
                    lower=object.set.lower-constant))
            end
        end
        return 24*37
    end
    certificates = pm.ext[:paper_a_certificates]
    sort!(collect(keys(certificates))) == collect(1:24) || error("incomplete strength hours")
    total = 0
    for (nw, cert) in certificates
        x = FP._paper_a_online_expressions!(pm,nw)
        buses = eachindex(x.p_fl)
        if built.target == "M0-ALL"
            for i in buses
                row = JuMP.constraint_object(cert.rows[i])
                actual = JuMP.AffExpr(row.func.constant - row.set.value)
                for (v,c) in row.func.terms
                    original_count = built.pf=="QCRM" ? original_columns :
                        built.pf=="SOC-WR" ? BPLUS_SOCWR_BASE_COLUMNS :
                        built.pf=="LPACC" ? BPLUS_LPACC_BASE_COLUMNS : BPLUS_BASE_COLUMNS
                    column_id(v)<=original_count && JuMP.add_to_expression!(actual,c,v)
                end
                JuMP.isequal_canonical(actual,-2*x.p_fl[i]) ||
                    error("M0 original-coordinate threshold mismatch at $nw/$i")
                total += 1
            end
            continue
        end
        blocks = built.target == "LOCAL" ? cert.blocks : [cert]
        for (focal,block) in enumerate(blocks)
            actual_diagonal = if block.kind=="G3"
                diagonals = copy(block.residue)
                for (k,(i,j)) in enumerate(block.edges)
                    diagonals[i] += block.q[k,1]
                    diagonals[j] += block.q[k,2]
                end
                diagonals
            else
                diag(psd_matrix(block))
            end
            for i in buses
                exposure = built.target=="G0" || i==focal ? 2*x.p_fl[i] : JuMP.AffExpr(0.0)
                JuMP.isequal_canonical(actual_diagonal[i],x.B[i,i]-exposure) ||
                    error("strength diagonal mismatch at $nw/$focal/$i")
                total += 1
            end
        end
    end
    return total
end

function qualify_bplus_core(config, domain, target, out, settings_path=nothing, local_reference_path=nothing;
                            pf="DCP", prepared_case_path=config["case"], qcrm_base_dir=nothing)
    domain in ("C","I") || error("expected decision domain C or I")
    (pf=="DCP" && target in ("LOCAL","G0","M0-ALL","G1","G2","L-GERSH")) ||
        (pf=="LPACC" && target in ("BASE","G1","G0","LOCAL","M0-ALL","G2")) ||
        (pf=="SOC-WR" && target in ("BASE","G1","G0","LOCAL","M0-ALL","G2")) ||
        (pf=="QCRM" && domain=="C" && target in ("BASE","G1","G0","LOCAL","M0-ALL")) ||
        error("unknown nominated B+ D24 target")
    out = realpath(out)
    custody_prefix = pf=="QCRM" ?
        "E:/RESEARCHRESULTS/FLEXPLAN_UC_GSCR/M2A_S3_S4_BPLUS_REDUCED_20261211/" :
        "D:/RESEARCHRESULTS/FLEXPLAN_UC_GSCR/M2A_S3_S4_BPLUS_669D01D_20261205/"
    startswith(uppercase(replace(out,'\\'=>'/')),custody_prefix) ||
        error("qualification evidence must be inside the authorized B+ account")
    diskstat(out).available >= 8 * 2^30 || error("insufficient qualification-drive headroom")
    preflight_path = joinpath(out,"preflight.json")
    ispath(preflight_path) && error("qualification directory is already in use")
    options=bplus_reference_options(settings_path,domain,target;pf)
    case_sha = pf=="DCP" ? BPLUS_CASE_SHA :
        "d6e00d50680ee2e03581123ec07ff47f139005e9e6897176c742891bc8df7dde"
    qcrm_comparison = pf=="QCRM" && target!="BASE"
    qcrm_comparison == !isnothing(qcrm_base_dir) || error("QCRM strength qualification requires its BASE qualification")
    base = if qcrm_comparison
        receipt = JSON.parsefile(joinpath(qcrm_base_dir,"qualification.json"))
        receipt["target"]=="BASE" && receipt["domain"]=="C" &&
            receipt["source_case_sha256"]==case_sha && receipt["optimizer_calls"]==0 &&
            receipt["status"]=="SCOPED_NATIVE_TRANSMISSION_PASS" ||
            error("QCRM BASE qualification does not match the candidate")
        receipt
    end
    base_native = if qcrm_comparison
        path = joinpath(qcrm_base_dir,"native","native_probe_receipt.json")
        native_sha(path)==base["native_receipt_sha256"] || error("QCRM BASE native reference digest differs")
        receipt = JSON.parsefile(path)
        haskey(receipt,"original_quadratic_coordinate_sha256") && receipt["target"]=="BASE" ||
            error("QCRM BASE native source coordinates are missing")
        receipt
    end
    build_alpha = target=="BASE" ? 1 : 2
    report = Dict{String,Any}("build_start_ns"=>time_ns(),"optimizer_calls"=>0,
        "status"=>"BUILD_STARTED","operator"=>"SERIES_V1","policy"=>"SERIES_PSD",
        "alpha"=>(target=="BASE" ? nothing : 2),"domain"=>domain,"target"=>target,"source_case_sha256"=>case_sha,
        "settings_reference_sha256"=>options.settings_reference_sha256)
    native_json(preflight_path,report)
    build_start_utc=string(now(UTC))*"Z"
    build_end_utc=nothing
    try
        built = build_prepared_d24(prepared_case_path,case_sha,config["native_csv_dir"],
            config["cost_bridge"],target,build_alpha,domain=="I";series=target!="BASE",bplus_core=true,
            local_reference_path,pf)
        build_end_utc=string(now(UTC))*"Z"
        excluded_rows = target=="G1" ? [row for nw in FP.nw_ids(built.pm)
            for row in values(PM.con(built.pm,nw,:gscr_gershgorin_sufficient))] : ()
        original_count = if pf=="DCP"
            BPLUS_BASE_COLUMNS
        elseif pf=="LPACC"
            BPLUS_LPACC_BASE_COLUMNS
        elseif pf=="SOC-WR"
            BPLUS_SOCWR_BASE_COLUMNS
        elseif qcrm_comparison
            base_native["mapped_original_variables"]
        else
            length(JuMP.all_variables(built.pm.model))
        end
        report["original_variable_count"]=original_count
        canonical = operational_signature(built,original_count;excluded_rows)
        if pf=="DCP"
            canonical.count==58827 && canonical.sha256==BPLUS_BASE_OPERATIONAL[domain] ||
                error("operational constraints, original domains or objective differ from BASE")
        else
            length(built.expansion.projects)==74 || error("AC model requires the original expansion")
            if pf=="LPACC"
                base_sha = domain=="C" ? "4666771eefcdc710811016e8e4c2c3909ae5ce7acb26b4349864502712624007" :
                    "7da39577a1fe2c2461b2b2f19b67e07a29a2c11463df468ad15bd18e6b815491"
                canonical.count==86859 && canonical.sha256==base_sha ||
                    error("LPACC operating rows, original domains or objective differ from BASE")
            end
            coordinates=RegisteredD24Evidence.original_coordinates(built)
            path=joinpath(out,"original_variable_coordinates.csv")
            CSV.write(path,coordinates)
            report["original_coordinate_sha256"]=native_sha(path)
        end
        report["operational_identity"] = canonical
        if qcrm_comparison
            canonical.count==base["operational_identity"]["count"] &&
                canonical.sha256==base["operational_identity"]["sha256"] ||
                error("QCRM original scalar operations, domains or objective differ from BASE")
        end
        if pf=="SOC-WR" && domain=="I"
            canonical.count==90435 &&
                canonical.sha256=="98f0b3e5b2c599db46d23496beb9f0e2a8c3f2d86834569eb8a741f30047cd87" ||
                error("SOC-WR-I original operations, domains or objective differ from I-BASE")
        end
        if pf=="SOC-WR" && domain=="C"
            canonical.count==90435 &&
                canonical.sha256=="155fd8096c6e4497f6ff0f7eddc2d9a5d02ea827a6c59c78431f0441cf90f565" ||
                error("SOC-WR original scalar operations, domains or objective differ from BASE")
        end
        report["anchor"] = verify_policy_rows(built,nothing,nothing)
        if target=="L-GERSH"
            report["local_reference_sha256"] = native_sha(local_reference_path)
        end
        certificate_rows=NamedTuple[]
        report["threshold_checks"] = verify_bplus_threshold(built;certificate_rows,original_columns=original_count)
        if !isempty(certificate_rows)
            path=joinpath(out,"original_certificate_rows.json")
            native_json(path,Dict("target"=>target,"rows"=>certificate_rows,
                "g2_ordered_weights_sha256"=>target=="G2" ?
                    FP._paper_a_full37(built.pm.data)["g2_r_sha256"] : nothing))
            report["original_certificate_rows_sha256"]=native_sha(path)
        end
        report["build_check_wall_s"] = (time_ns()-report["build_start_ns"])/1e9
        probe = probe_d24_native!(built,joinpath(out,"native");case_sha256=case_sha,
            optimizer=options.optimizer,objective_divisor=options.objective_divisor,allow_bplus_d=pf!="QCRM")
        if pf=="SOC-WR" && domain=="I"
            probe.receipt["original_angle_rows_sha256"]=="1dcdca3a518766a2d70e7ee8cf0508c2c7e5893c189458d74ccab0452bf92352" ||
                error("SOC-WR-I angle rows differ from I-BASE")
            if target in ("G0","LOCAL","M0-ALL","G2")
                base_cones = joinpath(BPLUS_HISTORICAL_NATIVE_ROOT,"P1_C1_SOCWR_I_BASE_NATIVE_01","native","socwr_operating_cones.json")
                native_sha(base_cones)=="9cf5a30a32dc25e6fafeb52b3a8dd254868e664278349de6c48eeef4aff8ca7e" ||
                    error("SOC-WR-I BASE cone reference differs")
                signature(path) = sort!([repr((row["kind"],
                    [(c["cols"],c["vals"],c["constant"]) for c in row["coordinates"]]))
                    for row in JSON.parsefile(path)])
                signature(base_cones)==signature(joinpath(out,"native","socwr_lifted_operating_cones.json")) ||
                    error("SOC-WR-I lifted operating coefficients differ from BASE")
            else
                probe.receipt["operating_cones_sha256"]=="9cf5a30a32dc25e6fafeb52b3a8dd254868e664278349de6c48eeef4aff8ca7e" ||
                    error("SOC-WR-I operating cones differ from I-BASE")
            end
        end
        if pf=="SOC-WR" && domain=="C"
            base_cone_sha = "9cf5a30a32dc25e6fafeb52b3a8dd254868e664278349de6c48eeef4aff8ca7e"
            probe.receipt["original_angle_rows_sha256"]=="1dcdca3a518766a2d70e7ee8cf0508c2c7e5893c189458d74ccab0452bf92352" ||
                error("SOC-WR native angle rows differ from BASE")
            if target=="LOCAL"
                base_cones = joinpath(BPLUS_HISTORICAL_NATIVE_ROOT,"P1_C1_SOCWR_C_BASE_NATIVE_05","native","socwr_operating_cones.json")
                native_sha(base_cones)==base_cone_sha || error("SOC-WR BASE cone reference differs")
                signature(path) = sort!([repr((row["kind"],
                    [(c["cols"],c["vals"],c["constant"]) for c in row["coordinates"]]))
                    for row in JSON.parsefile(path)])
                signature(base_cones)==signature(joinpath(out,"native","socwr_operating_cones.json")) ||
                    error("SOC-WR operating cone coefficients differ from BASE")
                report["operating_cones_match_base_after_native_reindexing"] = true
            else
                probe.receipt["operating_cones_sha256"]==base_cone_sha ||
                    error("SOC-WR native operating cones differ from BASE")
            end
        end
        if pf=="LPACC"
            probe.receipt["explicit_quadratic_rows"]==3744 &&
                probe.receipt["original_quadratic_coordinate_sha256"]==BPLUS_LPACC_BASE_QC_SHA ||
                error("LPACC operating quadratic rows differ from BASE")
        end
        if qcrm_comparison
            base_native_dir = joinpath(qcrm_base_dir,"native")
            for (file,key) in (("qcrm_operating_cones.json","operating_cones_sha256"),
                    ("qcrm_original_quadratics.json","original_quadratic_coordinate_sha256"),
                    ("qcrm_original_small_scalar_rows.json","original_small_scalar_rows_sha256"),
                    ("socwr_original_angle_rows.json","original_angle_rows_sha256"))
                base_file = joinpath(base_native_dir,file)
                native_sha(base_file)==base_native[key] || error("QCRM BASE coordinate evidence differs: $file")
                current_file = joinpath(out,"native",file)
                if key=="operating_cones_sha256"
                    # Indices of native cones and affine expressions may move when strength is added.
                    cone_signature(path) = sort!([repr((row["kind"],
                        [(c["cols"],c["vals"],c["constant"]) for c in row["coordinates"]]))
                        for row in JSON.parsefile(path)])
                    cone_signature(current_file)==cone_signature(base_file) ||
                        error("QCRM operating cones differ from BASE")
                elseif key=="original_quadratic_coordinate_sha256"
                    source_signature(path) = sort!([repr((row["kind"],row["sense"],row["row"],
                        row["quadratic"],row["affine"],row["constant"],row["rhs"]))
                        for row in JSON.parsefile(path)])
                    source_signature(current_file)==source_signature(base_file) ||
                        error("QCRM original quadratics differ from BASE")
                else
                    native_sha(current_file)==base_native[key] || error("QCRM original scaled rows differ from BASE")
                end
            end
            report["qcrm_base_native_model_content_sha256"]=base_native["native_model_content_sha256"]
        end
        report["native_receipt_sha256"] = native_sha(joinpath(out,"native","native_probe_receipt.json"))
        proof_dir=mkdir(joinpath(out,"no_result_export"))
        export_proof=SeriesBPlusResultEvidence.capture!(proof_dir,probe.model;
            integer=domain=="I",attempt_id=domain*"-"*target,route="P1_ATTACH_ONLY",
            objective_divisor=options.objective_divisor,identity=Dict(
                "native_model_content_sha256"=>probe.receipt["native_model_content_sha256"],
                "column_map_sha256"=>probe.receipt["column_map_sha256"]))
        availability=JSON.parsefile(export_proof)
        availability["termination_status"]=="OPTIMIZE_NOT_CALLED" && availability["native_result_count"]==0 ||
            error("solver-free attachment must have no optimization result")
        report["no_result_export_sha256"]=native_sha(export_proof)
        report["status"] = probe.receipt["status"]
    catch e
        report["status"] = "FAILED_PRESERVED"
        report["error"] = sprint(showerror,e)
        rethrow()
    finally
        report["wall_s"] = (time_ns()-report["build_start_ns"])/1e9
        native_json(joinpath(out,"qualification.json"),report)
        native_json(joinpath(out,"measured_phases.json"),Dict(
            "build_start_utc"=>build_start_utc,"build_end_utc"=>build_end_utc,
            "optimizer_start_utc"=>nothing,"optimizer_end_utc"=>nothing))
    end
    return report
end

if abspath(PROGRAM_FILE)==@__FILE__
    length(ARGS) in (4,5,6,7,8) ||
        error("Usage: qualify_series_bplus_core.jl FROZEN_S2_INPUT_CONFIG C|I TARGET E_OUTPUT [FROZEN_SETTINGS_REFERENCE] [LOCAL_FIXED_REFERENCE]")
    if length(ARGS) in (7,8) && ARGS[7] in ("SOC-WR","QCRM")
        qualify_bplus_core(JSON.parsefile(ARGS[1]),ARGS[2:5]...;pf=ARGS[7],prepared_case_path=ARGS[6],
            qcrm_base_dir=length(ARGS)==8 ? ARGS[8] : nothing)
    elseif length(ARGS)==6 && ARGS[3] in ("BASE","G1","G0","LOCAL","M0-ALL","G2") &&
            endswith(lowercase(ARGS[6]), "case.json")
        qualify_bplus_core(JSON.parsefile(ARGS[1]),ARGS[2:5]...;pf="LPACC",prepared_case_path=ARGS[6])
    else
        qualify_bplus_core(JSON.parsefile(ARGS[1]),ARGS[2:end]...)
    end
end
