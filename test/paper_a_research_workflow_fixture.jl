using Test
ARGS in (String[], ["approval-only"], ["local-followup"]) ||
    error("Expected no arguments, approval-only or local-followup")

include("../scripts/paper_a/ResearchWorkflow.jl")
using .ResearchWorkflow: artifact_ref, phase_file, preflight, read_phase, write_phase!
const RW = ResearchWorkflow
const Contract = RW.T01ProductionContract
const Admission = RW.T01ResearchAdmission

if isempty(ARGS)
@testset "Paper A research manifest and NO_SOLVE surface" begin
    @test preflight().status == "HOLD"
    @test_throws ErrorException RW.cli(["execute"])

    mktempdir(@__DIR__; prefix="paper_a_m1_fixture_") do directory
        sections = Dict(name => Dict{String,Any}() for name in RW.PHASE_SECTIONS.preflight)
        sections["identity"]["attempt_id"] = basename(directory)
        sections["authorization"]["permission"] = false
        pre = write_phase!(directory, :preflight; sections, artifacts=[])
        @test read_phase(directory, :preflight, pre.sha256)["sections"] == sections
        @test_throws ErrorException write_phase!(directory, :preflight; sections, artifacts=[])
        @test_throws ErrorException read_phase(directory, :preflight, repeat("0", 64))

        native = joinpath(directory, "native_fixture.json")
        original = joinpath(directory, "original_fixture.csv")
        write(native, "{\"dual\":null,\"primal\":[1.25]}")
        write(original, "row,value\n0,1.25\n")
        terminal_path = Contract.terminal(directory, Dict("optimizer_called"=>false),
            () -> error("synthetic raw export interruption"), () -> basename(original))
        paths = (basename(native), basename(original), basename(terminal_path))
        before = map(name -> read(joinpath(directory, name)), paths)
        refs = [artifact_ref(directory, name; role, encoding, rights="SYNTHETIC")
            for (name, role, encoding) in zip(paths, ("native_partial", "original_primal", "terminal"),
                ("json", "csv", "json"))]
        terminal_sections = Dict("terminal"=>Dict("outcome"=>"PARTIAL_EVIDENCE_PRESERVED"))
        @test Contract.json(before[3])["evidence_status"] == "PARTIAL_EVIDENCE_PRESERVED"
        @test_throws ErrorException write_phase!(directory, :terminal;
            sections=terminal_sections, artifacts=refs)
        links = Dict("preflight"=>pre.sha256)
        @test_throws ErrorException write_phase!(directory, :terminal;
            sections=terminal_sections, artifacts=vcat(refs, refs), links)
        term = write_phase!(directory, :terminal; sections=terminal_sections, artifacts=refs, links)
        @test read_phase(directory, :terminal, term.sha256)["artifacts"] == refs
        @test map(name -> read(joinpath(directory, name)), paths) == before

        links["terminal"] = term.sha256
        acceptance = write_phase!(directory, :acceptance;
            sections=Dict("scientific_acceptance"=>Dict("status"=>"NOT_RUN")), artifacts=[], links)
        @test read_phase(directory, :acceptance, acceptance.sha256)["links"] == links
        @test_throws ErrorException write_phase!(directory, :preservation;
            sections=Dict("preservation"=>Dict("invalid"=>NaN)), artifacts=[], links)
        @test !ispath(joinpath(directory, phase_file(:preservation)))
        @test_throws ErrorException artifact_ref(directory, "../outside.json";
            role="outside", encoding="json", rights="SYNTHETIC")
        write(native, "{\"dual\":null,\"primal\":[2.25]}")
        @test_throws ErrorException read_phase(directory, :terminal, term.sha256)
    end
end
end

