using Dates, JSON, SHA
import FlexPlan as FP

const PARENT_CASE_SHA = "c03dfc3cd78d68e0aeb8fb6875a3875e71db5d2c2efd8d680ba1904f95a79cfe"
const PARENT_PROFILE_SHA = "13a242fc5f3e2f8f651d6d0dec2ec8d5cb8fb41e8c543b2daf03beb7879c26c2"
const REVIEW_PIN = "08246d200da195f04e0bf07805f7296d54fbf426"
const WEEK_FIRST = DateTime(2013, 2, 18)
const DAY_FIRST = DateTime(2013, 2, 23)
const TEMPORAL_MAPS = ("snapshot_ids", "snapshot_weights", "snapshot_elapsed_hours", "nw")
const UNIT_TEMPORAL_FIELDS = ("delta_t_h", "dispatch_weight", "event_weight",
    "scenario_probability", "representative_repetitions", "event_repetitions",
    "pypsa_objective_weight_diagnostic")

function read_registered_kw08_parent(parent_path)
    parent_bytes = read(parent_path)
    bytes2hex(sha256(parent_bytes)) == PARENT_CASE_SHA ||
        error("Canonical KW08 parent SHA-256 mismatch")
    # The byte pin binds the full parent profile. Its projected digest was
    # independently recomputed in the D24 preparation review.
    data = JSON.parse(String(parent_bytes); dicttype=Dict{String,Any})
    data["multinetwork"] === true && data["baseMVA"] == 100 ||
        error("Expected the canonical 100 MVA multinetwork case")
    temporal = data["paper_a_temporal"]
    week_keys = string.(1:168)
    length(temporal) == 168 && all(key -> Set(keys(data[key])) == Set(week_keys), TEMPORAL_MAPS) ||
        error("KW08 temporal axes are inconsistent")
    for (i, key) in enumerate(week_keys)
        stamp = Dates.format(WEEK_FIRST + Hour(i-1), dateformat"yyyy-mm-dd HH:MM:SS")
        row = temporal[i]
        network = data["nw"][key]
        data["snapshot_ids"][key] == row["snapshot_id"] == network["snapshot_id"] == stamp &&
            row == network["paper_a_temporal"] &&
            all(field -> row[field] == 1, UNIT_TEMPORAL_FIELDS) &&
            data["snapshot_weights"][key] == data["snapshot_elapsed_hours"][key] ==
                network["time_elapsed"] == network["operation_weight"] ==
                network["pypsa_snapshot_weight_objective"] == 1 &&
            network["baseMVA"] == data["baseMVA"] ||
            error("KW08 chronology, base or temporal weights differ at row $key")
    end

    return data
end

function prepare_registered_d24(parent_path)
    data = read_registered_kw08_parent(parent_path)
    temporal = data["paper_a_temporal"]
    first_row = findfirst(==(DAY_FIRST), [WEEK_FIRST + Hour(i-1) for i in 1:168])
    parent_rows = first_row:(first_row + 23)
    for key in TEMPORAL_MAPS
        parent_map = data[key]
        data[key] = Dict(string(i) => parent_map[string(row)] for (i, row) in enumerate(parent_rows))
    end
    data["paper_a_temporal"] = temporal[parent_rows]
    week = FP._paper_a_full37(data)["technical_week"]
    source_first = week["source_first"] + first(parent_rows) - 1
    source_last = week["source_first"] + last(parent_rows) - 1
    metadata = Dict(
        "schema" => "paper_a_registered_d24_chronology_v1",
        "status" => "PREPARED_CHRONOLOGY_ONLY_PRODUCTION_UNQUALIFIED",
        "review_commit" => REVIEW_PIN,
        "parent_case_sha256" => PARENT_CASE_SHA,
        "parent_profile_sha256" => PARENT_PROFILE_SHA,
        "calendar_day" => string(Date(DAY_FIRST)),
        "parent_network_rows" => collect(parent_rows),
        "source_first" => source_first,
        "source_last" => source_last,
        "hours" => length(parent_rows),
        "annual_operation_factor" => 8760 / length(parent_rows),
        "annual_investment_factor" => 1,
        "registered_wind_pv_quota_pct" => 70,
    )
    # Retain the historical Full37 declarations unchanged. A future registered
    # admission path must explicitly verify this new marker and its bindings.
    data["paper_a_registered_d24"] = metadata
    return data, metadata
end

function main(args)
    1 <= length(args) <= 2 ||
        error("Usage: prepare_registered_d24.jl PARENT_CASE [NEW_E_OUTPUT_DIRECTORY]")
    data, metadata = prepare_registered_d24(args[1])
    case_bytes = JSON.json(data)
    receipt = merge(metadata, Dict(
        "case_sha256" => bytes2hex(sha256(case_bytes)),
        "profile_sha256" => FP.paper_a_profile_identity(data),
        "case_bytes" => ncodeunits(case_bytes),
        "first_snapshot" => data["snapshot_ids"]["1"],
        "last_snapshot" => data["snapshot_ids"]["24"],
        "writer_sha256" => open(io -> bytes2hex(sha256(io)), @__FILE__),
    ))
    if length(args) == 2
        output = abspath(args[2])
        parent = realpath(dirname(output))
        if !Sys.iswindows() || !startswith(uppercase(replace(parent, '\\' => '/')), "E:/")
            error("The resolved output parent must be on E:")
        end
        path = joinpath(parent, basename(output))
        diskstat(parent).available >= ncodeunits(case_bytes) + 65536 ||
            error("Insufficient free space on E:")
        mkdir(path) # Exclusive creation also verifies writability before the large write.
        write(joinpath(path, "case.json"), case_bytes)
        write(joinpath(path, "receipt.json"), JSON.json(receipt))
    end
    println(JSON.json(receipt))
end

if abspath(PROGRAM_FILE) == @__FILE__
    main(ARGS)
end
