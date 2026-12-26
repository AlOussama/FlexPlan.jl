using Test

include("../scripts/paper_a/T01ResearchExecution.jl")
const X = T01ResearchExecution
const C = X.C
const W = X.W

function fixture(attempt)
    budget=Dict("external_wall_ms"=>1800000,"solver_limit_s"=>1200,"pre_bound_ms"=>240000,
        "normal_tail_bound_ms"=>180000,"termination_reserve_ms"=>180000,"backup_plan"=>Dict(),
        "resource_account"=>"ISOLATED")
    gate=Dict{String,Any}(k=>"FIXTURE" for k in ("candidate_id","route_instance","route","scope","date",
        "operator","pf","domain","target","alpha","quota_pct","hours","objective_divisor","issued_utc",
        "not_before_utc","expires_utc","history","workspace_rights","source_case_sha256",
        "cost_bridge_sha256","model_profile_sha256","archived_native_mps_sha256","execution_freeze",
        "producer","production_solver_settings"))
    merge!(gate,Dict("attempt_id"=>basename(attempt),"attempt_directory"=>attempt,
        "monitor_directory"=>joinpath(attempt,"monitor"),"resource_account"=>"ISOLATED","max_attempts"=>1,
        "resources"=>budget,"host_reserve_bytes"=>1024,"available_account_ms"=>1830000,"k03_backup_budget_ms"=>60000))
    approval=(; repository="ISOLATED",pr=42,review=43,approving_principal="INDEPENDENT",
        reviewed_commit=repeat("a",40))
    measured=(;stage="pre",free_bytes=200,retained_bytes=10,available_ram_bytes=100)
    return (;gate,gate_sha=repeat("a",64),approval,measured,claim_setup_budget_ms=30000)
end

