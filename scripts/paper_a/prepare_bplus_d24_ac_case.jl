# Controlled, solver-free derivation from the already reviewed original P/Q case.
import JSON
using SHA: sha256

const D24_PQ_PARENT_SHA = "89d9cab1a8005ba411edfa76ddd5149357caa9dc6ebe63d75001cd92f779c5d3"
const WK08_QBOX_PARENT_SHA = "66885c9b5d27b21ac1000cf16e8da5d886b7ab50085783957907cebef8a41d3b"
const QBOX_FIELD_SCOPE = Dict(
    "load"=>("qd",),
    "gen"=>("q_block_min","q_block_max"),
    "storage"=>("qmin","qmax","q_block_min","q_block_max"),
    "dcline"=>("qminf","qmaxf","qmint","qmaxt"),
)

function prepare_bplus_d24_ac_case(d24_path,week_path,output)
    d24_bytes=read(d24_path)
    week_bytes=read(week_path)
    bytes2hex(sha256(d24_bytes))==D24_PQ_PARENT_SHA || error("D24 raw case differs")
    bytes2hex(sha256(week_bytes))==WK08_QBOX_PARENT_SHA || error("qualified WK08 QBOX case differs")
    d24=JSON.parse(String(d24_bytes))
    week=JSON.parse(String(week_bytes))
    d24["baseMVA"]==week["baseMVA"]==100 || error("original baseMVA differs")
    week["paper_a_ac_terminal_policy"]=="online_q_box" || error("archived reactive policy differs")
    d24["paper_a_ac_terminal_policy"]=week["paper_a_ac_terminal_policy"]

    changes=Dict{String,Int}()
    matched=String[]
    for (d,w) in zip(1:24,121:144)
        day=d24["nw"][string(d)]
        reference=week["nw"][string(w)]
        day["snapshot_id"]==reference["snapshot_id"] || error("original snapshot mismatch at $d/$w")
        Set(keys(day))==Set(keys(reference)) || error("snapshot key roster differs at $d/$w")
        push!(matched,day["snapshot_id"])
        for (table,fields) in QBOX_FIELD_SCOPE
            Set(keys(day[table]))==Set(keys(reference[table])) ||
                error("original $table roster differs at $d/$w")
            for (id,asset) in day[table]
                src=reference[table][id]
                Set(keys(asset))==Set(keys(src)) || error("field roster differs for $table/$id")
                for field in fields
                    haskey(src,field) || continue
                    src[field] isa Real && isfinite(src[field]) || error("invalid archived Q coefficient")
                    if asset[field]!=src[field]
                        key=table*"."*field
                        changes[key]=get(changes,key,0)+1
                        asset[field]=src[field]
                    end
                end
            end
        end
        for key in keys(day)
            key in ("paper_a_temporal","paper_a_extension") && continue
            day[key]==reference[key] || error("non-Q snapshot delta at $d/$key")
        end
    end
    length(unique(matched))==24 || error("incomplete unique D24 chronology")
    parent=realpath(dirname(abspath(output)))
    Sys.iswindows() && startswith(uppercase(replace(parent,'\\'=>'/')),"E:/") ||
        error("controlled P/Q case storage must be on E:")
    diskstat(parent).available >= 8 * 2^30 || error("insufficient remaining E: space")
    out=mkdir(joinpath(parent,basename(output)))
    case_path=joinpath(out,"case.json")
    open(io->JSON.print(io,d24),case_path,"w")
    receipt=Dict("source_day_sha256"=>D24_PQ_PARENT_SHA,"source_week_qbox_sha256"=>WK08_QBOX_PARENT_SHA,
        "case_sha256"=>bytes2hex(open(sha256,case_path)),"matched_hours"=>length(matched),
        "first_snapshot_id"=>first(matched),"last_snapshot_id"=>last(matched),
        "changed_q_field_count"=>changes,"branch_fields_changed"=>false,
        "preserved_day_chronology_and_weights"=>true,"optimizer_calls"=>0)
    open(io->JSON.print(io,receipt),joinpath(out,"receipt.json"),"w")
    return receipt
end

if abspath(PROGRAM_FILE)==@__FILE__
    length(ARGS)==3 || error("Usage: prepare_bplus_d24_ac_case.jl AUTHENTICATED_D24 AUTHENTICATED_WK08_QBOX E_OUTPUT")
    prepare_bplus_d24_ac_case(ARGS...)
end