function individual_fixture()
    schema = Contract.manifest_schema()
    defs = schema["\$defs"]
    function literal(rule)
        haskey(rule, "const") && return rule["const"]
        haskey(rule, "\$ref") && return literal(defs[last(split(rule["\$ref"], '/'))])
        rule["type"] == "object" &&
            return Dict{String,Any}(k => literal(v) for (k,v) in rule["properties"])
        rule["type"] != "string" && return get(rule, "minimum", 1)
        return as_string(rule)
    end
    function as_string(rule)
        rule == defs["digest"] && return repeat("a", 64)
        rule == defs["git"] && return repeat("a", 40)
        return "FIXTURE"
    end
    gate = literal(schema)
    for key in Admission.OMIT_V1
        delete!(gate, key)
    end
    attempt = joinpath(Admission.ROOT, "BPLUS_CORE_ATTEMPTS", "T01-07A04-R0972-A999999")
    receipt = Dict("locator"=>raw"D:\ISOLATED_T01_FIXTURE\receipt.json", "sha256"=>repeat("a", 64))
    merge!(gate, Dict("schema"=>Admission.SCHEMA, "status"=>"AUTHORIZED", "approval_pr"=>21,
        "execution_freeze"=>receipt, "history"=>receipt, "workspace_rights"=>receipt,
        "host_id"=>"FIXTURE", "writer_sid"=>"S-1-5-21-99", "available_account_ms"=>1_800_000,
        "host_reserve_bytes"=>2^30, "k03_backup_budget_ms"=>60_000, "no_repeat_001"=>true,
        "attempt_id"=>basename(attempt), "production_root"=>Admission.ROOT, "attempt_directory"=>attempt,
        "monitor_directory"=>joinpath(attempt, "monitor"), "issued_utc"=>"2026-12-24T21:58:00Z",
        "not_before_utc"=>"2026-12-24T21:58:00Z", "expires_utc"=>"2026-12-24T23:00:00Z"))
    merge!(gate["resources"], Dict("external_wall_ms"=>1_800_000, "solver_limit_s"=>1_200,
        "pre_bound_ms"=>240_000, "normal_tail_bound_ms"=>180_000, "termination_reserve_ms"=>180_000,
        "minimum_available_ram_bytes"=>3*2^30, "process_tree_memory_budget_bytes"=>2*2^30))
    merge!(gate["production_solver_settings"], Dict("TimeLimit"=>1_200, "BarQCPConvTol"=>1.0e-6,
        "BarQCPConvTol_origin"=>"ACTUAL_VERSION_DEFAULT_VIA_STARTED_ENV_API_NO_LOCAL_PARAM_FILE"))
    return gate
end

encode(x) = Vector{UInt8}(codeunits(Contract.JSON.json(x)))

