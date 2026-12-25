using Test, JSON, Dates
include(joinpath(@__DIR__,"..","scripts","paper_a","T01ProductionContract.jl"))
include(joinpath(@__DIR__,"..","scripts","paper_a","SeriesBPlusResultEvidence.jl"))
const C=T01ProductionContract
const NativeEvidence=SeriesBPlusResultEvidence
const CURRENT=C.timekey("2026-12-24T21:59:00Z")
const VALID=Dict("issued_utc"=>"2026-12-24T21:58:00Z","not_before_utc"=>"2026-12-24T21:58:20Z",
    "expires_utc"=>"2026-12-24T23:59:00Z")
const CURRENT_SCHEMA=C.manifest_schema()
const CONTROLLED_PROPOSAL=read(ARGS[1])
const SCRATCH=ARGS[2]
const FIXTURE_ID="T01-07A04-R0972-A999999"

function fixtures()
    files=Dict{String,Vector{UInt8}}()
    function add(label, data)
        path=joinpath(raw"C:\ISOLATED_T01_FIXTURE",label*".json")
        files[path]=data isa Vector{UInt8} ? data : collect(codeunits(JSON.json(data)))
        return Dict("locator"=>path,"sha256"=>C.sha(files[path]))
    end
    stub=add("unused",Dict("scope"=>"ISOLATED_FIXTURE_ONLY"))
    literal(r)=haskey(r,"const") ? r["const"] :
        haskey(r,"\$ref") ? (r["\$ref"]=="#/\$defs/ref" ? deepcopy(stub) :
        r["\$ref"]=="#/\$defs/git" ? repeat("f",40) :
        r["\$ref"]=="#/\$defs/digest" ? repeat("f",64) : "FIXTURE") :
        r["type"]=="object" ? Dict(k=>literal(v) for (k,v) in r["properties"]) : get(r,"minimum",1)
    g=literal(CURRENT_SCHEMA)
    merge!(g,VALID)
    g["attempt_id"]=FIXTURE_ID
    g["production_root"]=match(r"Exakte vorgeschlagene neue produktive Wurzel \x60([^\x60]+)\x60",
        String(copy(CONTROLLED_PROPOSAL))).captures[1]
    g["attempt_directory"]=joinpath(g["production_root"],"BPLUS_CORE_ATTEMPTS",FIXTURE_ID)
    g["monitor_directory"]=joinpath(g["attempt_directory"],"monitor")
    g["resource_account"]="ISOLATED_TEST_ACCOUNT"
    r=g["resources"]
    merge!(r,Dict("solver_limit_s"=>1200,"external_wall_ms"=>1800000,"pre_bound_ms"=>240000,
        "normal_tail_bound_ms"=>180000,"termination_reserve_ms"=>180000,
        "minimum_available_ram_bytes"=>8*2^30,"process_tree_memory_budget_bytes"=>4*2^30,
        "resource_account"=>g["resource_account"],"stage_peak_budget_bytes"=>
            Dict("pre"=>256*2^20,"native"=>320*2^20,"export"=>704*2^20,"persistence"=>1152*2^20)))
    settings=g["production_solver_settings"]
    settings["TimeLimit"]=1200
    settings["BarQCPConvTol"]=1e-6
    settings["BarQCPConvTol_origin"]="ACTUAL_VERSION_DEFAULT_VIA_STARTED_ENV_API_NO_LOCAL_PARAM_FILE"
    settings["effective_settings_receipt"]=add("effective",Dict("schema"=>"paper_a.t01.effective_profile.v1",
        "solver_library_sha256"=>g["producer"]["solver_library_sha256"],"settings"=>copy(settings)))
    pubs=Dict(k=>repeat("a",64) for k in C.LINEAGE)
    for (name,(role,status,fields)) in C.PINS
        document=merge(VALID,Dict("schema"=>"paper_a.t01.semantic_evidence.v1",
            "role"=>role,"kind"=>name,"status"=>status,
            "bindings"=>Dict(k=>g[k] for k in (C.IDENTITY_KEYS...,fields...)),
            "purpose"=>"E02/C3/C4 P05/P06","historical_publications"=>pubs,"all_later_publications_checked"=>true))
        for key in ("full_actual_elapsed_including_overrun","production_write","external_data_rights",
                    "independent_restore_verified","reader_rights_verified","job_tree_stop_verified",
                    "explicit_suspend_prevention_verified","durable_partial_and_terminal_verified","license_ready","slot_available")
            document[key]=true
        end
        g["evidence"][name]=add(name,document)
    end
    a=merge(VALID,Dict("schema"=>"paper_a.t01.controlled_authority.v1","origin"=>"S-GOV","revoked"=>false,
        "superseded"=>false,"status"=>"CURRENT","controlled_custody"=>add("custody",CONTROLLED_PROPOSAL),
        "gate_sha256"=>"","decision"=>stub))
    function seal!(gate)
        bytes=collect(codeunits(JSON.json(gate)))
        a["gate_sha256"]=C.sha(bytes)
        participants=("candidate_id","attempt_id","route","scope","production_root","production_volume_id")
        merge!(a,Dict(k=>gate[k] for k in participants if haskey(gate,k)))
        a["decision"]=add("decision",merge(VALID,Dict("schema"=>"paper_a.t01.individual_decision.v1",
            "authority"=>"S-GOV","revoked"=>false,"status"=>"AUTHORIZED","gate_sha256"=>a["gate_sha256"]),
            Dict(k=>gate[k] for k in participants if haskey(gate,k))))
        return bytes
    end
    return (;g,a,files,add,seal!)
