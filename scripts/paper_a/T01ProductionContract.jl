module T01ProductionContract

using Dates, JSON, SHA

const ROOT = dirname(dirname(@__DIR__))
const SCHEMA_PATH = joinpath(@__DIR__, "T01ProductionGateV1.json")
const SCHEMA_SHA = "a07460b00ce10a4b6df47d838d9c16dfd85df964173379487f5508383548f350"
const PROPOSAL_SHA = "cb37d8f7a513f41833303954079d33fabccb69cc9bc5a0717482742f421cccee"
const POSITION = "P-Q70-D24-DCP-C-G0-A2-PSD-EXACT_PSD"
const LEGACY = "E:/ResearchResults/FlexPlan_UC_GSCR/M2A_S3_S4_BPLUS_669D01D_20261205"
const STOCK = (LEGACY, replace(LEGACY, "E:"=>"D:"),
    "E:/ResearchResults/FlexPlan_UC_GSCR/M2A_S3_S4_BPLUS_REDUCED_20261211",
    "D:/<CONTROLLED_LOCAL_CUSTODY_08>")
const HISTORICAL_ROOT = joinpath(dirname(STOCK[end]), "T01_PRODUCTION")
const FOLLOWUP_ROOT = "E:/ResearchResults/FlexPlan_UC_GSCR/T01_PRODUCTION"
const FOLLOWUP_KEY = "T01-07A04-R0972-A000002"
const HISTORICAL_WALL_MS = 1_800_000
const FOLLOWUP_WALL_MS = 2_100_000
const LEDGER_ROOTS = (STOCK[1:3]..., HISTORICAL_ROOT, FOLLOWUP_ROOT)
const D02_SHA = "03979fb5c57ea3c5fbaa1572e6239927fac6baadbde8664a270527880ef19568"
const IDENTITY_KEYS = ("candidate_id", "route_instance", "route", "scope",
    "source_case_sha256", "cost_bridge_sha256", "model_profile_sha256", "archived_native_mps_sha256")
const FINAL_KEYS = ("producer", "production_root", "production_volume_id")
const ATTEMPT_KEYS = ("attempt_id", "attempt_directory", "monitor_directory", "resource_account")
const PINS = Dict(
    "independent_production_T_FREEZE"=>("INDEPENDENT_TECHNICAL", "ACCEPTED", FINAL_KEYS),
    "independent_primal_plan_cost_export"=>("INDEPENDENT_TECHNICAL", "ACCEPTED", FINAL_KEYS),
    "independent_raw_native_terminal_export"=>("INDEPENDENT_TECHNICAL", "ACCEPTED", FINAL_KEYS),
    "independent_operational_live_review"=>("INDEPENDENT_OPERATIONAL", "READY",
        (FINAL_KEYS..., ATTEMPT_KEYS..., "resources", "production_solver_settings")),
    "resource_grant"=>("S-GOV", "GRANTED", (ATTEMPT_KEYS..., "resources")),
    "no_repeat_exception"=>("S-GOV", "AUTHORIZED",
        (ATTEMPT_KEYS..., "historical_001_registration_sha256", "historical_001_terminal_sha256", "max_attempts")),
    "existing_registration_and_prior_publications"=>("S-GOV", "REGISTERED", (ATTEMPT_KEYS...,)),
    "owner_custody_and_data_rights"=>("OWNER", "AUTHORIZED", (FINAL_KEYS..., ATTEMPT_KEYS...)),
    "production_disk_ram_budget"=>("INDEPENDENT_OPERATIONAL", "READY",
        (FINAL_KEYS..., ATTEMPT_KEYS..., "resources")),
    "independent_backup_reader_restore"=>("INDEPENDENT_OPERATIONAL", "READY",
        (FINAL_KEYS..., ATTEMPT_KEYS..., "resources")),
    "guard_process_tree_suspend"=>("INDEPENDENT_OPERATIONAL", "READY",
        (FINAL_KEYS..., ATTEMPT_KEYS..., "resources")),
    "time_and_persistence_proof"=>("INDEPENDENT_OPERATIONAL", "READY",
        (FINAL_KEYS..., ATTEMPT_KEYS..., "resources")),
    "host_license_slot"=>("INDEPENDENT_OPERATIONAL", "READY",
        (FINAL_KEYS..., ATTEMPT_KEYS..., "resources")),
    "original_replay_K03_contract"=>("INDEPENDENT_TECHNICAL", "ACCEPTED", FINAL_KEYS))