if ARGS == ["local-followup"]
    @testset "A000002 E custody and prospective wall ceiling" begin
        gate = individual_fixture()
        delete!(gate, "approval_pr")
        gate["decision_file"] = raw"D:\ISOLATED_T01_FIXTURE\decision.json"
        gate["available_account_ms"] = 2_130_000
        function target!(decision, root, key)
            decision["production_root"] = root
            decision["attempt_id"] = key
            decision["attempt_directory"] = joinpath(root, "BPLUS_CORE_ATTEMPTS", key)
            decision["monitor_directory"] = joinpath(decision["attempt_directory"], "monitor")
            return decision
        end
        target!(gate, Contract.FOLLOWUP_ROOT, Contract.FOLLOWUP_KEY)
        merge!(gate["resources"], Dict("external_wall_ms"=>2_100_000, "pre_bound_ms"=>420_000,
            "normal_tail_bound_ms"=>300_000))
        parse_gate(g) = Admission.document(encode(g), Contract.timekey("2026-12-24T22:00:00Z"))
        @test parse_gate(gate)["production_root"] == Contract.FOLLOWUP_ROOT
        @test_throws ErrorException parse_gate(target!(deepcopy(gate), Admission.ROOT, Contract.FOLLOWUP_KEY))
        @test_throws ErrorException parse_gate(target!(deepcopy(gate), Contract.FOLLOWUP_ROOT*"X", Contract.FOLLOWUP_KEY))
        @test_throws ErrorException parse_gate(target!(deepcopy(gate), Admission.ROOT, "T01-07A04-R0972-A000003"))
        @test_throws ErrorException parse_gate(merge(gate, Dict("monitor_directory"=>joinpath(Admission.ROOT, "monitor"))))
        budget = gate["resources"]
        @test Contract.time_budget(budget, 420_000; wall_cap_ms=Admission.wall_cap_ms(gate))
        @test_throws ErrorException Contract.time_budget(budget)
        @test_throws ErrorException Contract.time_budget(budget, 420_001; wall_cap_ms=Admission.wall_cap_ms(gate))
        @test_throws ErrorException parse_gate(merge(gate, Dict("resources"=>merge(budget, Dict("external_wall_ms"=>2_100_001)))))
        @test_throws ErrorException parse_gate(merge(gate, Dict("resources"=>merge(budget, Dict("pre_bound_ms"=>420_001)))))
        @test_throws ErrorException parse_gate(merge(gate, Dict("resources"=>merge(budget, Dict("solver_limit_s"=>1199)))))
        @test_throws ErrorException parse_gate(merge(gate, Dict("available_account_ms"=>2_099_999)))
        d = gate["attempt_directory"]
        out = joinpath(d, "k03_result_1")
        @test Contract.k03_target(d,out,1,Contract.FOLLOWUP_ROOT) == out
        @test_throws ErrorException Contract.k03_target(d,joinpath(d,"k03_result_2"),1,Contract.FOLLOWUP_ROOT)
        alt = target!(deepcopy(gate), Contract.FOLLOWUP_ROOT, "T01-07A04-R0972-A000003")
        d = alt["attempt_directory"]
        @test_throws ErrorException Contract.k03_target(d,joinpath(d,"k03_result_1"),1,Contract.FOLLOWUP_ROOT)
        old = individual_fixture()
        d = old["attempt_directory"]
        @test Contract.k03_target(d,joinpath(d,"k03_result_1"),1,Admission.ROOT) == joinpath(d,"k03_result_1")
        @test Contract.LEDGER_ROOTS[4:5] == (Admission.ROOT, Contract.FOLLOWUP_ROOT)
    end
    exit()
end

if isempty(ARGS)
@testset "M1 historical individual decision and review binding" begin
    gate = individual_fixture()
    now = Contract.timekey("2026-12-24T22:00:00Z")
    parse_historical(bytes) = Admission.document(bytes, now; historical=true)
    @test parse_historical(encode(gate))["attempt_id"] == gate["attempt_id"]
    for (field, invalid) in (
        ("schema", "paper_a.t01.individual_production_admission.v1"), ("candidate_id", "OTHER"),
        ("source_case_sha256", repeat("b", 64)), ("production_root", raw"D:\DIFFERENT"),
        ("approval_pr", true), ("no_repeat_001", false), ("available_account_ms", 100),
        ("expires_utc", "2026-12-24T21:59:59Z"), ("undeclared", "OTHER"))
        changed = merge(gate, Dict(field=>invalid))
        @test_throws ErrorException parse_historical(encode(changed))
    end
    duplicate = Vector{UInt8}(codeunits("{\"schema\":\"ignored\"," * String(encode(gate))[2:end]))
    @test_throws Exception parse_historical(duplicate)
    @test_throws ErrorException parse_historical(encode(merge(gate,
        Dict("resources"=>merge(gate["resources"], Dict("minimum_available_ram_bytes"=>2*2^30))))))

    hash = Contract.sha(encode(gate))
    pr = Dict("state"=>"open", "draft"=>false, "number"=>21,
        "base"=>Dict("repo"=>Dict("full_name"=>Admission.DECISION_REPO)),
        "head"=>Dict("sha"=>repeat("a", 40)))
    approved = Dict("id"=>42, "user"=>Dict("login"=>Admission.OWNER_APPROVER), "state"=>"APPROVED",
        "commit_id"=>pr["head"]["sha"], "body"=>"T01-RESEARCH-ADMISSION-V2 " * hash)
    source = "ISOLATED_PRODUCER"
    @test Admission.verify_review(source, pr, [[approved]], hash).review == 42
    @test_throws ErrorException Admission.verify_review("aloussama", pr, [[approved]], hash)
    @test_throws ErrorException Admission.verify_review(source, pr, [[]], hash)
    @test_throws ErrorException Admission.verify_review(source, pr, [[approved]], repeat("0", 64))
    @test_throws ErrorException Admission.verify_review(source, pr, [[approved,
        merge(approved, Dict("id"=>43, "state"=>"DISMISSED"))]], hash)
    @test_throws ErrorException Admission.verify_review(source, merge(pr, Dict("state"=>"closed")),
        [[approved]], hash)
    @test_throws ErrorException Admission.verify_review(source, merge(pr,
        Dict("head"=>Dict("sha"=>repeat("b", 40)))), [[approved]], hash)