end

@testset "Actual shared validator and invocation, isolated authority only" begin
    f=fixtures()
    read_fixture(p)=f.files[p]
    validate(g=f.g)=C.validate(f.seal!(g),f.a,CURRENT,read_fixture)
    checked=validate()
    @test C.invocation(checked.gate)==(;macro2_route=:unscaled_edge,pf="DCP",target="G0",alpha=2,integer=false,backend=:gurobi)
    @test checked.gate["attempt_id"]==FIXTURE_ID
    valid=f.seal!(f.g)
    @test_throws Exception C.validate(valid,Dict(),CURRENT,read_fixture)
    @test_throws Exception C.validate(vcat(valid,UInt8(' ')),f.a,CURRENT,read_fixture)
    @test_throws Exception C.validate(valid,merge(f.a,Dict("origin"=>"ORCH")),CURRENT,read_fixture)
    @test_throws Exception C.validate(valid,merge(f.a,Dict("revoked"=>true)),CURRENT,read_fixture)
    @test_throws Exception C.validate(valid,merge(f.a,Dict("superseded"=>true)),CURRENT,read_fixture)
    @test_throws Exception C.validate(valid,f.a,C.timekey("2026-12-25T00:00:00Z"),read_fixture)
    @test_throws Exception C.validate(valid,f.a,C.timekey("2026-12-24T21:57:00Z"),read_fixture)
    @test_throws Exception C.validate(valid,f.a,C.timekey("2026-12-24T23:58:00Z"),read_fixture)
    dup=vcat(valid[1:end-1],collect(codeunits(",\"route\":\"shadow\"}")))
    @test_throws JSON.DuplicateKeyError C.validate(dup,merge(f.a,Dict("gate_sha256"=>C.sha(dup))),CURRENT,read_fixture)
    for (key,bad) in ("mode"=>"TECHNICAL","candidate_id"=>"T02","route"=>"EXACT_PSD","domain"=>"I",
                     "source_case_sha256"=>repeat("a",64),"attempt_id"=>"T01-07A04-R0972-A000000",
                     "historical_001_registration_sha256"=>repeat("b",64),"production_root"=>raw"E:\wrong",
                     "production_volume_id"=>"OTHER_DISK","attempt_directory"=>raw"D:\other",
                     "monitor_directory"=>joinpath(f.g["monitor_directory"],".."),"permission"=>1,
                     "resource_account"=>"OTHER_ACCOUNT","evidence"=>nothing,"max_attempts"=>1.0)
        @test_throws Exception validate(merge(f.g,Dict(key=>bad)))
    end
    @test_throws Exception validate(merge(f.g,Dict("fixture_only"=>true)))
    @test_throws Exception validate(filter(kv->first(kv)!="permission",f.g))
    for (group,key,bad) in (("resources","solver_limit_s",1201),("resources","solver_limit_s",1100),
            ("resources","external_wall_ms",1800001),("resources","external_wall_ms",1799000),
            ("resources","one_slot",false),("resources","free_floor_bytes",0),
            ("production_solver_settings","Method",2),("production_solver_settings","BarQCPConvTol",0.0),
            ("production_solver_settings","BarQCPConvTol",1e-7),("producer","consumer_tree",repeat("a",40)))
        g=deepcopy(f.g)
        g[group][key]=bad
        @test_throws Exception validate(g)
    end
    for (field,key,bad) in (("independent_raw_native_terminal_export","role","ORCH"),
            ("owner_custody_and_data_rights","production_write",false),
            ("independent_backup_reader_restore","independent_restore_verified",false),
            ("guard_process_tree_suspend","explicit_suspend_prevention_verified",false),
            ("host_license_slot","slot_available",false),
            ("no_repeat_exception","purpose","OTHER"),
            ("independent_operational_live_review","status","BLOCKED"))
        g=deepcopy(f.g)
        ref=g["evidence"][field]
        modified=merge(C.json(read_fixture(ref["locator"])),Dict(key=>bad))
        g["evidence"][field]=f.add("tampered_"*field,modified)
        @test_throws Exception validate(g)
    end
    corrupt=copy(read_fixture(f.g["evidence"]["resource_grant"]["locator"]))
    corrupt[end]=0x20
    f.files[f.g["evidence"]["resource_grant"]["locator"]]=corrupt
    @test_throws Exception validate()
    for path in (raw"D:\target\..\monitor",raw"D:\target\monitor:stream",raw"D:\target\NUL",
                 raw"D:\target\trailing.",raw"\\server\share\output",raw"D:\target\\monitor")
        @test_throws Exception C.windows_path(path)
    end
    @test C.windows_path(raw"D:\target\monitor")==raw"D:\target\monitor"
    @test C.no_reparse(realpath(ARGS[3]))==realpath(ARGS[3])
    @test_throws ErrorException C.no_reparse(ARGS[3])