if isempty(ARGS)
@testset "Affected v2 evidence and account binding" begin
    gate=fixture(raw"D:\ISOLATED_T01_FIXTURE\attempt").gate
    files=Dict{String,Vector{UInt8}}()
    function bind(label, value)
        path=joinpath(raw"D:\ISOLATED_T01_FIXTURE",label*".json")
        bytes=Vector{UInt8}(codeunits(C.JSON.json(value)))
        files[path]=bytes
        return Dict("locator"=>path,"sha256"=>C.sha(bytes))
    end
    gate["host_id"]="FIXTURE_HOST"
    gate["writer_sid"]="S-1-5-21-99"
    gate["production_root"]=raw"D:\ISOLATED_T01_FIXTURE"
    gate["production_volume_id"]="NTFS-FIXTURE"
    budget=gate["resources"]
    budget["stage_peak_budget_bytes"]=Dict("pre"=>100,"native"=>200,"export"=>300,"persistence"=>400)
    inherited=Dict(k=>1 for k in ("NonConvex","Threads","QCPDual","FeasibilityTol","IntFeasTol","MIPGap",
        "OptimalityTol","Seed"))
    profile=merge(Dict{String,Any}(inherited),Dict("Method"=>-1,"BarConvTol"=>1e-8,"BarQCPConvTol"=>1e-6,
        "BarQCPConvTol_origin"=>"ACTUAL_VERSION_DEFAULT_VIA_STARTED_ENV_API_NO_LOCAL_PARAM_FILE",
        "backend"=>"gurobi","solver_version"=>"13.0.3","TimeLimit"=>1200))
    effective=Dict("schema"=>"paper_a.t01.effective_profile.v1","solver_library_sha256"=>repeat("a",64),
        "settings"=>profile,"inherited_settings"=>inherited,"BarQCPConvTol_api_default"=>1e-6)
    gate["production_solver_settings"]=merge(profile,Dict("effective_settings_receipt"=>bind("effective",effective)))
    gate["producer"]=Dict("solver_library_sha256"=>repeat("a",64),"source_manifest"=>bind("sources",
        Dict("files"=>[Dict("path"=>"scripts/paper_a/"*n) for n in X.SOURCE_NAMES])),
        "native_readback_contract"=>bind("d02",Dict("native_settings"=>merge(inherited,Dict("TimeLimit"=>1800)))))
    freeze=Dict(k=>gate[k] for k in ("producer","candidate_id","route_instance","scope"))
    merge!(freeze,Dict("schema"=>"paper_a.t01.research_execution_freeze.v1",
        "status"=>"INDEPENDENT_ACTUAL_V2_FREEZE_ACCEPTED","independent_receipt_sha256"=>repeat("a",64)))
    gate["execution_freeze"]=bind("freeze",freeze)
    rows=["1/registrations/historical"]
    history=Dict("schema"=>"paper_a.t01.research_account_history.v1","resource_account"=>"ISOLATED",
        "available_account_ms"=>1830000,"full_actual_elapsed_including_overrun"=>true,
        "claim_setup_budget_ms"=>30000,"historical_publications"=>Dict(k=>repeat("a",64) for k in C.LINEAGE),
        "ledger_entries"=>rows)
    gate["history"]=bind("history",history)
    rights=Dict{String,Any}(k=>gate[k] for k in ("production_root","production_volume_id","host_id","writer_sid","scope"))
    merge!(rights,Dict("schema"=>"paper_a.t01.research_workspace_rights.v1","write_and_read_authorized"=>true,
        "approved_solver_entitlement"=>true,"approved_awake_ac"=>true))
    gate["workspace_rights"]=bind("rights",rights)
    archive=Dict("schema"=>"paper_a.t01.research_backup_plan.v1","attempt_id"=>gate["attempt_id"],
        "scope"=>gate["scope"],"separate_failure_domain"=>true,"readback_and_restore"=>true,
        "authorized_data_scope"=>true,"archive_bytes"=>500,"archive_staging_bytes"=>50,
        "k03_increment_bytes"=>100,"k03_ms"=>20000,"archive_ms"=>40000)
    budget["backup_plan"]=bind("archive",archive)
    read_only(path)=files[path]
    @test X.evidence_bindings(gate,rows,read_only).claim_setup_budget_ms==30000
    function check_profile(label, receipt)
        settings=merge(profile,Dict("effective_settings_receipt"=>bind(label,receipt)))
        return X.evidence_bindings(merge(gate,Dict("production_solver_settings"=>settings)),rows,read_only)
    end
    missing=copy(effective)
    delete!(missing,"inherited_settings")
    @test_throws ErrorException check_profile("missing-inherited",missing)
    @test_throws ErrorException check_profile("wrong-inherited",
        merge(effective,Dict("inherited_settings"=>merge(inherited,Dict("Threads"=>2)))))
    @test_throws ErrorException check_profile("inherited-time-limit",
        merge(effective,Dict("inherited_settings"=>merge(inherited,Dict("TimeLimit"=>1800)))))
    @test_throws ErrorException check_profile("wrong-api-default",
        merge(effective,Dict("BarQCPConvTol_api_default"=>1e-7)))
    @test_throws ErrorException check_profile("wrong-signed-limit",
        merge(effective,Dict("settings"=>merge(profile,Dict("TimeLimit"=>1800)))))
    @test_throws ErrorException X.evidence_bindings(gate,[rows...,"1/registrations/new"],read_only)
    @test_throws ErrorException X.evidence_bindings(merge(gate,Dict("available_account_ms"=>1800000)),rows,read_only)
    @test_throws ErrorException X.evidence_bindings(merge(gate,Dict("workspace_rights"=>bind("wrong-rights",
        merge(rights,Dict("approved_solver_entitlement"=>false))))),rows,read_only)
    @test_throws ErrorException X.evidence_bindings(merge(gate,Dict("execution_freeze"=>bind("wrong-freeze",
        merge(freeze,Dict("status"=>"PRODUCER_ONLY"))))),rows,read_only)
    @test_throws ErrorException X.evidence_bindings(merge(gate,Dict("resources"=>merge(budget,
        Dict("backup_plan"=>bind("wrong-archive",merge(archive,Dict("archive_bytes"=>499))))))),rows,read_only)
    @test_throws ErrorException X.evidence_bindings(merge(gate,Dict("k03_backup_budget_ms"=>59999)),rows,read_only)
end

