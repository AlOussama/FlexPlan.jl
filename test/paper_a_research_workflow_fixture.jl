using Test

include("../scripts/paper_a/ResearchWorkflow.jl")
using .ResearchWorkflow: artifact_ref, phase_file, preflight, read_phase, write_phase!
const RW = ResearchWorkflow
const Contract = RW.T01ProductionContract
const Admission = RW.T01ResearchAdmission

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

@testset "M1 individual decision and review binding" begin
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
    now = Contract.timekey("2026-12-24T22:00:00Z")
    encode(x) = Vector{UInt8}(codeunits(Contract.JSON.json(x)))
    @test Admission.document(encode(gate), now)["attempt_id"] == basename(attempt)
    for (field, invalid) in (
        ("schema", "paper_a.t01.individual_production_admission.v1"), ("candidate_id", "OTHER"),
        ("source_case_sha256", repeat("b", 64)), ("production_root", raw"D:\DIFFERENT"),
        ("approval_pr", true), ("no_repeat_001", false), ("available_account_ms", 100),
        ("expires_utc", "2026-12-24T21:59:59Z"), ("undeclared", "OTHER"))
        changed = merge(gate, Dict(field=>invalid))
        @test_throws ErrorException Admission.document(encode(changed), now)
    end
    duplicate = Vector{UInt8}(codeunits("{\"schema\":\"ignored\"," * String(encode(gate))[2:end]))
    @test_throws Exception Admission.document(duplicate, now)
    @test_throws ErrorException Admission.document(encode(merge(gate,
        Dict("resources"=>merge(gate["resources"], Dict("minimum_available_ram_bytes"=>2*2^30))))), now)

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