const LINEAGE = ("001", "002", "R1A", "R1B", "004", "007", "X007")
const HEX = r"^[0-9a-f]{64}$"
const POSITIVE_ID = r"^T01-07A04-R0972-A(?!000000)[0-9]{6}$"
const UTC = r"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]{1,9})?Z$"
const SHA_JULIA = "93b23a2e6b38fbd179c6ffa4bf80f0a820b3ee0a919ac253bba183f356a1364a"
const SHA_GUROBI = "8cb168a8766f157f9c5cac11764ec35c6dd68cf7fd9d9b5f830d3b8d2f82a9fc"

require(ok, msg) = ok === true || error(msg)
sha(bytes::Vector{UInt8}) = bytes2hex(sha256(bytes))
sha(path::AbstractString) = open(io -> bytes2hex(sha256(io)), path)
json(bytes) = JSON.parse(String(copy(bytes)); dicttype=Dict{String,Any}, duplicate_keys=:error)
integer(x) = x isa Integer && !(x isa Bool) && typemin(Int64) <= x <= typemax(Int64)
finite_number(x) = x isa Real && !(x isa Bool) && isfinite(x)
pathkey(path) = uppercase(replace(path, '\\'=>'/'))
digest(x) = x isa AbstractString && occursin(HEX,x)
id(x) = x isa AbstractString && 0 < length(x) <= 256 && !isempty(strip(x))
object(x, keys_required) = x isa AbstractDict && Set(keys(x))==Set(keys_required)

function same(actual, expected)
    expected isa Bool && return actual === expected
    expected isa Integer && return integer(actual) && actual==expected
    expected isa AbstractFloat && return finite_number(actual) && actual==expected
    return isequal(actual,expected)
end

function check_schema(value, rule, defs, field)
    if haskey(rule,"\$ref")
        return check_schema(value, defs[last(split(rule["\$ref"],'/'))], defs, field)
    end
    if haskey(rule,"const")
        return require(same(value,rule["const"]), "T01 invalid constant: $field")
    end
    t = rule["type"]
    if t=="object"
        require(object(value,rule["required"]), "T01 unexpected/missing/null object fields: $field")
        for (k,v) in value
            check_schema(v,rule["properties"][k],defs,"$field.$k")
        end
    elseif t=="string"
        require(value isa AbstractString && get(rule,"minLength",0)<=length(value)<=get(rule,"maxLength",2048) &&
            !isempty(strip(value)) && (!haskey(rule,"pattern") || occursin(Regex(rule["pattern"]),value)),
            "T01 invalid string: $field")
    elseif t in ("integer","number")
        require((t=="integer" ? integer(value) : finite_number(value)) &&
            get(rule,"minimum",-Inf)<=value<=get(rule,"maximum",Inf) &&
            value>get(rule,"exclusiveMinimum",-Inf), "T01 invalid numeric type/value: $field")
    else
        error("Unsupported T01 schema type: $field")
    end
    return nothing
end

function timekey(s)
    require(s isa AbstractString && occursin(UTC,s), "T01 UTC literal required")
    base = DateTime(s[1:19], dateformat"yyyy-mm-ddTHH:MM:SS")
    fraction = length(s)>20 ? parse(Int,rpad(s[21:end-1],9,'0')) : 0
    return 1_000_000_000 * (Dates.value(base-DateTime(1970)) ÷ 1000) + fraction
end

clock_utc() = string(now(UTC_CALENDAR))*"Z"
const UTC_CALENDAR = Dates.UTC
function valid_time(doc, current; remaining_ms=0)
    issued, starts, ends = timekey(doc["issued_utc"]), timekey(doc["not_before_utc"]), timekey(doc["expires_utc"])
    require(issued<=starts<ends && starts<=current<ends &&
        ends-current>=remaining_ms*1_000_000, "T01 authorization not current or insufficient validity")
    return nothing
end

