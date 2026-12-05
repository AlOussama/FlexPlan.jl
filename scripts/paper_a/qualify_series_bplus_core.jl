# Solver-free native qualification of one B+ D24 A2 core candidate.
include("qualify_series_s2.jl")

const BPLUS_CASE_SHA = "89d9cab1a8005ba411edfa76ddd5149357caa9dc6ebe63d75001cd92f779c5d3"
const BPLUS_BASE_OPERATIONAL = Dict(
    "C" => "faa05f695a180bc8cdf4a97b7df73f4078877a3f75c6f93f1e8140d9a7d68356",
    "I" => "2d670eb14b06dbd070ab1dcdff24b65277b69851707bffdd90fd9484817de169",
)
const BPLUS_BASE_COLUMNS = 44851

function verify_bplus_threshold(built)
    pm = built.pm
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
                    column_id(v)<=BPLUS_BASE_COLUMNS && JuMP.add_to_expression!(actual,c,v)
                end
                JuMP.isequal_canonical(actual,-2*x.p_fl[i]) ||
                    error("M0 original-coordinate threshold mismatch at $nw/$i")
                total += 1
            end
            continue
        end
        blocks = built.target == "LOCAL" ? cert.blocks : [cert]
        for (focal,block) in enumerate(blocks)
            actual_diagonal = if built.integer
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

function qualify_bplus_core(config, domain, target, out)
    domain in ("C","I") || error("expected decision domain C or I")
    target in ("LOCAL","G0","M0-ALL") || error("expected LOCAL, G0 or M0-ALL")
    out = realpath(out)
    startswith(uppercase(replace(out,'\\'=>'/')),"E:/") || error("evidence belongs on E:")
    diskstat(out).available >= 8 * 2^30 || error("insufficient E: headroom")
    preflight_path = joinpath(out,"preflight.json")
    ispath(preflight_path) && error("qualification directory is already in use")
    report = Dict{String,Any}("build_start_ns"=>time_ns(),"optimizer_calls"=>0,
        "status"=>"BUILD_STARTED","operator"=>"SERIES_V1","policy"=>"SERIES_PSD",
        "alpha"=>2,"domain"=>domain,"target"=>target,"source_case_sha256"=>BPLUS_CASE_SHA)
    native_json(preflight_path,report)
    try
        built = build_prepared_d24(config["case"],BPLUS_CASE_SHA,config["native_csv_dir"],
            config["cost_bridge"],target,2,domain=="I";series=true,bplus_core=true)
        canonical = operational_signature(built,BPLUS_BASE_COLUMNS)
        canonical.count==58827 && canonical.sha256==BPLUS_BASE_OPERATIONAL[domain] ||
            error("operational constraints, original domains or objective differ from BASE")
        report["operational_identity"] = canonical
        report["anchor"] = verify_policy_rows(built,nothing,nothing)
        report["threshold_checks"] = verify_bplus_threshold(built)
        report["build_check_wall_s"] = (time_ns()-report["build_start_ns"])/1e9
        probe = probe_d24_native!(built,joinpath(out,"native");case_sha256=BPLUS_CASE_SHA)
        report["native_receipt_sha256"] = native_sha(joinpath(out,"native","native_probe_receipt.json"))
        report["status"] = probe.receipt["status"]
    catch e
        report["status"] = "FAILED_PRESERVED"
        report["error"] = sprint(showerror,e)
        rethrow()
    finally
        report["wall_s"] = (time_ns()-report["build_start_ns"])/1e9
        native_json(joinpath(out,"qualification.json"),report)
    end
    return report
end

if abspath(PROGRAM_FILE)==@__FILE__
    length(ARGS)==4 || error("Usage: qualify_series_bplus_core.jl FROZEN_S2_INPUT_CONFIG C|I TARGET E_OUTPUT")
    qualify_bplus_core(JSON.parsefile(ARGS[1]),ARGS[2],ARGS[3],ARGS[4])
end