end

@testset "Serialized attempt claim, denial, immutable terminal and partial receipts" begin
    mktempdir(SCRATCH) do temp
        ledger=mkdir(joinpath(temp,"ledger"))
        lock=joinpath(temp,"account.lock")
        attempt=joinpath(ledger,"synthetic-one")
        request=(;gate_sha=repeat("a",64))
        receipt(r)=(;digest=r.gate_sha,authority="ISOLATED_TEST_ONLY",optimizer_calls=0)
        @test_throws Exception C.claim(_->error("denied"),lock,attempt,receipt)
        @test !ispath(lock) && !ispath(attempt)
        @test_throws Exception C.claim(held->held ? (;gate_sha=repeat("b",64)) : request,lock,attempt,receipt)
        @test !ispath(lock) && !ispath(attempt)
        trials=map(1:2) do _
            Threads.@spawn try
                C.claim(_->request,lock,attempt,receipt)
                true
            catch
                false
            end
        end
        @test sum(fetch.(trials))==1
        @test isdir(lock)
        @test C.json(read(joinpath(attempt,"t01_single_claim.json")))["authority"]=="ISOLATED_TEST_ONLY"
        rm(joinpath(lock,"t01_owner.json"))
        rm(lock)
        @test_throws Exception C.claim(_->request,lock,attempt,receipt)
        @test !ispath(lock)
        for label in ("success_shaped","primal_only","raw_error","no_result","limit","solver_error","kill","interrupted")
            directory=mkdir(joinpath(temp,label))
            order=String[]
            raw=()->begin
                push!(order,"raw")
                label=="raw_error" && error("synthetic native attribute failure")
                if label in ("kill","interrupted")
                    write(joinpath(directory,"raw.json.pending"),"{\"fixture\":")
                    error("synthetic interrupted raw write")
                end
                status=label=="no_result" ? NativeEvidence.MOI.NO_SOLUTION : NativeEvidence.MOI.FEASIBLE_POINT
                dual_status=label in ("primal_only","no_result") ? NativeEvidence.MOI.NO_SOLUTION : status
                arrays=NativeEvidence.t01_native_arrays((name,n)->begin
                    label=="solver_error" && name=="QCPi" && error("synthetic failing attribute")
                    label=="limit" && name=="RC" && return fill(1.,n+1)
                    fill(1.,n)
                end,(;columns=2,linear_rows=3,quadratic_rows=1),1,status,dual_status)
                C.atomic_record(joinpath(directory,"raw.json"),arrays)
            end
            primal=()->begin
                push!(order,"primal")
                if label in ("no_result","kill")
                    return (;available=false)
                end
                C.atomic_record(joinpath(directory,"primal.json"),(;fixture=true,plan=[3.],cost=20.))
            end
            terminal=C.terminal(directory,(;fixture=label,optimizer_called=false),raw,primal)
            t=C.json(read(terminal))
            @test order==["raw","primal"]
            @test t["original_dual"]=="BLOCKED" && t["new_original_L"]===nothing
            @test t["optimizer_state"]["optimizer_called"]===false
            @test length(t["inventory"])>=1
            @test haskey(t["failures"],"raw_native")== (label in ("raw_error","kill","interrupted"))
            @test_throws Exception C.atomic_record(terminal,(;overwrite=true))
            if label in ("success_shaped","primal_only","limit","solver_error")
                arrays=C.json(read(joinpath(directory,"raw.json")))["arrays"]
                @test arrays["X"]["value"]==[1.0,1.0]
                expected=Dict("success_shaped"=>("Pi",nothing),"primal_only"=>("Pi","RESULT_STATUS_EXCLUDES_ATTRIBUTE"),
                    "limit"=>("RC","NATIVE_ARRAY_LENGTH_MISMATCH"),"solver_error"=>("QCPi","NATIVE_ATTRIBUTE_ERROR:ErrorException"))
                attr,reason=expected[label]
                @test arrays[attr]["reason"]==reason
            end
        end
    end