function time_budget(r, elapsed=0; wall_cap_ms=HISTORICAL_WALL_MS)
    w,p,t,emergency,n = (r["external_wall_ms"],r["pre_bound_ms"],r["normal_tail_bound_ms"],
        r["termination_reserve_ms"],r["solver_limit_s"])
    require(all(integer,(w,p,t,emergency,n,elapsed)) && 0<emergency<w<=wall_cap_ms &&
        0<p<=w && 0<t<=w && 0<n<=1200 && Int128(p)+Int128(1000)*n+t<=Int128(w)-emergency &&
        0<=elapsed<=p && Int128(elapsed)+Int128(1000)*n+t<=Int128(w)-emergency, "T01 signed whole-job/entry budget failed")
end

function windows_path(path)
    require(path isa AbstractString && occursin(r"^[A-Za-z]:[\\/]",path) &&
        !occursin(r"[\x00-\x1f<>:\x22|?*]",path[3:end]),"T01 local absolute Windows path required")
    parts = split(replace(path[4:end],'\\'=>'/'),'/')
    for s in parts
        require(!isempty(s) && !endswith(s,'.') && !endswith(s,' ') &&
            !occursin(r"(?i)^(CON|PRN|AUX|NUL|COM[1-9¹²³]|LPT[1-9¹²³])(?:\.|$)",s),
            "T01 invalid Windows path component")
    end
    return path
end

function invocation(g)
    require(g["candidate_id"]==POSITION && g["route_instance"]=="R0972" &&
        g["route"]=="G0-FULL-EDGE/unscaled_edge" && g["domain"]=="C" && g["pf"]=="DCP" &&
        g["target"]=="G0" && g["alpha"]==2 && g["hours"]==24 && g["objective_divisor"]==1,
        "T01 production invocation identity differs")
    return (;macro2_route=:unscaled_edge,pf="DCP",target="G0",alpha=2,integer=false,backend=:gurobi)
end

function check_paths(g, designated)
    root = windows_path(g["production_root"])
    require((startswith(pathkey(root),"D:/") ||
        (g["attempt_id"]==FOLLOWUP_KEY && pathkey(root)==pathkey(FOLLOWUP_ROOT))) &&
        pathkey(root)==pathkey(windows_path(designated)),
        "T01 designated production root differs")
    attempt = joinpath(root,"BPLUS_CORE_ATTEMPTS",g["attempt_id"])
    require(pathkey(windows_path(g["attempt_directory"]))==pathkey(attempt) &&
        pathkey(windows_path(g["monitor_directory"]))==pathkey(joinpath(attempt,"monitor")),
        "T01 attempt or monitor path differs")
    return nothing
end

function file_ref(ref, read_regular)
    require(object(ref,("locator","sha256")) && digest(ref["sha256"]), "T01 invalid evidence descriptor")
    bytes = read_regular(windows_path(ref["locator"]))
    require(sha(bytes)==ref["sha256"], "T01 evidence digest mismatch")
    return bytes
end

function k03_target(attempt, output, result_index, custody_root)
    require(integer(result_index) && result_index>0,"T01 K03 requires a positive result index")
    windows_path(attempt); windows_path(custody_root); windows_path(output)
    key=basename(attempt)
    require(occursin(POSITIVE_ID,key) && (startswith(pathkey(custody_root),"D:/") ||
        (key==FOLLOWUP_KEY && pathkey(custody_root)==pathkey(FOLLOWUP_ROOT))) &&
        pathkey(attempt)==pathkey(joinpath(custody_root,"BPLUS_CORE_ATTEMPTS",key)),
        "T01 K03 attempt must match the bound production custody")
    expected=joinpath(attempt,"k03_result_$result_index")
    require(pathkey(output)==pathkey(expected),"T01 K03 output must be the exact same-attempt result directory")
    return expected
end

function manifest_schema()
    bytes=read(SCHEMA_PATH)
    require(sha(bytes)==SCHEMA_SHA,"T01 version-1 schema changed")
    return json(bytes)
end

