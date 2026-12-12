module RegisteredD24Renewables

using CSV, Dates, SHA

const SCHEMA = "paper_a_registered_d24_renewables_v1"
const CHRONOLOGY_SCHEMA = "paper_a_registered_d24_chronology_v1"
const SOURCE_ROWS = 1273:1296
const FIRST_HOUR = DateTime(2013, 2, 23)
const CARRIERS = ("onwind", "solar")
const INPUT_HASHES = (
    generators = "20441d5bd67103b90838e728affa0da332e5112dcce532c8119eb5e50116abb8",
    profiles = "45336cff93e75ffc9a1a5aae2bc3e8ad8f7054b2f8bcb267d25607c73cc45f46",
    snapshots = "1dbf7e7d9522f6e43223b21a9e3a4a9a1c9314ef4866897a632c26512d95ddd4",
    bridge = "ec344ecd4c191595b054f5d66474b82f8079069ee6fa2ef0c7e1223de436d8e5",
)

function source_bytes(path, expected)
    bytes = read(path)
    bytes2hex(sha256(bytes)) == expected || error("D24 source SHA-256 mismatch: $path")
    return bytes
end

function load_inputs(native_csv_dir, cost_bridge, chronology)
    get(chronology, "schema", nothing) == CHRONOLOGY_SCHEMA &&
        get(chronology, "source_first", nothing) == first(SOURCE_ROWS) &&
        get(chronology, "source_last", nothing) == last(SOURCE_ROWS) &&
        get(chronology, "hours", nothing) == length(SOURCE_ROWS) &&
        get(chronology, "calendar_day", nothing) == string(Date(FIRST_HOUR)) &&
        get(chronology, "registered_wind_pv_quota_pct", nothing) == 70 ||
        error("Incremental renewables require the registered D24 chronology and quota")

    return load_registered_inputs(native_csv_dir, cost_bridge, SOURCE_ROWS, FIRST_HOUR)
end

function load_wk08_inputs(native_csv_dir, cost_bridge, week)
    get(week, "source_first", nothing) == 1153 && get(week, "source_last", nothing) == 1320 &&
        get(week, "iso_week", nothing) == 8 && get(week, "hours", nothing) == 168 &&
        get(week, "operation_factor", nothing) == 8760 / 168 || error("Unregistered WK08 renewable input")
    return load_registered_inputs(native_csv_dir, cost_bridge, 1153:1320, DateTime(2013, 2, 18))
end

function load_registered_inputs(native_csv_dir, cost_bridge, source_rows, first_hour)
    native_path = joinpath(native_csv_dir, "generators.csv")
    profile_path = joinpath(native_csv_dir, "generators-p_max_pu.csv")
    snapshot_path = joinpath(native_csv_dir, "snapshots.csv")
    native = CSV.File(source_bytes(native_path, INPUT_HASHES.generators); strict=true)
    timeline = CSV.File(source_bytes(snapshot_path, INPUT_HASHES.snapshots); strict=true)
    bridge = CSV.File(source_bytes(cost_bridge, INPUT_HASHES.bridge); strict=true)
    assets = filter(row -> row.carrier in CARRIERS, collect(native))
    ids = Set(String(row.name) for row in assets)
    length(assets) == length(ids) == 74 || error("D24 incremental project roster differs")
    profiles_table = CSV.File(source_bytes(profile_path, INPUT_HASHES.profiles); strict=true,
        select=(i, name) -> i == 1 || String(name) in ids)
    profile_columns = propertynames(profiles_table)
    Set(String.(profile_columns[2:end])) == ids || error("D24 availability roster differs")
    native_keys = getproperty(timeline, first(propertynames(timeline)))[source_rows]
    profile_keys = getproperty(profiles_table, first(profile_columns))[source_rows]
    native_keys == profile_keys == collect((first(source_rows)-1):(last(source_rows)-1)) ||
        error("D24 native availability keys differ from the registered timeline")
    stamps = [replace(string(timeline.snapshot[i]), 'T' => ' ') for i in source_rows]
    stamps == [Dates.format(first_hour + Hour(h), dateformat"yyyy-mm-dd HH:MM:SS") for h in 0:(length(source_rows) - 1)] ||
        error("D24 availability timestamps differ from the registered day")
    profiles = Dict(String(col) => Float64.(getproperty(profiles_table, col)[source_rows])
        for col in profile_columns[2:end])

    tariff_rows = [row for row in bridge if row.technology in CARRIERS]
    tar = Dict(String(row.technology) => row for row in tariff_rows)
    length(tariff_rows) == length(tar) == length(CARRIERS) || error("Expected one tariff per D24 carrier")
    for price in values(tar)
        price.cost_year == 2040 && price.currency_base == "EUR2025" && price.capacity_basis == "MW" &&
            isfinite(price.cost_inv_per_mw) && price.cost_inv_per_mw >= 0 &&
            isfinite(price.marginal_cost_EUR_per_MWh) && price.marginal_cost_EUR_per_MWh >= 0 ||
            error("Invalid D24 tariff or price basis for $(price.technology)")
    end

    projects = map(assets) do asset
        name, bus, carrier = String(asset.name), String(asset.bus), String(asset.carrier)
        name == "$bus $carrier" && !isempty(bus) || error("Invalid D24 asset identity: $name")
        existing_MW, limit_MW = Float64(asset.p_nom), Float64(asset.p_nom_max)
        asset.p_nom_extendable === true && 0 <= existing_MW <= limit_MW < Inf ||
            error("Invalid D24 expansion bound for $name")
        availability = profiles[name]
        all(p -> 0 <= p <= nextfloat(1.0), availability) || error("Invalid D24 availability for $name")
        # Preserve the existing weekly runner's single-ULP normalization at 1.
        availability = min.(availability, 1.0)
        price = tar[carrier]
        return (;name, bus, carrier, existing_MW, limit_MW,
            added_maximum_MW=limit_MW-existing_MW, availability,
            capex_EUR2025_per_MW_year=Float64(price.cost_inv_per_mw),
            marginal_EUR2025_per_MWh=Float64(price.marginal_cost_EUR_per_MWh))
    end
    length(Set((p.bus, p.carrier) for p in projects)) == 74 &&
        all(carrier -> count(p -> p.carrier == carrier, projects) == 37, CARRIERS) ||
        error("D24 projects must cover 37 unique buses per carrier")
    source_hashes = Dict(basename(native_path) => INPUT_HASHES.generators,
        basename(profile_path) => INPUT_HASHES.profiles,
        basename(snapshot_path) => INPUT_HASHES.snapshots,
        basename(cost_bridge) => INPUT_HASHES.bridge)
    length(source_hashes) == 4 || error("Ambiguous D24 source basenames")
    return (;schema=SCHEMA, tar, profiles, assets, stamps, projects, source_hashes)
end

end
