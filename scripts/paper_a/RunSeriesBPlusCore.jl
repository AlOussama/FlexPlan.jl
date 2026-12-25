# Included by the existing D24 runner. The historic account is never read for charges.
include("SeriesBPlusResultEvidence.jl")
include("build_registered_wk08_dcp_c.jl")
using Dates: now, UTC

const BPLUS_AUTHORITY = "669d01d26705a3653a3ee7540041b3f095054ba2"
const BPLUS_REGISTER_BLOB = "31f84f509ac4bf4582436ce680b1fd609fea2755"
const BPLUS_CORE_ACCOUNT = "M2A_S3_S4_BPLUS_669D01D_20261205"
const BPLUS_LEGACY_ROOT = "E:/ResearchResults/FlexPlan_UC_GSCR/" * BPLUS_CORE_ACCOUNT
const BPLUS_NEW_ROOT = "D:/ResearchResults/FlexPlan_UC_GSCR/" * BPLUS_CORE_ACCOUNT
const BPLUS_REDUCED_ROOT = "E:/ResearchResults/FlexPlan_UC_GSCR/M2A_S3_S4_BPLUS_REDUCED_20261211"
const BPLUS_T02_POSITION = "P-Q70-D24-DCP-C-LOCAL-A2-PSD-EXACT_PSD"
const BPLUS_T02_CASE_SHA = "89d9cab1a8005ba411edfa76ddd5149357caa9dc6ebe63d75001cd92f779c5d3"
const BPLUS_CORE_TARGETS = Dict(
    BPLUS_T02_POSITION => ("C","LOCAL","mosek",1800),
    "P-Q70-D24-DCP-C-G0-A2-PSD-EXACT_PSD" => ("C","G0","mosek",1800),
    "P-Q70-D24-DCP-C-M0-ALL-A2-PSD" => ("C","M0-ALL","gurobi",1800),
    "P-Q70-D24-DCP-I-LOCAL-A2-PSD-EXACT_COMPLETE_EDGE_SOC" => ("I","LOCAL","gurobi",7200),
    "P-Q70-D24-DCP-I-G0-A2-PSD-EXACT_COMPLETE_EDGE_SOC" => ("I","G0","gurobi",7200),
    "P-Q70-D24-DCP-I-M0-ALL-A2-PSD-EXACT_COUNT_BITS" => ("I","M0-ALL","gurobi",7200),
    "P-Q70-D24-DCP-C-G1-A2-PSD" => ("C","G1","gurobi",1800),
    "P-Q70-D24-DCP-C-G2-A2-PSD" => ("C","G2","gurobi",1800),
    "P-Q70-D24-DCP-I-G1-A2-PSD" => ("I","G1","gurobi",7200),
    "P-Q70-D24-DCP-I-G2-A2-PSD" => ("I","G2","gurobi",7200),
    "P-Q70-D24-DCP-C-L-GERSH-A2-PSD" => ("C","L-GERSH","gurobi",1800),
    "P-Q70-D24-DCP-I-L-GERSH-A2-PSD" => ("I","L-GERSH","gurobi",7200),
    "P-Q70-D24-LPACC-C-BASE-NA-PSD" => ("C","BASE","gurobi",1800),
    "P-Q70-D24-LPACC-C-G1-A2-PSD" => ("C","G1","gurobi",1800),
    "P-Q70-D24-LPACC-C-G0-A2-PSD" => ("C","G0","gurobi",1800),
    "P-Q70-D24-LPACC-C-LOCAL-A2-PSD" => ("C","LOCAL","gurobi",1800),
    "P-Q70-D24-LPACC-C-M0-ALL-A2-PSD" => ("C","M0-ALL","gurobi",1800),
    "P-Q70-D24-LPACC-C-G2-A2-PSD" => ("C","G2","gurobi",1800),
    "P-Q70-D24-LPACC-I-BASE-NA-PSD" => ("I","BASE","gurobi",7200),
    "P-Q70-D24-LPACC-I-G1-A2-PSD" => ("I","G1","gurobi",7200),
    "P-Q70-D24-LPACC-I-G0-A2-PSD" => ("I","G0","gurobi",7200),
    "P-Q70-D24-LPACC-I-LOCAL-A2-PSD" => ("I","LOCAL","gurobi",7200),
    "P-Q70-D24-LPACC-I-M0-ALL-A2-PSD" => ("I","M0-ALL","gurobi",7200),
    "P-Q70-D24-LPACC-I-G2-A2-PSD" => ("I","G2","gurobi",7200),
    "P-Q70-D24-SOC-WR-C-BASE-NA-PSD" => ("C","BASE","mosek",1800),
    "P-Q70-D24-SOC-WR-I-BASE-NA-PSD" => ("I","BASE","mosek",7200),
    "P-Q70-D24-SOC-WR-I-G1-A2-PSD" => ("I","G1","mosek",7200),
    "P-Q70-D24-SOC-WR-I-G0-A2-PSD" => ("I","G0","gurobi",7200),
    "P-Q70-D24-SOC-WR-I-LOCAL-A2-PSD" => ("I","LOCAL","gurobi",7200),
    "P-Q70-D24-SOC-WR-I-M0-ALL-A2-PSD" => ("I","M0-ALL","gurobi",7200),
    "P-Q70-D24-SOC-WR-I-G2-A2-PSD" => ("I","G2","gurobi",7200),
    "P-Q70-D24-SOC-WR-C-G1-A2-PSD" => ("C","G1","mosek",1800),
    "P-Q70-D24-SOC-WR-C-G0-A2-PSD" => ("C","G0","mosek",1800),
    "P-Q70-D24-SOC-WR-C-LOCAL-A2-PSD" => ("C","LOCAL","mosek",1800),
    "P-Q70-D24-SOC-WR-C-M0-ALL-A2-PSD" => ("C","M0-ALL","mosek",1800),
    "P-Q70-D24-SOC-WR-C-G2-A2-PSD" => ("C","G2","mosek",1800),
    "P-Q70-D24-QCRM-C-BASE-NA-PSD" => ("C","BASE","mosek",1800),
    "P-Q70-D24-QCRM-C-G1-A2-PSD" => ("C","G1","mosek",1800),
    "P-Q70-D24-QCRM-C-G0-A2-PSD" => ("C","G0","mosek",1800),
    "P-Q70-D24-QCRM-C-LOCAL-A2-PSD" => ("C","LOCAL","mosek",1800),
    "P-Q70-D24-QCRM-C-M0-ALL-A2-PSD" => ("C","M0-ALL","mosek",1800),
    "P-Q70-WK08-DCP-C-G1-A2-PSD" => ("C","G1","gurobi",3600),
    "P-Q70-WK08-DCP-C-G0-A2-PSD" => ("C","G0","mosek",3600),
    "P-Q70-WK08-DCP-C-LOCAL-A2-PSD" => ("C","LOCAL","mosek",3600),
    "P-Q70-WK08-DCP-C-M0-ALL-A2-PSD" => ("C","M0-ALL","gurobi",3600),
    "P-Q70-WK08-DCP-C-G1-A3-PSD" => ("C","G1","gurobi",3600),
    "P-Q70-WK08-DCP-C-G0-A3-PSD" => ("C","G0","mosek",3600),
    "P-Q70-WK08-DCP-C-LOCAL-A3-PSD" => ("C","LOCAL","mosek",3600),
    "P-Q70-WK08-DCP-C-M0-ALL-A3-PSD" => ("C","M0-ALL","gurobi",3600),
)
const BPLUS_IMPLEMENTED_WAVE_CAPS=Dict("A1"=>5400,"A2"=>21600,"B1"=>36000,"C1"=>162000,"D1"=>18000,"D3"=>14400)
bplus_week(position) = startswith(position,"P-Q70-WK08-DCP-C-")