function evidence_records(g, current, regular; remaining_ms)
    records = Dict{String,Any}()
    for (name,(role,status,fields)) in PINS
        record = json(file_ref(g["evidence"][name],regular))
        require(record["schema"]=="paper_a.t01.semantic_evidence.v1" &&
            record["kind"]==name && record["role"]==role && record["status"]==status,
            "T01 evidence authority or scope differs: $name")
        valid_time(record,current;remaining_ms)
        bindings=record["bindings"]
        require(object(bindings,(IDENTITY_KEYS...,fields...)) &&
            all(k->same(bindings[k],g[k]), keys(bindings)),
            "T01 evidence does not bind the exact case/scope/attempt: $name")
        records[name]=record
    end
    reg = records["existing_registration_and_prior_publications"]
    publications=reg["historical_publications"]
    require(publications isa AbstractDict && all(k->haskey(publications,k),LINEAGE) &&
        all(digest,values(publications)) && reg["all_later_publications_checked"]===true &&
        records["no_repeat_exception"]["historical_publications"]==publications &&
        records["no_repeat_exception"]["purpose"]=="E02/C3/C4 P05/P06",
        "T01 No-Repeat or historical publication chain differs")
    require(records["resource_grant"]["full_actual_elapsed_including_overrun"]===true &&
        records["owner_custody_and_data_rights"]["production_write"]===true &&
        records["owner_custody_and_data_rights"]["external_data_rights"]===true &&
        records["independent_backup_reader_restore"]["independent_restore_verified"]===true &&
        records["independent_backup_reader_restore"]["reader_rights_verified"]===true &&
        records["guard_process_tree_suspend"]["job_tree_stop_verified"]===true &&
        records["guard_process_tree_suspend"]["explicit_suspend_prevention_verified"]===true &&
        records["time_and_persistence_proof"]["durable_partial_and_terminal_verified"]===true &&
        records["host_license_slot"]["license_ready"]===true && records["host_license_slot"]["slot_available"]===true,
        "T01 actual operational/rights evidence is incomplete")
    return records
end

function validate(gate_bytes, authenticated, current, regular; remaining_ms=nothing)
    require(authenticated["schema"]=="paper_a.t01.controlled_authority.v1" &&
        authenticated["origin"]=="S-GOV" && authenticated["status"]=="CURRENT" &&
        authenticated["revoked"]===false && authenticated["superseded"]===false &&
        digest(authenticated["gate_sha256"]) && sha(gate_bytes)==authenticated["gate_sha256"],
        "T01 independently controlled authorization unavailable or gate bytes differ")
    g=json(gate_bytes)
    schema=manifest_schema()
    check_schema(g,schema,schema["\$defs"],"gate")
    require(occursin(POSITIVE_ID,g["attempt_id"]), "T01 invalid attempt key")
    r=g["resources"]
    remaining = isnothing(remaining_ms) ? r["external_wall_ms"] : remaining_ms
    valid_time(g,current;remaining_ms=remaining)
    valid_time(authenticated,current;remaining_ms=remaining)
    time_budget(r)
    require(g["resource_account"]==r["resource_account"] &&
        g["production_solver_settings"]["TimeLimit"]==r["solver_limit_s"] &&
        r["process_tree_memory_budget_bytes"]<=r["minimum_available_ram_bytes"] &&
        maximum(values(r["stage_peak_budget_bytes"]))<=r["retained_stock_cap_bytes"]-r["additional_margin_bytes"],
        "T01 account, solver limit or resource envelope differs")
    decision=json(file_ref(authenticated["decision"],regular))
    valid_time(decision,current;remaining_ms=remaining)
    require(decision["schema"]=="paper_a.t01.individual_decision.v1" && decision["authority"]=="S-GOV" &&
        decision["status"]=="AUTHORIZED" && decision["revoked"]===false &&
        decision["gate_sha256"]==authenticated["gate_sha256"] &&
        all(k->same(decision[k],g[k]) && same(authenticated[k],g[k]),
            ("candidate_id","attempt_id","route","scope","production_root","production_volume_id")),
        "T01 individual S-GOV decision binding differs")
    proposal=file_ref(authenticated["controlled_custody"],regular)
    require(sha(proposal)==PROPOSAL_SHA,"T01 controlled custody proposal changed")
    # The reviewed attachment is the binding source of the private literal path.
    designated=match(r"Exakte vorgeschlagene neue produktive Wurzel \x60([^\x60]+)\x60",String(copy(proposal)))
    require(!isnothing(designated),"T01 selected root missing from custody proposal")
    check_paths(g,only(designated.captures))
    invocation(g)
    records = evidence_records(g,current,regular;remaining_ms=remaining)
    for k in ("backup_plan",)
        file_ref(r[k],regular)
    end
    settings = g["production_solver_settings"]
    effective = json(file_ref(settings["effective_settings_receipt"],regular))
    require(effective["schema"]=="paper_a.t01.effective_profile.v1" &&
        effective["solver_library_sha256"]==g["producer"]["solver_library_sha256"] &&
        all(k->same(effective["settings"][k],settings[k]),
            ("Method","NonConvex","Threads","QCPDual","BarConvTol","BarQCPConvTol","BarQCPConvTol_origin",
                "FeasibilityTol","IntFeasTol","MIPGap","OptimalityTol","Seed")),
        "T01 effective inherited profile evidence differs")
    return (;gate=g,gate_sha=authenticated["gate_sha256"], effective, records)
