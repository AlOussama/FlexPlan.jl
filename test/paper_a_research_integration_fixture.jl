using Test

include("../scripts/paper_a/ResearchIntegration.jl")
const I = ResearchIntegration
const C = I.W.T01ProductionContract

const PROFILE = Dict{String,Any}(
    "schema"=>I.BUDGET_SCHEMA, "external_wall_ms"=>3_600_000, "pre_bound_ms"=>600_000,
    "solver_limit_s"=>2100, "normal_tail_bound_ms"=>450_000, "termination_reserve_ms"=>240_000,
    "claim_setup_ms"=>60_000, "k03_ms"=>900_000, "archive_ms"=>1_800_000,
    "memory_bytes"=>100_000, "swap_bytes"=>0, "disk_bytes"=>500_000)

@testset "Study quantities and measured boundary" begin
    @test I.study_budget(PROFILE; elapsed_ms=600_000) ==
        (guarded_ms=3_600_000, attempt_reservation_ms=3_660_000,
        occupied_reservation_ms=6_360_000, normal_cutoff_ms=3_360_000)
    @test_throws ErrorException I.study_budget(PROFILE; elapsed_ms=600_001)
    @test_throws ErrorException I.study_budget(PROFILE; elapsed_ms=true)
    for (field, value) in (("external_wall_ms", 3_389_999), ("solver_limit_s", typemax(Int64)),
            ("pre_bound_ms", 0), ("disk_bytes", true), ("swap_bytes", -1),
            ("archive_ms", typemax(Int64)), ("schema", "legacy"))
        @test_throws ErrorException I.study_budget(merge(PROFILE, Dict(field=>value)))
    end
    decision = Dict("issued_utc"=>"2026-12-25T10:00:00Z", "not_before_utc"=>"2026-12-25T11:00:00Z",
        "expires_utc"=>"2026-12-25T12:00:00Z")
    now = C.timekey("2026-12-25T11:00:00Z")
    facts = (; elapsed_ms=500_000, setup_ms=60_000, remaining_ms=6_360_000,
        provider_remaining_ms=5_800_000, memory_available=100_000, disk_available=500_000,
        guard_armed=true, slot_matches=true)
    @test I.check_entry(PROFILE, decision, now; facts...).normal_cutoff_ms == 3_360_000
    for override in ((; setup_ms=60_001), (; memory_available=99_999),
            (; disk_available=499_999), (; guard_armed=false), (; slot_matches=false),
            (; provider_remaining_ms=5_799_999), (; remaining_ms=6_359_999))
        invalid = merge(facts, override)
        @test_throws ErrorException I.check_entry(PROFILE, decision, now; invalid...)
    end
    @test_throws ErrorException I.check_entry(PROFILE, decision, C.timekey(decision["expires_utc"]); facts...)
    @test I.measured_debit(60_001, 3_600_077) == 3_660_078
    @test_throws ErrorException I.measured_debit(typemax(Int64), 1)
end

@testset "Reserved pre-entry recovery" begin
    pin(c) = repeat(c, 64)
    reserve = Dict("initial"=>"A000001", "recovery"=>"A000002", "scope_sha256"=>pin("a"),
        "changed_executable_sha256"=>pin("b"), "affected_acceptance_sha256"=>pin("c"),
        "envelope"=>PROFILE)
    terminal = Dict("attempt"=>"A000001", "scope_sha256"=>pin("a"), "executable_sha256"=>pin("d"),
        "terminal_sha256"=>pin("e"), "entry_guard_sha256"=>pin("f"), "optimizer_called"=>false,
        "presolve_called"=>false, "tree_empty"=>true, "settled_actual_ms"=>270_828, "slot_reconciled"=>true)
    check(r, t; remaining_ms=6_360_000) =
        I.check_recovery(r, t; remaining_ms, provider_remaining_ms=6_360_000)
    @test check(reserve, terminal).admission == "HOLD"
    @test_throws ErrorException check(reserve, terminal; remaining_ms=6_359_999)
    @test_throws ErrorException check(merge(reserve, Dict("recovery"=>"a000001")), terminal)
    @test_throws ErrorException check(merge(reserve, Dict("changed_executable_sha256"=>pin("d"))), terminal)
    for (key, wrong) in (("optimizer_called", nothing), ("presolve_called", true), ("tree_empty", false),
            ("slot_reconciled", false), ("scope_sha256", pin("b")), ("entry_guard_sha256", ""),
            ("attempt", "A000002"), ("settled_actual_ms", 0))
        @test_throws ErrorException check(reserve, merge(terminal, Dict(key=>wrong)))
    end
end

@testset "Mount boundary and four-phase readback" begin
    mounts = I.linux_mounts(["1 0 8:1 / / rw - ext4 /dev/sda1 rw",
        raw"2 1 8:2 / /opt/data\040root rw - xfs /dev/sda2 rw",
        raw"3 2 0:5 / /opt/data\040root/nested rw - fuse archive rw"])
    @test I.enclosing_mount("/opt/data root/file", mounts).device == "8:2"
    @test I.enclosing_mount("/opt/data root/nested/file", mounts).filesystem == "fuse"
    @test I.enclosing_mount("/opt/Data root/file", mounts).id == "1"
    @test I.enclosing_mount("/opt/data root-extra/file", mounts).id == "1"
    mktempdir() do directory
        root = realpath(directory)
        file = joinpath(root, "row.csv")
        write(file, "result_index\n1\n")
        @test_throws ErrorException I.checked_file(root, "../row.csv")
        artifact = I.W.artifact_ref(root, "row.csv"; role="ORIGINAL", encoding="CSV", rights="FIXTURE")
        pins = Dict{String,String}()
        for phase in I.PHASES
            sections = Dict(key=>Dict() for key in getproperty(I.W.PHASE_SECTIONS, phase))
            links = phase === :preflight ? Dict() : phase === :terminal ?
                Dict("preflight"=>pins["preflight"]) :
                Dict(key=>pins[key] for key in ("preflight", "terminal"))
            receipt = I.W.write_phase!(root, phase; sections, artifacts=[artifact], links)
            pins[string(phase)] = receipt.sha256
        end
        @test length(I.read_evidence(root, pins)) == 4
        @test_throws ErrorException I.read_evidence(root, merge(pins, Dict("terminal"=>pins["preflight"])))
        write(file, "result_index\n2\n")
        @test_throws ErrorException I.read_evidence(root, pins)
    end
end