function bplus_powerflow(position)
    startswith(position,"P-Q70-D24-LPACC-") && return "LPACC"
    startswith(position,"P-Q70-D24-SOC-WR-") && return "SOC-WR"
    startswith(position,"P-Q70-D24-QCRM-") && return "QCRM"
    return "DCP"
end

function bplus_stage(position)
    domain,target,_,_=BPLUS_CORE_TARGETS[position]
    bplus_week(position) && return occursin("-A3-",position) ? "D3" : "D1"
    bplus_powerflow(position)!="DCP" && return "C1"
    target in ("G1","G2","L-GERSH") && return "B1"
    return domain=="C" ? "A1" : "A2"
end

function bplus_registration(path,digest,position)
    haskey(BPLUS_CORE_TARGETS,position) || error("outside the implemented B+ route set")
    native_sha(path)==digest || error("B+ registration identity differs")
    gate = JSON.parsefile(path)
    gate["authority"]==BPLUS_AUTHORITY && gate["register_blob"]==BPLUS_REGISTER_BLOB &&
        gate["account"]==BPLUS_CORE_ACCOUNT && gate["candidate_id"]==position &&
        gate["status"]=="READY_VERIFIED_REGISTERED" && !isempty(gate["independent_reviewer"]) ||
        error("actual independent B+ T-FREEZE and registration are required")
    for (name,expected) in pairs((source_custody="VERIFIED",rights="VERIFIED_LOCAL",
            no_repeat="PASS_NEW_DISTINCT_SERIES_IDENTITY",export_contract="VERIFIED_CONTRACT_21"))
        gate[string(name)]==expected || error("B+ registration predicate pending: $name")
    end
    domain,target,_,_=BPLUS_CORE_TARGETS[position]
    route = if bplus_week(position)
        gate["reduced_authority"]==WK08_REDUCED_PRIORITY || error("WK08 reduced authority differs")
        WK08_ROUTES[target]
    elseif bplus_powerflow(position)=="QCRM"
        Dict("BASE"=>"QCRM_EXACT_OPERATING_CONES_NO_STRENGTH",
            "G1"=>"QCRM_EXACT_OPERATING_CONES_AFFINE_D_GE_ALPHA_P",
            "G0"=>"QCRM_EXACT_OPERATING_CONES_PSD",
            "LOCAL"=>"QCRM_EXACT_OPERATING_CONES_EDGE_SOC",
            "M0-ALL"=>"QCRM_MCCORMICK_OUTER_PLUS_QUALIFIED_POINT")[target]
    elseif target=="BASE" && bplus_powerflow(position)=="SOC-WR"
        "SOC_WR_EXACT_OPERATING_CONES_NO_STRENGTH"
    elseif target=="G1" && bplus_powerflow(position)=="SOC-WR"
        "SOC_WR_EXACT_OPERATING_CONES_AFFINE_D_GE_ALPHA_P"
    elseif bplus_powerflow(position)=="SOC-WR" && domain=="I"
        target=="M0-ALL" ? "SOC_WR_EXACT_OPERATING_QCP_AND_COUNT_BITS" :
            target=="G2" ? "SOC_WR_EXACT_OPERATING_QCP_AND_FIXED_R" :
            "SOC_WR_EXACT_OPERATING_QCP_AND_EDGE_SOC"
    elseif bplus_powerflow(position)=="SOC-WR"
        target=="LOCAL" ? "SOC_WR_EXACT_OPERATING_CONES_EDGE_SOC" :
            target=="G0" ? "SOC_WR_EXACT_OPERATING_CONES_PSD" :
            target=="M0-ALL" ? "SOC_WR_MCCORMICK_OUTER_PLUS_QUALIFIED_POINT" :
            "SOC_WR_INHERITED_FIXED_R"
    elseif target=="BASE" && bplus_powerflow(position)=="LPACC"
        "LPACC_EXACT_OPERATING_QCP_NO_STRENGTH"
    elseif target=="G1" && bplus_powerflow(position)=="LPACC"
        "LPACC_QCP_AFFINE_D_GE_ALPHA_P"
    elseif target in ("G0","LOCAL") && bplus_powerflow(position)=="LPACC"
        "LPACC_QCP_EXACT_COMPLETE_EDGE_SOC"
    elseif target=="M0-ALL" && bplus_powerflow(position)=="LPACC"
        domain=="I" ? "LPACC_QCP_EXACT_COUNT_BITS" : "LPACC_QCP_MCCORMICK_OUTER_PLUS_QUALIFIED_POINT"
    elseif target=="G2" && bplus_powerflow(position)=="LPACC"
        "LPACC_QCP_INHERITED_FIXED_R"
    elseif target=="G1"
        "AFFINE_D_GE_ALPHA_P"
    elseif target=="G2"
        "INHERITED_FIXED_R"
    elseif target=="L-GERSH"
        gate["local_reference_sha256"]==BPLUS_D24_LOCAL_REFERENCE_SHA ||
            error("L-GERSH registration reference differs")
        "FIXED_TARGET_LOCAL_WEIGHTS"
    elseif target=="M0-ALL"
        domain=="C" ? "MCCORMICK_OUTER_PLUS_QUALIFIED_POINT" : "EXACT_COUNT_BITS"
    else
        domain=="C" ? "EXACT_PSD" : "EXACT_COMPLETE_EDGE_SOC"
    end
    gate["route"]==route && gate["stage"]==bplus_stage(position) ||
        error("B+ registered route or wave differs from the authorized target")
    evidence=gate["evidence"]
    for requirement in ("independent_native_review","independent_result_export_review",
                        "same_family_no_repeat_review","source_rights_and_custody")
        artifact=evidence[requirement]
        native_sha(realpath(artifact["path"]))==artifact["sha256"] ||
            error("registered evidence differs: $requirement")
    end
    gate