end

@testset "Actual resource and monotonic time predicates" begin
    f=fixtures()
    r=f.g["resources"]
    @test isnothing(C.time_budget(r,240000)) || C.time_budget(r,240000)===true
    @test_throws Exception C.time_budget(r,240001)
    @test_throws Exception C.time_budget(r,-1)
    @test_throws Exception C.time_budget(merge(r,Dict("termination_reserve_ms"=>180001)))
    @test_throws Exception C.time_budget(merge(r,Dict("solver_limit_s"=>true)))
    @test isnothing(C.resource_check(r,320*2^20,200*2^20,16*2^30,10*2^30,9*2^30)) ||
        C.resource_check(r,320*2^20,200*2^20,16*2^30,10*2^30,9*2^30)===true
    @test_throws Exception C.resource_check(r,320*2^20,0,8*2^30,10*2^30,9*2^30)
    @test_throws Exception C.resource_check(r,320*2^20,321*2^20,16*2^30,10*2^30,9*2^30)
    @test_throws Exception C.resource_check(r,320*2^20,0,16*2^30,24*2^30,9*2^30)
    @test_throws Exception C.resource_check(r,320*2^20,0,16*2^30,10*2^30,7*2^30)
end

println("ISOLATED_FIXTURES_ONLY | optimizer_calls=0 | presolve_calls=0 | production_claims=0")