end
end

include("../scripts/paper_a/T01ResearchExecution.jl")

@testset "Decision 58 documented approval delta" begin
    gate = individual_fixture()
    delete!(gate, "approval_pr")
    gate["decision_file"] = raw"D:\ISOLATED_T01_FIXTURE\decision.json"
    now = Contract.timekey("2026-12-24T22:00:00Z")
    payload = encode(gate)
    evidence = Dict("schema"=>Admission.EVIDENCE_SCHEMA, "attempt_id"=>gate["attempt_id"],
        "decision_sha256"=>Contract.sha(payload), "actions"=>Dict(
            "sgov_decision"=>Dict("status"=>"APPROVED", "authority"=>"S-GOV",
                "recorded_utc"=>"2026-12-24T21:58:30Z", "source_ref"=>"SYNTHETIC-SGOV"),
            "owner_consent"=>Dict("status"=>"APPROVED", "authority"=>"AlOussama",
                "recorded_utc"=>"2026-12-24T21:59:00Z", "source_ref"=>"SYNTHETIC-OWNER")))
    files = Dict{String,Vector{UInt8}}()
    function bind(label, value)
        path = joinpath(raw"D:\ISOLATED_T01_FIXTURE", label*".json")
        bytes = encode(value)
        files[path] = bytes
        return Dict("locator"=>path, "sha256"=>Contract.sha(bytes))
    end
    read_evidence(path) = files[path]
    ref = bind("both", evidence)
    consent = Dict("status"=>"APPROVED", "owner"=>"AlOussama", "approved_utc"=>"2026-12-24T21:59:00Z",
        "decision_sha256"=>Contract.sha(payload), "attempt_id"=>gate["attempt_id"],
        "sgov_decision"=>ref, "owner_consent"=>ref)
    record = Dict("schema"=>Admission.APPROVAL_SCHEMA, "decision_json"=>String(copy(payload)), "approval"=>consent)
    verify(doc=record; path=gate["decision_file"], time=now, reader=read_evidence, remaining_ms=nothing) =
        Admission.documented_approval(encode(doc), path, time; read_evidence=reader, remaining_ms)
    approved = verify()
    @test approved.status == "DECISION_BYTES_APPROVED" && approved.execution_admission == "HOLD"
    @test approved.approval.owner == "AlOussama" && approved.approval.decision_payload_sha256 == Contract.sha(payload)
    @test approved.decision_sha256 == Contract.sha(encode(record))
    @test_throws ErrorException verify(merge(record, Dict("approval"=>nothing)))
    @test_throws ErrorException verify(individual_fixture())
    for (field, invalid) in (("status", "REVOKED"), ("owner", "ORCH"),
        ("approved_utc", "2026-12-24T22:00:01Z"), ("attempt_id", "OTHER"),
        ("decision_sha256", repeat("0", 64)), ("owner_consent", merge(ref, Dict("sha256"=>repeat("0",64)))))
        @test_throws ErrorException verify(merge(record, Dict("approval"=>merge(consent, Dict(field=>invalid)))))
    end
    @test_throws ErrorException verify(; reader=_->error("fixture evidence absent"))
    @test_throws ErrorException verify(; path=raw"D:\ISOLATED_T01_FIXTURE\copy.json")
    @test_throws ErrorException verify(; time=Contract.timekey(gate["expires_utc"]))
    @test_throws ErrorException verify(; time=Contract.timekey("2026-12-24T22:59:50Z"), remaining_ms=10_001)
    @test_throws ErrorException verify(merge(record, Dict("decision_json"=>String(encode(merge(gate,
        Dict("available_account_ms"=>2_000_000)))))))
    attach(role, ref) = merge(record, Dict("approval"=>merge(consent, Dict(role=>ref))))
    for role in ("sgov_decision", "owner_consent")
        isolated = merge(evidence, Dict("actions"=>Dict(role=>evidence["actions"][role])))
        @test verify(attach(role,bind("only_"*role,isolated))).status == "DECISION_BYTES_APPROVED"
        @test_throws ErrorException verify(attach(role,bind("wrong_role_"*role,
            merge(evidence, Dict("actions"=>filter(p->first(p)!=role,evidence["actions"]))))))
        for (field, invalid) in (("status", "REVOKED"), ("authority", "ORCH"),
            ("recorded_utc", "2026-12-24T21:57:00Z"), ("source_ref", ""))
            corrupt = deepcopy(evidence)
            corrupt["actions"][role][field] = invalid
            @test_throws ErrorException verify(attach(role,bind(role*"_"*field,corrupt)))
        end
        @test_throws ErrorException verify(attach(role,bind("wrong_attempt_"*role,
            merge(evidence, Dict("attempt_id"=>"OTHER")))))
        @test_throws ErrorException verify(attach(role,bind("wrong_hash_"*role,
            merge(evidence, Dict("decision_sha256"=>repeat("0",64))))))
    end
    @test_throws ErrorException verify(attach("owner_consent",bind("opaque_text","SYNTHETIC opaque text")))

    mktempdir(@__DIR__; prefix="paper_a_approval_fixture_") do directory
        execution = T01ResearchExecution
        attempt = joinpath(directory,"attempt")
        slot = joinpath(directory,"slot")
        current = Ref(record)
        function verified(mode, doc=current[])
            proof = verify(doc)
            # Only the filesystem side of the consumer is directed at synthetic custody.
            isolated = merge(proof.gate, Dict("attempt_directory"=>attempt, "monitor_directory"=>joinpath(attempt,"monitor")))
            return (; gate=isolated, gate_sha=proof.decision_sha256, proof.approval,
                claim_setup_budget_ms=30_000, measured=(;available_ram_bytes=8*2^30))
        end
        different = attach("owner_consent",bind("different_locator",evidence))
        @test verify(different).status == "DECISION_BYTES_APPROVED"
        changed_under_lock(mode) = verified(mode, mode===:idle ? record : different)
        @test_throws ErrorException execution.claim(changed_under_lock,slot,attempt,approved.decision_sha256,999)
        @test !ispath(slot) && !ispath(attempt)
        execution.claim(verified,slot,attempt,approved.decision_sha256,999)
        calls = Ref(0)
        function require_claimed_decision()
            proof = verified(:claimed)
            Contract.require(proof.gate_sha==approved.decision_sha256 && proof.approval==approved.approval,
                "fixture decision changed after claim")
        end
        function enter()
            execution.optimizer_boundary(()->(calls[]+=1),require_claimed_decision,()->nothing,gate["resources"],
                attempt,Dict("attempt_id"=>gate["attempt_id"]),()->1)
        end
        current[] = merge(record, Dict("approval"=>merge(consent, Dict("status"=>"REVOKED"))))
        @test_throws ErrorException enter()
        @test calls[]==0 && !ispath(joinpath(attempt,"optimizer_entry.json"))
        current[] = record
        @test enter()==1
        @test_throws ErrorException enter()
        @test calls[]==1
        rm(joinpath(slot,"t01_owner.json"))
        rm(slot)
        @test_throws Base.IOError execution.claim(verified,slot,attempt,approved.decision_sha256,999)
        @test !ispath(slot)
    end
end