end

function verify_bplus_execution_sources(gate; t02=false)
    repo = normpath(joinpath(@__DIR__,"..",".."))
    readchomp(`git -C $repo rev-parse HEAD`)==gate["consumer_commit"] &&
        success(`git -C $repo diff --quiet HEAD --`) || error("B+ consumer source differs from T-FREEZE")
    required = ("run_registered_d24.jl","RunSeriesBPlusCore.jl","SeriesBPlusResultEvidence.jl",
        "Measure-SeriesBPlusRun.ps1","build_registered_d24.jl","probe_registered_d24_native.jl")
    if t02
        required = (required...,"RegisteredD24Evidence.jl","RegisteredOriginalCoordinates.jl","AP3Pipeline.jl",
            "SeriesBPlusWallGuard.cs")
    elseif bplus_powerflow(gate["candidate_id"])=="QCRM"
        required = (required...,"QCRMCurrentRows.jl")
    elseif bplus_week(gate["candidate_id"])
        required = (required...,"build_registered_wk08_dcp_c.jl","qualify_wk08_base_native.jl",
            "RegisteredOriginalCoordinates.jl","RegisteredD24Expansion.jl","RegisteredD24Evidence.jl")
        occursin("-G1-",gate["candidate_id"]) && (required=(required...,"qualify_wk08_g1_native.jl"))
        occursin(r"-(G0|M0-ALL)-",gate["candidate_id"]) &&
            (required=(required...,"qualify_wk08_psd_vector_native.jl"))
    end
    hashes = gate["source_file_hashes"]
    all(name -> haskey(hashes, "scripts/paper_a/"*name),required) || error("incomplete B+ source manifest")
    all(native_sha(joinpath(repo,path))==hash for (path,hash) in hashes) ||
        error("B+ execution source hash mismatch")
    project = realpath(joinpath(repo,"Project.toml"))
    manifest = joinpath(repo,"Manifest-v$(VERSION.major).$(VERSION.minor).toml")
    string(VERSION)==gate["julia_version"] && realpath(Base.active_project())==project &&
        native_sha(project)==gate["julia_project_sha256"] &&
        native_sha(manifest)==gate["julia_manifest_sha256"] &&
        native_sha(joinpath(Sys.BINDIR,Base.julia_exename()))==gate["julia_executable_sha256"] ||
        error("B+ Julia environment differs from T-FREEZE")
end

function verify_wk08_g1_preoptimization_abort(attempt,proof)
    # #038 reserved its directory before a metadata type error. Preserve it as
    # a consumed slot without manufacturing an optimizer terminal.
    receipt = joinpath(attempt,"preoptimization_abort.json")
    digest = native_sha(receipt)
    dirname(dirname(attempt)) == realpath(BPLUS_REDUCED_ROOT) &&
        readdir(attempt) == ["preoptimization_abort.json"] &&
        digest == "5fcf1ec009e868e48a4b641e78263dee557562f1ffbc117536416e2a14cff0e6" &&
        proof["verified_remote_readback"] === true &&
        proof["preoptimization_abort_sha256"] == digest &&
        proof["remote_commit"] == "54b28c1eca032758dd2810730bf9c8b395cd05e5" ||
        error("WK08 G1 #038 reservation or published pre-optimization receipt differs")
    a = JSON.parsefile(receipt)
    a["candidate_id"] == basename(attempt) && a["wave"] == "D1" &&
        a["status"] == "PRE_OPTIMIZATION_ABORT" && a["scope"] == "RESERVATION_CONSUMED_NO_REPEAT" &&
        a["optimizer_called"] === false && a["native_terminal_present"] === false &&
        a["solver_wall_s"] === nothing && a["solver_budget_debit_s"] == 0 ||
        error("WK08 G1 pre-optimization debit is not zero")
    root = dirname(dirname(attempt))
    for (field,files) in (("registration_subdirectory",("registration.json","independent_t_freeze.json")),
                          ("native_subdirectory",("native_probe_receipt.json","native.mps","native_columns.csv")),
                          ("monitor_subdirectory",("process_observation.json","julia.stderr.log","julia.stdout.log","resource_samples.csv")))
        for file in files
            native_sha(joinpath(root,a[field],file)) == a["raw_sha256"][file] ||
                error("WK08 G1 #038 original abort evidence differs: $file")
        end
    end
    return nothing
