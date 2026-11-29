module RegisteredD24Comparisons

using CSV, JSON, SHA

"""Compute the raw matched difference, preserving evidence quality and negative endpoints."""
function difference(a, b)
    a.identity==b.identity || error("Comparison requires matched inputs, costs, chronology and decision domain")
    if any(isnothing,(a.lower,a.upper,b.lower,b.upper))
        return (;status="MISSING_QUALIFIED_ENDPOINT",raw_lower=nothing,raw_upper=nothing)
    end
    all(isfinite,(a.lower,a.upper,b.lower,b.upper)) &&
        a.lower<=a.upper && b.lower<=b.upper || error("Invalid comparison endpoints")
    raw_lower,raw_upper = a.lower-b.upper,a.upper-b.lower
    exact = a.exact && b.exact
    status = if raw_upper<0
        "NEGATIVE_UPPER_CONFLICT"
    elseif raw_lower<=0
        "CROSSES_OR_TOUCHES_ZERO"
    else
        "POSITIVE_INTERVAL"
    end
    return (;status,raw_lower,raw_upper,exact_or_numerical=exact ? "EXACT" : "NUMERICAL")
end

const S2_PAIRS = (("LOCAL-BASE","D24-I-LOCAL-A1","D24-I-BASE"),
    ("G0-LOCAL","D24-I-G0-A1","D24-I-LOCAL-A1"),
    ("G1-G0","D24-I-G1-A1","D24-I-G0-A1"),("G2-G0","D24-I-G2-A1","D24-I-G0-A1"))

"""Export the four registered S2 comparisons from an independently pinned endpoint ledger."""
function export_comparisons(ledger_path, digest, output)
    raw = read(ledger_path)
    bytes2hex(sha256(raw))==digest || error("Endpoint ledger digest differs")
    ledger = JSON.parse(String(raw))
    endpoint(id) = get(ledger["endpoints"],id,nothing)
    bound(d) = (;identity=d["matched_identity"],lower=d["lower"],upper=d["upper"],exact=d["exact"]===true)
    rows = map(S2_PAIRS) do (label,left,right)
        a,b = endpoint(left),endpoint(right)
        band = isnothing(a) || isnothing(b) ?
            (;status="MISSING_QUALIFIED_ENDPOINT",raw_lower=nothing,raw_upper=nothing) :
            difference(bound(a),bound(b))
        return (;comparison_id=label,run_A=isnothing(a) ? missing : a["run_id"],
            run_B=isnothing(b) ? missing : b["run_id"],
            base_run_id=haskey(ledger["endpoints"],"D24-I-BASE") ?
                ledger["endpoints"]["D24-I-BASE"]["run_id"] : missing,
            factor="SYSTEM_STRENGTH_METHOD",target_match_status=isnothing(a) || isnothing(b) ? "MISSING" : "MATCHED",
            point_delta=missing,raw_lower=something(band.raw_lower,missing),raw_upper=something(band.raw_upper,missing),
            display_lower=missing,display_upper=missing,endpoint_status=band.status,
            normalization_denominator=missing,normalized_lower=missing,normalized_upper=missing,
            clipping_rule="NONE",reason=hasproperty(band,:exact_or_numerical) ? band.exact_or_numerical : band.status)
    end
    parent = realpath(dirname(abspath(output)))
    Sys.iswindows() && startswith(uppercase(replace(parent,'\\'=>'/')),"E:/") ||
        error("Comparison source export requires E: output")
    ispath(output) && error("Comparison output already exists")
    CSV.write(output,collect(rows))
end

end

if abspath(PROGRAM_FILE)==@__FILE__
    length(ARGS)==3 || error("Usage: RegisteredD24Comparisons.jl ENDPOINT_LEDGER LEDGER_SHA OUTPUT_CSV")
    RegisteredD24Comparisons.export_comparisons(ARGS...)
end