end

boot_ms() = Int(ccall((:GetTickCount64,"kernel32"),stdcall,UInt64,()))
function no_reparse(path)
    windows_path(path)
    p = path
    while length(p)>3
        wide = transcode(UInt16,p*"\0")
        attrs=ccall((:GetFileAttributesW,"kernel32"),stdcall,UInt32,(Ptr{UInt16},),wide)
        require(attrs!=0xffffffff && (attrs & 0x400)==0, "T01 missing or reparse path component")
        p=dirname(p)
    end
    require(pathkey(realpath(path))==pathkey(path),"T01 noncanonical path")
    return path
end

function regular(path)
    no_reparse(path)
    require(isfile(path),"T01 controlled evidence must be a regular file")
    return read(path)
end

function windows_control(args...)
    script=joinpath(@__DIR__,"T01WindowsControl.ps1")
    exe=raw"C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe"
    return readchomp(Cmd([exe,"-NoLogo","-NoProfile","-NonInteractive","-File",script,args...]))
end

function authority()
    Sys.iswindows() || error("T01 authority requires the reviewed Windows host")
    # No CLI/env selector and no fixture fallback for this independently provisioned receipt.
    return json(base64decode(windows_control("Authority")))
end

using Base64: base64decode

function current_resources(g,stage; active_bytes=0, minimum_ram=nothing)
    r=g["resources"]
    peak=r["stage_peak_budget_bytes"][stage]
    roots = pathkey(g["production_root"])==pathkey(FOLLOWUP_ROOT) ?
        (STOCK...,HISTORICAL_ROOT,g["production_root"]) : (STOCK...,g["production_root"])
    retained=sum(filesize(joinpath(dir,n)) for root in roots
        for (dir,_,files) in walkdir(root;follow_symlinks=false) for n in files;init=Int128(0))
    free=diskstat(g["production_root"]).available
    ram=Sys.free_memory()
    # The stage envelope is cumulative; previous attempt bytes are already counted in stock/free.
    resource_check(r,peak,active_bytes,free,retained,ram; minimum_ram)
    return (;stage,active_bytes,free_bytes=free,retained_bytes=retained,available_ram_bytes=ram)
end

function resource_check(r,peak,active_bytes,free,retained,ram; minimum_ram=nothing)
    require(0<=active_bytes<=peak,"T01 current attempt exceeds the next stage envelope")
    additional=peak-active_bytes
    require(free>=Int128(r["free_floor_bytes"])+r["additional_margin_bytes"]+additional &&
        retained+additional<=r["retained_stock_cap_bytes"] &&
        ram>=something(minimum_ram,r["minimum_available_ram_bytes"]),
        "T01 measured disk, retention or RAM reserve is insufficient")
    return nothing
end