end

function bplus_reservation_budget(legacy_ledger,other_ledgers,position,seconds,published)
    legacy_ids = readdir(legacy_ledger)
    length(legacy_ids)==31 || error("historical B+ ledger must retain 31 positions")
    attempts = [(id,root) for root in (legacy_ledger,other_ledgers...) for id in readdir(root)]
    ids = first.(attempts)
    length(unique(ids))==length(ids) && Set(ids)==Set(keys(published)) ||
        error("B+ publication roster differs from the on-disk ledgers")
    position in ids && error("B+ attempt already reserved")
    if bplus_powerflow(position)=="QCRM"
        _,target,_,_=BPLUS_CORE_TARGETS[position]
        required = target=="BASE" ? () : target=="G1" ? ("BASE-NA",) : ("BASE-NA","G1-A2")
        all("P-Q70-D24-QCRM-C-"*s*"-PSD" in ids for s in required) ||
            error("Reduced B+ QCRM BASE/G1 precedence was not verified")
    end
    if bplus_week(position)
        all("P-Q70-D24-QCRM-C-"*s*"-PSD" in ids for s in ("BASE-NA","G1-A2","G0-A2","LOCAL-A2","M0-ALL-A2")) ||
            error("Reduced B+ QCRM production publications are incomplete")
        length(attempts) < 65 || error("B+ total attempt allowance exhausted")
        if bplus_stage(position)=="D3"
            paired = replace(position,"-A3-"=>"-A2-";count=1)
            any(id==paired && isfile(joinpath(root,id,"termination.json")) for (id,root) in attempts) ||
                error("WK08 A3 requires the corresponding optimizer terminal and publication")
        end
    end
    totals = Dict(stage=>0.0 for stage in keys(BPLUS_IMPLEMENTED_WAVE_CAPS))
    for (id,root) in attempts
        _,_,_,cap = BPLUS_CORE_TARGETS[id]
        attempt = realpath(joinpath(root,id))
        dirname(attempt)==root || error("B+ attempt is outside its ledger")
        proof = published[id]
        if id=="P-Q70-WK08-DCP-C-G1-A2-PSD" && isfile(joinpath(attempt,"preoptimization_abort.json"))
            verify_wk08_g1_preoptimization_abort(attempt,proof)
            continue
        end
        reservation = JSON.parsefile(joinpath(attempt,"attempt.json"))
        reservation["candidate_id"]==id && 0<reservation["limit_s"]<=cap ||
            error("invalid B+ reservation")
        terminal = joinpath(attempt,"termination.json")
        if id=="P-Q70-D24-LPACC-C-LOCAL-A2-PSD"
            !isfile(terminal) || error("LOCAL interruption conflicts with a native terminal receipt")
            receipt = joinpath(attempt,"external_budget_debit.json")
            debit = JSON.parsefile(receipt)
            debit["candidate_id"]==id &&
                debit["kind"]=="OWNER_APPROVED_CONSERVATIVE_PROCESS_WALL_DEBIT" &&
                debit["solver_wall_s"]===nothing && debit["native_termination"]===nothing &&
                debit["budget_debit_s"]==2915 &&
                debit["attempt_sha256"]==native_sha(joinpath(attempt,"attempt.json")) &&
                proof["external_budget_debit_sha256"]==native_sha(receipt)==
                    "fb35c12efed02b4d7ff1d00eaf085ddd891f21ac8e933a427a2c7c02d096f86e" &&
                proof["verified_remote_readback"]===true &&
                proof["remote_commit"]=="8a70355e02fdacec589ce0a43fb58bbe9647321b" ||
                error("LOCAL interruption debit is not verified")
            totals[bplus_stage(id)] += debit["budget_debit_s"]
            continue
        end
        completed = JSON.parsefile(terminal)
        completed["candidate_id"]==id || error("B+ terminal candidate differs")
        elapsed = completed["optimizer_wall_s"]
        elapsed isa Real && !(elapsed isa Bool) && isfinite(elapsed) && elapsed>=0 ||
            error("invalid B+ measured solver wall")
        proof["verified_remote_readback"]===true &&
            proof["termination_sha256"]==native_sha(terminal) &&
            occursin(r"^[0-9a-f]{40}$",proof["remote_commit"]) ||
            error("earlier B+ attempt lacks verified publication: $id")
        totals[bplus_stage(id)] += elapsed
    end
    stage=bplus_stage(position)
    totals[stage]+seconds <= BPLUS_IMPLEMENTED_WAVE_CAPS[stage] &&
        sum(values(totals))+seconds <= 273600 || error("B+ wave or account wall allowance exhausted")
end

function bplus_disk_state(root,custody_roots)
    retained = sum(filesize(joinpath(directory,name))
        for custody in custody_roots
        for (directory,_,names) in walkdir(custody) for name in names;init=0)
    return (;retained_bytes=retained,available_bytes=diskstat(root).available)
end

function check_bplus_disk(root,custody_roots)
    state=bplus_disk_state(root,custody_roots)
    state.retained_bytes < 24 * 2^30 && state.available_bytes >= 8 * 2^30 ||
        error("B+ combined retention or production-drive headroom limit reached")
    return state
end

function verify_wk08_runtime_resources(gate,disk,reserve_field)
    reserve = gate[reserve_field]
    ram = gate["minimum_available_ram_bytes"]
    reserve isa Integer && !(reserve isa Bool) && reserve>0 &&
        disk.available_bytes >= 8 * 2^30 + reserve &&
        disk.retained_bytes + reserve <= 24 * 2^30 || error("WK08 retained-artifact forecast is not covered")
    present_ram = Sys.free_memory()
    ram isa Integer && !(ram isa Bool) && ram>0 && present_ram>=ram || error("WK08 available RAM is below the case forecast")
    return present_ram
