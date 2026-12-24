module PaperAPQCapability

import JSON
import SHA

const REGISTRY_SHA256 = "bed0f5f4101bae7d37a0c407066628802b33197240ebbfb5356a77aef698a47b"
const SOURCE_ID = "RECHT_ALAYA_JAHN_CAO_LENS_2026"
const SIDECAR_SCHEMA = "paper_a_pq_capability_v1"
const SHAPE_FIELD = "inequalities_aP_aQ_le_rhsPerPmaxN"

function read_registry(path)
    bytes = read(path)
    bytes2hex(SHA.sha256(bytes)) == REGISTRY_SHA256 || throw(ArgumentError("P/Q registry SHA-256 mismatch"))
    return JSON.parse(String(bytes))["polygon_library"]
end

function class_for(carrier, electrical_class, mode, activity_basis)
    if carrier in ("CCGT", "OCGT", "coal", "hard coal", "lignite", "nuclear", "oil", "biomass",
                   "geothermal", "ror", "hydro", "PHS") && electrical_class == "synchronous" && mode == "generating"
        carrier != "hydro" || activity_basis == "device_online" || throw(ArgumentError("Reservoir hydro has no block activity"))
        return "D_SYNC_POLY"
    elseif carrier in ("offwind-ac", "offwind-dc") && electrical_class == "offshore_ibr" && mode == "generating"
        return "U_OFFSHORE_POLY"
    elseif carrier in ("onwind", "solar", "geothermal") && electrical_class == "other_ibr" && mode == "generating"
        return "TRI_PF095_POLY"
    elseif carrier in ("battery", "BESS-GFL", "BESS-GFM") && electrical_class == "bess" &&
            mode in ("charge", "discharge", "four_quadrant")
        return "RECT_BESS_VSC_POLY"
    elseif carrier == "VSC-HVDC" && electrical_class == "vsc_terminal" && mode == "signed_transfer" &&
            activity_basis == "device_online"
        return "RECT_BESS_VSC_POLY"
    end
    throw(ArgumentError("No approved generic P/Q polygon for carrier, electrical class and operating mode"))
end

function required_string(record, key)
    value = get(record, key, nothing)
    value isa AbstractString && !isempty(strip(value)) || throw(ArgumentError("Missing P/Q field $key"))
    return value
end

function number(record, key)
    value = get(record, key, nothing)
    value isa Real && !(value isa Bool) && isfinite(value) || throw(ArgumentError("Invalid P/Q number $key"))
    converted=Float64(value)
    isfinite(converted) || throw(ArgumentError("Out-of-range P/Q number $key"))
    return converted
end

valid_hash(value) = value isa AbstractString && occursin(r"^[0-9a-f]{64}$", value)
signed_mode(mode) = mode in ("four_quadrant", "signed_transfer")

function validate_record(record, library; decorated=true)
    for key in ("asset_id", "bus_id", "terminal_id", "rating_source_id", "controller_id")
        required_string(record, key)
    end
    valid_hash(get(record, "asset_sha256", nothing)) || throw(ArgumentError("Missing asset SHA-256"))
    valid_hash(get(record, "rating_sha256", nothing)) || throw(ArgumentError("Missing rating SHA-256"))
    for key in ("profile_sha256", "soc_sha256")
        !haskey(record, key) || valid_hash(record[key]) || throw(ArgumentError("Invalid P/Q $key"))
    end
    get(record, "terminal_side", nothing) == "AC" || throw(ArgumentError("P/Q requires a named AC terminal"))
    get(record, "rating_basis", nothing) == "explicit_assumed_model" || throw(ArgumentError("Only generic assumed model ratings are qualified"))
    get(record, "physical_ac_status", nothing) == "NOT_QUALIFIED" || throw(ArgumentError("Physical AC capability is unavailable"))
    activity = required_string(record, "activity_basis")
    activity in ("online_block_count", "device_online") || throw(ArgumentError("Unsupported P/Q activity basis"))
    get(record, "status", nothing) in ("online", "offline", "dispatchable") || throw(ArgumentError("Invalid device status"))
    mode = required_string(record, "mode")
    carrier = required_string(record, "carrier")
    electrical = required_string(record, "electrical_class")
    class = class_for(carrier, electrical, mode, activity)
    pmax = number(record, "Pmax_block_MW")
    srated = number(record, "Srated_block_MVA")
    pmax > 0 && srated > 0 && number(record, "terminal_V_base_kV") > 0 || throw(ArgumentError("Positive rating and terminal base required"))
    if electrical == "bess"
        activity == "online_block_count" && pmax == srated == 25 ||
            throw(ArgumentError("Paper A BESS requires explicit 25 MW and 25 MVA per block"))
        haskey(record, "soc_sha256") || throw(ArgumentError("BESS requires a declared SOC evidence identity"))
    end
    lo, hi = number(record, "Pmin_mode_MW"), number(record, "Pmax_mode_MW")
    -pmax <= lo <= hi <= pmax || throw(ArgumentError("Mode P envelope exceeds block P rating"))
    if mode == "charge"
        hi <= 0 || throw(ArgumentError("Charge P must be nonpositive"))
    elseif !signed_mode(mode)
        lo >= 0 || throw(ArgumentError("Generating/discharging P must be nonnegative"))
    end
    get(record, "Qmin_Qmax_projection", nothing) === nothing ||
        throw(ArgumentError("A Q-only projection needs separate approximation evidence and is unsupported"))
    if decorated
        get(record, "capability_class_id", nothing) == class &&
            get(record, "q_linear_halfspaces", nothing) == library[class][SHAPE_FIELD] &&
            get(record, "source_id", nothing) == SOURCE_ID &&
            get(record, "source_file_version", nothing) == "arXiv:2604.01771v2" &&
            get(record, "source_table_eq", nothing) == "Table 2; Section 2.1, equations 12–13" &&
            get(record, "approximation_class", nothing) == "published_generic_polytope" ||
            throw(ArgumentError("P/Q coefficients or source do not match the registered shape"))
    end
    return class
end

function validate_bundle(bundle, library; decorated=true)
    get(bundle, "schema", nothing) == SIDECAR_SCHEMA &&
        get(bundle, "registry_sha256", nothing) == REGISTRY_SHA256 &&
        beginswith_fixture(get(bundle, "fixture_id", nothing)) || throw(ArgumentError("Unqualified P/Q bundle"))
    records = get(bundle, "records", nothing)
    records isa AbstractVector && !isempty(records) || throw(ArgumentError("Empty P/Q bundle"))
    terminals = Set{Tuple{String,String}}()
    first_record = Dict{String,Any}()
    for record in records
        validate_record(record, library; decorated)
        key = (record["asset_id"], record["terminal_id"])
        key in terminals && throw(ArgumentError("Duplicate or simultaneous modes at one terminal"))
        push!(terminals, key)
        # Cross-terminal operation for an ordinary device would count its rating twice.
        if haskey(first_record, key[1])
            previous = first_record[key[1]]
            previous["electrical_class"] == record["electrical_class"] == "vsc_terminal" &&
                previous["bus_id"] != record["bus_id"] && previous["rating_source_id"] != record["rating_source_id"] &&
                count(t -> t[1] == key[1], terminals) == 2 ||
                throw(ArgumentError("A VSC needs two distinct AC bus, terminal and rating identities"))
        else
            first_record[key[1]] = record
        end
    end
    return records
end

beginswith_fixture(id) = id isa AbstractString && occursin(r"^synthetic:[A-Za-z0-9_.-]+$", id)

end