@testset "Affected v2 claim and optimizer stub" begin
    mktempdir(@__DIR__;prefix="t01_v2_fixture_") do directory
        slot=joinpath(directory,"slot")
        attempt=joinpath(directory,"attempt")
        checked=fixture(attempt)
        stages=Symbol[]
        verify(mode)=(push!(stages,mode);checked)
        @test_throws ErrorException X.claim(verify,slot,attempt,repeat("b",64),999)
        @test !ispath(slot) && !ispath(attempt)
        empty!(stages)
        changed(mode)=mode===:idle ? checked : merge(checked,(;approval=merge(checked.approval,(;review=44))))
        @test_throws ErrorException X.claim(changed,slot,attempt,checked.gate_sha,999)
        @test !ispath(slot) && !ispath(attempt)
        joined=X.claim(verify,slot,attempt,checked.gate_sha,999)
        @test stages==[:idle,:acquired]
        @test C.regular(joinpath(slot,"t01_owner.json"))==C.regular(joinpath(attempt,"t01_single_claim.json"))
        @test W.read_phase(attempt,:preflight,joined.preflight_sha256)["sections"]["identity"]["attempt_id"]=="attempt"
        @test_throws Exception X.claim(verify,slot,attempt,checked.gate_sha,999)

        calls=Ref(0)
        stub()=(calls[]+=1)
        identity=Dict("attempt_id"=>"attempt")
        allow()=nothing
        deny()=error("fixture rejection")
        budget=checked.gate["resources"]
        @test_throws ErrorException X.optimizer_boundary(stub,deny,allow,budget,attempt,identity,()->0)
        @test_throws ErrorException X.optimizer_boundary(stub,allow,deny,budget,attempt,identity,()->0)
        @test_throws ErrorException X.optimizer_boundary(stub,allow,allow,budget,attempt,identity,()->240001)
        @test calls[]==0 && !ispath(joinpath(attempt,"optimizer_entry.json"))
        @test X.optimizer_boundary(stub,allow,allow,budget,attempt,identity,()->240000)==1
        @test_throws ErrorException X.optimizer_boundary(stub,allow,allow,budget,attempt,identity,()->0)
        @test calls[]==1

    end
end
end

@testset "R26-57 account closure and terminal binding" begin
    mktempdir(@__DIR__;prefix="t01_v2_settlement_fixture_") do directory
        script=joinpath(@__DIR__,"paper_a_t01_v2_settlement_fixture.ps1")
        monitor=joinpath(@__DIR__,"..","scripts","paper_a","Measure-SeriesBPlusRun.ps1")
        powershell=raw"C:\Program Files\PowerShell\7\pwsh.exe"
        summary=readchomp(`$powershell -NoLogo -NoProfile -File $script $directory $monitor`)
        @test occursin("ISOLATED_V2_SETTLEMENT_PASS",summary)
        verify(root)=begin
            claim=C.regular(joinpath(root,"t01_single_claim.json"))
            X.settled_account(root,basename(root),C.json(claim),C.sha(claim))
        end
        root=joinpath(directory,"normal")
        closure=joinpath(root,"t01_account_close.json")
        @test verify(root)==C.sha(C.regular(closure))
        @test C.json(C.regular(closure))["observation"]["whole_job_debit_ms"]==165
        for name in ("cutoff","account","release","close_flush","unknown_end")
            @test_throws ErrorException verify(joinpath(directory,name))
        end
        for name in ("research_run_manifest_terminal.json","t01_account_close.json")
            path=joinpath(root,name)
            mv(path,path*".fixture")
            @test_throws ErrorException verify(root)
            mv(path*".fixture",path)
            bytes=read(path)
            open(io->write(io," "),path,"a")
            if name=="t01_account_close.json"
                write(path,replace(String(bytes),"\"whole_job_debit_ms\":165"=>"\"whole_job_debit_ms\":164"))
            end
            @test_throws ErrorException verify(root)
            write(path,bytes)
        end
        write(joinpath(root,"monitor","t01_deadline_miss.json.pending"),"torn fixture")
        @test_throws ErrorException verify(root)
    end
end