end

function bplus_labels(built)
    labels=Dict{JuMP.ConstraintRef,NamedTuple}()
    pm=built.pm
    for nw in FP.nw_ids(pm)
        for (family,container) in PM.con(pm,nw)
            container isa AbstractDict || continue
            for (key,row) in container
                row isa JuMP.ConstraintRef || continue
                labels[row]=(;hour=nw,family=string(family),key=repr(key))
            end
        end
        built.target in ("BASE","G1") && continue
        cert=pm.ext[:paper_a_certificates][nw]
        blocks = cert.kind in ("LOCAL","LOCAL-LIFT") ? cert.blocks : [cert]
        for (block_id,block) in enumerate(blocks)
            if hasproperty(block,:psd)
                key = cert.kind=="LOCAL-LIFT" ? string(block.island) : string(block_id)
                labels[block.psd]=(;hour=nw,family="strength_psd",key)
            end
            for role in (:rows,:cones)
                hasproperty(block,role) || continue
                for (i,row) in enumerate(getproperty(block,role))
                    labels[row]=(;hour=nw,family=string(cert.kind,"_",role),key=string(block_id,"/",i))
                end
            end
        end
        if cert.kind=="LOCAL-LIFT"
            for singleton in cert.singletons
                labels[singleton.row]=(;hour=nw,family="strength_local_singleton",
                    key=string(singleton.island,"/",singleton.index))
            end
        end
    end
    labels[built.expansion.quota_row]=(;hour=nothing,family="renewable_energy_quota",key="overall")
    for project in built.expansion.projects
        project.reactive_rows===nothing && continue
        for (hour,(lower,upper)) in project.reactive_rows
            labels[lower]=(;hour,family="added_renewable_q_lower",key=project.project.name)
            labels[upper]=(;hour,family="added_renewable_q_upper",key=project.project.name)
        end
    end
    return labels
end

function bplus_t02_invocation(gate,position)
    gate["route"]=="island_local_lift" ||
        return (;macro2_route=nothing,native_c_coordinates=false)
    position==BPLUS_T02_POSITION &&
        gate["source_case_sha256"]==BPLUS_T02_CASE_SHA ||
        error("The island LOCAL lift is bound to the exact T02 case")
    settings = gate["production_solver_settings"]
    settings["MSK_DPAR_INTPNT_CO_TOL_REL_GAP"]==1e-4 &&
        settings["MSK_IPAR_NUM_THREADS"]===1 || error("T02 requires its selected native gap and one thread")
    return (;macro2_route=:island_local_lift,native_c_coordinates=true)
end

function t02_registration(path,digest,position)
    # The digest is issued with the separate S-GOV registration, not derived by the launcher.
    position==BPLUS_T02_POSITION && native_sha(path)==digest ||
        error("T02 requires the independently supplied registration digest")
    gate=JSON.parsefile(path)
    get(gate,"candidate_id",nothing)==position && get(gate,"source_case_sha256",nothing)==BPLUS_T02_CASE_SHA &&
        get(gate,"route",nothing)=="island_local_lift" && get(gate,"status",nothing)=="READY_VERIFIED_REGISTERED" &&
        get(gate,"solver_limit_s",nothing)===1800 && get(gate,"max_attempts",nothing)===1 ||
        error("The exact single simplified T02 registration is required")
    attempt_id=gate["attempt_id"]
    attempt_id isa String && !isempty(strip(attempt_id)) && !(attempt_id in ("#002","002",position)) &&
        !isempty(strip(gate["independent_reviewer"])) || error("T02 requires a distinct registered attempt and reviewer")
    evidence=gate["evidence"]
    function bound_record(name)
        artifact=evidence[name]
        bytes=read(realpath(artifact["path"]))
        bytes2hex(sha256(bytes))==artifact["sha256"] || error("T02 admission evidence differs: $name")
        return JSON.parse(String(bytes))
    end
    funding=bound_record("resource_grant")
    waiver=bound_record("no_repeat_exception")
    review=bound_record("independent_operational_review")
    for record in (funding,waiver,review)
        record["candidate_id"]==position && record["attempt_id"]==attempt_id &&
            !isempty(strip(record["authority"])) || error("T02 admission evidence is not bound to this attempt")
    end
    funding["status"]=="GRANTED" && funding["resource_account"]==gate["resource_account"] &&
        !isempty(strip(gate["resource_account"])) && funding["native_solver_limit_s"]===1800 &&
        funding["covers_full_actual_elapsed_including_overrun"]===true ||
        error("T02 requires separate funding of the actual elapsed time, including overrun")
    waiver["status"]=="AUTHORIZED" && waiver["historical_attempt"]=="#002" &&
        waiver["max_attempts"]===1 || error("T02 requires the explicit single-attempt #002 exception")
    review["status"]=="READY" && review["authority"]==gate["independent_reviewer"] &&
        review["consumer_commit"]==gate["consumer_commit"] &&
        review["production_root"]==gate["production_root"] &&
        review["source_file_hashes"]==gate["source_file_hashes"] &&
        review["production_solver_settings"]==gate["production_solver_settings"] ||
        error("T02 requires exact independent operational acceptance")
    return gate
end