function approved_source(g, case, inputs, bridge)
    p=g["producer"]
    git(args...) = readchomp(Cmd(["git","-C",ROOT,args...]))
    require(git("rev-parse","HEAD")==p["consumer_commit"] && git("log","-1","--format=%T")==p["consumer_tree"] &&
        sha(read(Cmd(["git","-C",ROOT,"diff","--binary","HEAD","--"])))==p["tracked_diff_sha256"],
        "T01 corrected source HEAD/tree/diff differs")
    m=json(file_ref(p["source_manifest"],regular))
    require(m["schema"]=="paper_a.t01.production_sources.v1" && m["d02_manifest_sha256"]==D02_SHA,
        "T01 production source manifest lacks D02 lineage")
    d02=joinpath(STOCK[end],"QUAL_20261224_D02","technical_manifest.json")
    require(sha(d02)==D02_SHA,"T01 frozen D02 source manifest changed")
    names=Set(keys(json(read(d02))["source"]["files"]))
    union!(names,("scripts/paper_a/"*n for n in ("T01ProductionContract.jl","T01ProductionRun.jl",
        "T01ProductionGateV1.json","T01WindowsControl.ps1","replay_registered_d24.jl")))
    listed=String[]
    for entry in m["files"]
        name=entry["path"]
        require(name isa String && occursin(r"^[a-zA-Z0-9_.-]+(?:/[a-zA-Z0-9_.-]+)*$",name) &&
            all(s->!(s in (".","..")),split(name,'/')) && digest(entry["sha256"]),
            "T01 unsafe source manifest path")
        file=joinpath(ROOT,split(name,'/')...)
        require(sha(regular(file))==entry["sha256"],"T01 final source file changed: $name")
        push!(listed,name)
    end
    require(issorted(listed) && length(unique(uppercase.(listed)))==length(listed) && issubset(names,Set(listed)),
        "T01 incomplete or duplicate ordered final source manifest")
    env=json(file_ref(p["environment_manifest"],regular))
    require(sha(Base.active_project())==env["project_sha256"] &&
        sha(joinpath(ROOT,"Manifest-v1.11.toml"))==env["manifest_sha256"] &&
        VERSION==v"1.11.5" && sha(joinpath(Sys.BINDIR,Base.julia_exename()))==p["julia_binary_sha256"]==SHA_JULIA &&
        p["solver_library_sha256"]==SHA_GUROBI, "T01 Julia environment or solver pin differs")
    require(sha(regular(case))==g["source_case_sha256"] && sha(regular(bridge))==g["cost_bridge_sha256"],
        "T01 prepared case or cost bridge differs")
    no_reparse(inputs)
    native = json(file_ref(p["native_readback_contract"],regular))
    for (name,h) in native["source_hashes"]
        name==basename(name) || error("Invalid native input filename")
        path=name==basename(bridge) ? bridge : joinpath(inputs,name)
        require(sha(regular(path))==h,"T01 input source changed: $name")
    end
    for key in ("original_native_map","export_manifest")
        file_ref(p[key],regular)
    end
    return nothing
end

function occupancy(g)
    attempt=g["attempt_directory"]
    id=g["attempt_id"]
    roots=unique(pathkey, (LEDGER_ROOTS...,g["production_root"]))
    for root in roots, folder in ("registrations","BPLUS_CORE_ATTEMPTS")
        # A registered record is bound in the gate; any existing claim/output consumes the key.
        path=joinpath(root,folder,id)
        if folder=="BPLUS_CORE_ATTEMPTS" || pathkey(root)!=pathkey(g["production_root"])
            require(!ispath(path) && !islink(path),"T01 prior attempt/claim collision")
        end
    end
    require(!ispath(attempt) && !islink(attempt),"T01 attempt already consumed")
end

function preflight(gate_path,case,inputs,bridge,monitor; claimed=false,remaining_ms=nothing)
    a=authority()
    checked=validate(regular(gate_path),a,timekey(clock_utc()),regular;remaining_ms)
    g=checked.gate
    require(pathkey(windows_path(monitor))==pathkey(g["monitor_directory"]),"T01 monitor argument differs")
    ledger=joinpath(g["production_root"],"BPLUS_CORE_ATTEMPTS")
    host=json(codeunits(windows_control("Host",g["production_root"],ledger)) |> collect)
    require(host["volume_id"]==g["production_volume_id"] && host["sid"]==
        checked.records["owner_custody_and_data_rights"]["writer_sid"] &&
        host["host_id"]==checked.records["host_license_slot"]["host_id"],
        "T01 current host, volume or authorized writer differs")
    no_reparse(ledger)
    no_reparse(LEGACY)
    if !claimed
        occupancy(g)
        require(!ispath(joinpath(LEGACY,"production_active")),"T01 existing account-wide slot is occupied")
    end
    registration=checked.records["existing_registration_and_prior_publications"]["registration_record"]
    expected_registration=joinpath(g["production_root"],"registrations",g["attempt_id"],"registration.json")
    require(pathkey(registration["locator"])==pathkey(expected_registration),
        "T01 existing registration locator is outside the authorized ledger namespace")
    registered=json(file_ref(registration,regular))
    require(registered["status"]=="READY_VERIFIED_REGISTERED" && registered["authority"]=="S-GOV" &&
        all(k->same(registered[k],g[k]),("candidate_id","attempt_id","route","scope","resource_account")) &&
        registered["no_repeat_sha256"]==g["evidence"]["no_repeat_exception"]["sha256"] &&
        registered["resource_grant_sha256"]==g["evidence"]["resource_grant"]["sha256"],
        "T01 actual existing registration has the wrong grant, case or exception")
    approved_source(g,case,inputs,bridge)
    # Check the immutable prior #001 against its actual existing position; its L is untouched.
    require(sha(regular(joinpath(LEGACY,"registrations",POSITION,"registration.json")))==g["historical_001_registration_sha256"] &&
        sha(regular(joinpath(LEGACY,"BPLUS_CORE_ATTEMPTS",POSITION,"termination.json")))==g["historical_001_terminal_sha256"],
        "T01 #001 No-Repeat binding differs")
    return checked