function t02_frozen_readback(gate)
    archive=gate["frozen_native"]
    gate["solver_library_sha256"]=="7d91d851fee843e387e5db4861739d3a13ead39df66d60b7411cb9520368bb3b" ||
        error("Registered T02 differs from the frozen MOSEK binary")
    native_sha(archive["task_path"])=="d0ee0889113904882d89ef23c9e5062e33453080d967d0b8e57dfe26d781004c" ||
        error("Frozen T02 native task differs")
    bytes=read(archive["readback_path"])
    bytes2hex(sha256(bytes))=="d38c7ffd233eac98acbe0a83443135c5c73a2d5994d78e69860beeeae1ea325c" ||
        error("Frozen T02 native readback differs")
    frozen=JSON.parse(String(bytes))
    for key in ("native_model_content_sha256","native_model_content_hash_scheme","column_map_sha256",
                "solver_version","backend","objective_divisor","profile_sha256","source_case_sha256","source_hashes")
        gate[key]==frozen[key] || error("Registered T02 differs from the frozen readback: $key")
    end
    baseline=frozen["native_settings"]
    baseline["MSK_DPAR_OPTIMIZER_MAX_TIME"]==1800 && baseline["MSK_IPAR_NUM_THREADS"]===1 &&
        gate["production_solver_settings"]==merge(baseline,Dict("MSK_DPAR_INTPNT_CO_TOL_REL_GAP"=>1e-4)) ||
        error("T02 requires 1800 native seconds and the frozen profile with only its revised relative gap")
    return frozen
end

function bplus_terminal_attribute(f)
    try
        return SeriesBPlusResultEvidence.optional(f)
    catch e
        return (;value=nothing,reason=string(nameof(typeof(e))),error=sprint(showerror,e))
    end
end

function run_bplus_core(root,registration,digest,case_path,inputs,bridge,position; t02=false)
    started = time_ns()
    # T01 technical qualification is dispatched before any production runner is loaded.
    # In particular, a test manifest must never change this historical PSD dispatch.
    gate = t02 ? t02_registration(registration,digest,position) : bplus_registration(registration,digest,position)
    get(gate,"mode",nothing)!="T01_ATTACH_UPDATE_READBACK_ONLY" &&
        get(gate,"route",nothing)!="unscaled_edge" || error("T01 has no productive admission in the B+ runner")
    verify_bplus_execution_sources(gate;t02)
    frozen = t02 ? t02_frozen_readback(gate) : nothing
    invocation = bplus_t02_invocation(gate,position)
    domain,target,backend,cap = BPLUS_CORE_TARGETS[position]
    integer = domain=="I"
    pf = bplus_powerflow(position)
    weekly = bplus_week(position)
    build_alpha = target=="BASE" ? 1 : weekly && bplus_stage(position)=="D3" ? 3 : 2
    seconds = gate["solver_limit_s"]
    seconds isa Integer && !(seconds isa Bool) && 0<seconds<=cap ||
        error("case limit exceeds the B+ cell")
    settings=gate["production_solver_settings"]
    jsonl_encoding=get(gate,"result_jsonl_encoding","jsonl")
    jsonl_encoding in ("jsonl","jsonl+gzip") || error("Unqualified B+ result encoding")
    !weekly || jsonl_encoding=="jsonl+gzip" || error("WK08 B+ requires the registered lossless compact encoding")
    check_d24_settings(settings,backend,integer,seconds;allow_mosek_integer=pf=="SOC-WR" && integer)
    threads = settings[backend=="mosek" ? "MSK_IPAR_NUM_THREADS" : "Threads"]
    threads==1 || error("B+ requires one solver thread")
    root = realpath(root)
    reduced = pf=="QCRM" || weekly
    expected_root = t02 ? RegisteredD24Evidence.T02_PRODUCTION_ROOT : reduced ? BPLUS_REDUCED_ROOT : BPLUS_NEW_ROOT
    root==realpath(expected_root)==realpath(gate["production_root"]) &&
        startswith(uppercase(replace(root,'\\'=>'/')),reduced ? "E:/" : "D:/") ||
        error("wrong B+ custody root")
    legacy_root=realpath(BPLUS_LEGACY_ROOT)
    startswith(uppercase(replace(legacy_root,'\\'=>'/')),"E:/") ||
        error("wrong B+ historical custody root")
    custody_roots = [realpath(r) for r in (BPLUS_LEGACY_ROOT,BPLUS_NEW_ROOT,BPLUS_REDUCED_ROOT) if isdir(r)]
    if t02
        push!(custody_roots,root)
        uppercase(replace(root,'\\'=>'/'))==uppercase(expected_root) ||
            error("Dedicated T02 production root resolves elsewhere")
    end
    length(unique(custody_roots))==length(custody_roots) || error("Duplicate B+ custody roots")
    if reduced
        previous = joinpath(realpath(BPLUS_NEW_ROOT),"BPLUS_CORE_ATTEMPTS","P-Q70-D24-LPACC-I-G1-A2-PSD")
        isfile(joinpath(previous,"attempt.json")) && isfile(joinpath(previous,"termination.json")) ||
            error("Booked D: attempt #032 is required in the reduced B+ account")
    end
    disk_before=check_bplus_disk(root,custody_roots)
    ram_before = weekly ? verify_wk08_runtime_resources(gate,disk_before,"planned_new_artifact_bytes") : nothing
    monitor_out = realpath(ENV["PAPER_A_BPLUS_MEASURED_OUTPUT"])
    startswith(uppercase(replace(monitor_out,'\\'=>'/')),uppercase(replace(root,'\\'=>'/'))*"/") &&
        isfile(joinpath(monitor_out,"resource_samples.csv")) || error("B+ run must be measured inside its custody root")
    monitor_session_path=joinpath(monitor_out,"monitor_session.json")
    monitor_session=JSON.parsefile(monitor_session_path)
    monitor_session["schema"]=="paper_a.series_bplus.monitor_session.v1" &&
        monitor_session["root_pid"]==getpid() || error("B+ monitor process identity differs")
    # Keep one account-wide lock at the existing control location.
    lock=joinpath(legacy_root,"production_active")
    mkdir(lock)
    t02_reserved=false
    optimizer_called=false
    attempt=nothing
    attempt_id=t02 ? gate["attempt_id"] : position
    try
        ledger=realpath(mkpath(joinpath(root,"BPLUS_CORE_ATTEMPTS")))
        legacy_ledger=realpath(joinpath(legacy_root,"BPLUS_CORE_ATTEMPTS"))
        dirname(ledger)==root && dirname(legacy_ledger)==legacy_root ||
            error("B+ ledger is outside its custody root")
        attempt = joinpath(ledger,t02 ? "T02" : position)
        if t02
            mkdir(attempt)
            t02_reserved=true
            native_json(joinpath(attempt,"reservation_start.json"),Dict(
                "candidate_id"=>position,"attempt_id"=>attempt_id,"resource_account"=>gate["resource_account"],
                "registration_sha256"=>digest,"optimizer_called"=>false,"status"=>"RESERVED_PREOPTIMIZATION"))
        else
            other_ledgers = [realpath(joinpath(r,"BPLUS_CORE_ATTEMPTS")) for r in custody_roots
                if r!=legacy_root && isdir(joinpath(r,"BPLUS_CORE_ATTEMPTS"))]
            all(dirname(l) in custody_roots for l in other_ledgers) || error("Unbound B+ custody ledger")
            bplus_reservation_budget(legacy_ledger,other_ledgers,position,seconds,gate["prior_attempt_publications"])
        end
        # Build/attach before charging the new one-attempt production account.
        audit = mktempdir(root;prefix="BPLUS_PREFLIGHT_",cleanup=false)
        source_sha=gate["source_case_sha256"]
        build_start=time_ns()
        build_start_utc = string(now(UTC))*"Z"
        local_reference_path = target=="L-GERSH" ? gate["local_reference_path"] : nothing
        built = if weekly
            wk = gate["wk08"]
            source_sha==PARENT_CASE_SHA && realpath(case_path)==realpath(gate["prepared_case_path"]) ||
                error("WK08 registered source identity differs")
            build_registered_wk08_dcp_c(case_path,inputs,bridge,target,build_alpha;
                consumer_commit=gate["consumer_commit"],selection_path=wk["selection_path"],
                qref_path=wk["qref_path"],custody=wk["custody"],admitted_base=wk["admitted_base"],
                admitted_a2=get(wk,"admitted_a2",nothing))
        else
            build_prepared_d24(case_path,source_sha,inputs,bridge,target,build_alpha,integer;
                series=target!="BASE",bplus_core=true,local_reference_path,pf,
                macro2_route=invocation.macro2_route)
        end
        built.profile==gate["profile_sha256"] && built.source_hashes==gate["source_hashes"] ||
            error("profile or data hashes differ from B+ independent registration")
        build_done = time_ns()
        build_end_utc = string(now(UTC))*"Z"
        attach_settings = t02 ? frozen["native_settings"] : settings
        optimizer = JuMP.optimizer_with_attributes(backend=="mosek" ? MosekTools.Optimizer : Gurobi.Optimizer,attach_settings...)
        objective_divisor = gate["objective_divisor"]
        (;model,receipt) = probe_d24_native!(built,joinpath(audit,"native");
            case_sha256=source_sha,optimizer,objective_divisor,allow_bplus_d=!reduced,t02_production=t02)
        expected_native = t02 ? frozen : gate
        for key in ("native_model_content_sha256","native_model_content_hash_scheme","column_map_sha256",
                    "solver_version","backend","native_settings","objective_divisor")
            receipt[key]==expected_native[key] || error("fresh native B+ readback differs: $key")
        end
        pattern = backend=="mosek" ? r"(?i)^mosek64[^/]*\.dll$" : r"(?i)^gurobi\d+\.dll$"
        libraries = unique(realpath(path) for path in Libdl.dllist() if isfile(path) && occursin(pattern,basename(path)))
        length(libraries)==1 && native_sha(only(libraries))==gate["solver_library_sha256"] ||
            error("B+ native solver library differs")
        if t02
            JuMP.set_optimizer_attribute(model,"MSK_DPAR_INTPNT_CO_TOL_REL_GAP",1e-4)
        end
        all(JuMP.get_optimizer_attribute(model,key)==value for (key,value) in settings) ||
            error("B+ effective solver setting differs")
        if pf=="QCRM"
            for key in ("original_angle_rows_sha256","original_small_scalar_rows_sha256",
                    "original_quadratic_coordinate_sha256","operating_cones_sha256")
                receipt[key]==gate[key] || error("fresh original QCRM coordinate readback differs: $key")
            end
        end
        disk_presolve=check_bplus_disk(root,custody_roots)
        ram_presolve=weekly ? verify_wk08_runtime_resources(gate,disk_presolve,"planned_result_export_bytes") : nothing
        attach_done = time_ns()
        identity = Dict{String,Any}(key=>gate[key] for key in ("native_model_content_sha256","column_map_sha256",
            "profile_sha256","source_case_sha256","consumer_commit"))
        identity["registration_sha256"] = digest
        if pf=="QCRM"
            identity["original_quadratic_coordinate_sha256"] = receipt["original_quadratic_coordinate_sha256"]
        end
        if target=="L-GERSH"
            identity["local_reference_sha256"] = gate["local_reference_sha256"]
        end
        if weekly
            identity["base_operating_admission_sha256"] = gate["wk08"]["admitted_base"]["sha256"]
            identity["hours"] = 168
            identity["alpha"] = build_alpha
        end
        attempt_info = Dict(
            "candidate_id"=>position,"wave"=>gate["stage"],"limit_s"=>seconds,"registration_sha256"=>digest,
            "solver_library_sha256"=>gate["solver_library_sha256"],
            "native_receipt_sha256"=>native_sha(joinpath(audit,"native","native_probe_receipt.json")),
            "native_dir"=>joinpath(audit,"native"),"input_and_admission_wall_s"=>(build_start-started)/1e9,
            "build_wall_s"=>(build_done-build_start)/1e9,
            "monitor_session_sha256"=>native_sha(monitor_session_path),
            "disk_before"=>disk_before,"disk_presolve"=>disk_presolve,
            "monitor_dir"=>monitor_out,"build_start_utc"=>build_start_utc,"build_end_utc"=>build_end_utc,
            "attach_readback_wall_s"=>(attach_done-build_done)/1e9)
        if weekly
            attempt_info["host_free_ram_before_bytes"] = ram_before
            attempt_info["host_free_ram_presolve_bytes"] = ram_presolve
            attempt_info["planned_result_export_bytes"] = gate["planned_result_export_bytes"]
        end
        if t02
            attempt_info["attempt_id"] = attempt_id
            attempt_info["resource_account"] = gate["resource_account"]
            attempt_info["effective_solver_settings"] = settings
            iteration_parameter = "MSK_IPAR_INTPNT_MAX_ITERATIONS"
            attempt_info["native_default_iteration_limit"] = Dict(
                "parameter"=>iteration_parameter,
                "value"=>JuMP.get_optimizer_attribute(model,iteration_parameter))
            attempt_info["limit_kind"] = "NATIVE_OPTIMIZER_TIME"
        else
            mkdir(attempt)
        end
        native_json(joinpath(attempt,"attempt.json"),attempt_info)
        native_json(joinpath(attempt,"position_spec.json"),merge(identity,Dict(
            "position_id"=>position,"target"=>target,"build_alpha"=>build_alpha,"integer"=>integer,
            "scenario"=>"nominal","scenario_delta_sha256"=>nothing,"source_hashes"=>built.source_hashes,
            "operator"=>"SERIES_V1","policy"=>"SERIES_PSD","objective_divisor"=>objective_divisor)))
        if t02
            entry=joinpath(attempt,"optimizer_entry.json")
            native_json(entry*".pending",Dict(
                "candidate_id"=>position,"attempt_id"=>attempt_id,"resource_account"=>gate["resource_account"],
                "status"=>"ABOUT_TO_ENTER_OPTIMIZER","utc"=>string(now(UTC))*"Z"))
            mv(entry*".pending",entry)
        end
        optimizer_start=time_ns()
        optimizer_wall_start=time()
        optimizer_start_utc = string(now(UTC))*"Z"
        solver_error=nothing
        try
            optimizer_called=true
            JuMP.optimize!(model)
        catch e
            solver_error=sprint(showerror,e)
        finally
            monotonic_elapsed=(time_ns()-optimizer_start)/1e9
            realtime_elapsed=time()-optimizer_wall_start
            elapsed=t02 ? max(monotonic_elapsed,realtime_elapsed) : monotonic_elapsed
            terminal=Dict(
                "candidate_id"=>position,"optimizer_wall_s"=>elapsed,"cap_s"=>seconds,
                "optimizer_start_utc"=>optimizer_start_utc,"optimizer_end_utc"=>string(now(UTC))*"Z",
                "wall_overshoot_s"=>max(0.0,elapsed-seconds),"solver_error"=>solver_error,
                "termination_status"=>bplus_terminal_attribute(() -> string(JuMP.termination_status(model))),
                "primal_status"=>bplus_terminal_attribute(() -> string(JuMP.primal_status(model))),
                "dual_status"=>bplus_terminal_attribute(() -> string(JuMP.dual_status(model))),
                "native_result_count"=>bplus_terminal_attribute(() -> JuMP.result_count(model)),
                "status"=>"PENDING_ORIGINAL_EVIDENCE_REVIEW")
            if t02
                terminal["attempt_id"]=attempt_id
                terminal["resource_account"]=gate["resource_account"]
                terminal["limit_kind"]="NATIVE_OPTIMIZER_TIME"
                terminal["optimizer_monotonic_elapsed_s"]=monotonic_elapsed
                terminal["optimizer_realtime_elapsed_s"]=realtime_elapsed
            end
            native_json(joinpath(attempt,"termination.json"),terminal)
        end
        export_start=time_ns()
        try
            SeriesBPlusResultEvidence.capture!(attempt,model;integer,attempt_id,
                route=gate["route"],objective_divisor,identity,labels=bplus_labels(built),jsonl_encoding,
                native_c_coordinates=invocation.native_c_coordinates)
            JuMP.has_values(model) && RegisteredD24Evidence.export_point!(attempt,built,attempt_id;
                allow_bplus_d=!reduced,t02_production=t02)
        catch e
            native_json(joinpath(attempt,"export_failure.json"),Dict("error"=>sprint(showerror,e),
                "evidence_status"=>"PARTIAL_EXPORT_PRESERVED"))
            rethrow()
        finally
            native_json(joinpath(attempt,"phase_timing.json"),Dict("export_wall_s"=>(time_ns()-export_start)/1e9,
                "elapsed_through_export_s"=>(time_ns()-started)/1e9))
            termination=JSON.parsefile(joinpath(attempt,"termination.json"))
            native_json(joinpath(monitor_out,"measured_phases.json"),Dict(
                "candidate_id"=>position,"build_start_utc"=>build_start_utc,"build_end_utc"=>build_end_utc,
                "optimizer_start_utc"=>termination["optimizer_start_utc"],
                "optimizer_end_utc"=>termination["optimizer_end_utc"]))
            native_json(joinpath(attempt,"disk_after_export.json"),bplus_disk_state(root,custody_roots))
            names=readdir(attempt)
            native_json(joinpath(attempt,"raw_output_sha256.json"),Dict(
                name=>native_sha(joinpath(attempt,name)) for name in names if isfile(joinpath(attempt,name))))
        end
        check_bplus_disk(root,custody_roots)
        isnothing(solver_error) || error("B+ solver error, attempt retained: $solver_error")
    catch e
        if t02_reserved && !isfile(joinpath(attempt,"termination.json"))
            native_json(joinpath(attempt,"execution_failure.json"),Dict(
                "candidate_id"=>position,"attempt_id"=>attempt_id,"resource_account"=>gate["resource_account"],
                "optimizer_called"=>optimizer_called,"native_result_count"=>nothing,
                "status"=>(optimizer_called ? "TERMINAL_PERSISTENCE_FAILED" : "PRE_OPTIMIZATION_ABORT"),
                "error"=>sprint(showerror,e)))
        end
        rethrow()
    finally
        rm(lock)
    end
end