end

function durable_flush(io)
    flush(io)
    if Sys.iswindows() && io isa Base.Filesystem.File
        require(ccall((:FlushFileBuffers,"kernel32"),stdcall,Int32,(Base.Libc.WindowsRawSocket,),Base.fd(io))!=0,
            "T01 durable file flush failed")
    elseif Sys.iswindows()
        require(ccall(:_commit,Cint,(Cint,),Base.fd(io))==0,"T01 durable stream flush failed")
    else
        require(ccall(:fsync,Cint,(Cint,),Base.fd(io))==0,"T01 durable file flush failed")
    end
end

function atomic_record(path, payload)
    pending = path*".pending"
    require(!ispath(path) && !ispath(pending),"T01 terminal/claim already exists")
    flags=Base.JL_O_WRONLY | Base.JL_O_CREAT | Base.JL_O_EXCL
    io=Base.Filesystem.open(pending,flags,0o600)
    try
        write(io,JSON.json(payload))
        durable_flush(io)
    finally
        close(io)
    end
    return promote(pending,path;flushed=true)
end

function promote(pending,path;flushed=false)
    if isdir(pending)
        for (dir,_,files) in walkdir(pending;follow_symlinks=false), n in files
            open(joinpath(dir,n),"r+") do io
                durable_flush(io)
            end
        end
    elseif isfile(pending) && !flushed
        open(durable_flush,pending,"r+")
    end
    require(ispath(pending) && !ispath(path),"T01 atomic destination exists or pending is absent")
    if Sys.iswindows()
        from=transcode(UInt16,pending*"\0")
        to=transcode(UInt16,path*"\0")
        require(ccall((:MoveFileExW,"kernel32"),stdcall,Int32,
            (Ptr{UInt16},Ptr{UInt16},UInt32),from,to,UInt32(8))!=0,
            "T01 atomic write-through rename failed")
    else
        mv(pending,path;force=false)
    end
    return path
end

function claim(verifier,lock,attempt,receipt)
    before=verifier(false)
    mkdir(lock)   # Atomic existing account-wide lock, never overwritten.
    consumed=false
    try
        after=verifier(true)
        require(before.gate_sha==after.gate_sha,"T01 authorization changed under existing lock")
        mkdir(attempt)  # EEXIST also rejects a concurrent/ambiguous attempt.
        consumed=true
        value=receipt(after)
        atomic_record(joinpath(attempt,"t01_single_claim.json"),value)
        atomic_record(joinpath(lock,"t01_owner.json"),value)
        return after
    finally
        consumed || rm(lock)
    end
end

function terminal(directory, optimizer_state, raw, primals; persist=atomic_record)
    failures=Dict{String,String}()
    function capture(name, get_payload)
        try
            return get_payload()
        catch e
            failures[name]=sprint(showerror,e)
            return nothing
        end
    end
    raw_receipt=capture("raw_native",raw)
    primal_receipt=capture("original_primal",primals)
    inventory=sort!([(file=relpath(joinpath(dir,n),directory),bytes=filesize(joinpath(dir,n)),
        sha256=sha(joinpath(dir,n))) for (dir,_,files) in walkdir(directory;follow_symlinks=false)
        for n in files if dir!=joinpath(directory,"monitor")];by=x->x.file)
    return persist(joinpath(directory,"t01_integrated_terminal.json"),(;optimizer_state, raw_receipt,
        primal_receipt,failures,inventory,original_dual="BLOCKED",new_original_L=nothing,
        evidence_status=isempty(failures) ? "PENDING_INDEPENDENT_K03" : "PARTIAL_EVIDENCE_PRESERVED"))
end

end
