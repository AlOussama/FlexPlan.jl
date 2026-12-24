using CSV, DataFrames, JSON, TOML, Test
repo, revision = ARGS
module Producer
    using CSV, DataFrames, JSON, TOML
end
for name in ("pypsa_import.jl", "block_gscr_converter.jl", "paper_a_ap1.jl", "paper_a_qualification.jl")
    path = "src/" * name
    code = (revision == "WORKTREE" && name == "block_gscr_converter.jl") ? read(joinpath(repo,path), String) : read(Cmd(["git", "-C", repo, "show", (revision == "WORKTREE" ? "becec6d63c0fbf2b8a160c41f87631f5270046b9" : revision) * ":" * path]), String)
    Base.include_string(Producer, code, joinpath(repo, path))
end
const C = Producer
const D = Dict{String,Any}
ids = Dict("A"=>1, "B"=>2, "C"=>3)
buses = Dict{String,D}(b => D("control"=> b == "B" ? "PQ" : "Slack",
    "kind"=>"ac", "g_min"=>missing, "v_nom_kv"=>200.0) for b in keys(ids))
branches = [
    D("name"=>"ab", "bus0"=>"A", "bus1"=>"B", "status"=>1, "r_pu"=>0.01,
      "x_pu"=>0.1, "b_pu"=>0.0, "rate_a"=>100.0, "source_component"=>"lines"),
    D("name"=>"bc", "bus0"=>"B", "bus1"=>"C", "status"=>0, "r_pu"=>0.01,
      "x_pu"=>0.1, "b_pu"=>0.0, "rate_a"=>100.0, "source_component"=>"lines"),
]
static = Dict("links"=>DataFrame(name=["hvdc"], bus0=["B"], bus1=["C"],
    carrier=["DC"], p_nom=[20.0], p_min_pu=[-0.25], p_max_pu=[0.8], efficiency=[0.9]))
profiles = Dict("links-p_set"=>DataFrame(hvdc=[-5.0]))
function snapshot(policy)
    flags = D()
    if policy
        flags["ap1_expansion_peaks"] = Dict("A"=>0.0, "B"=>0.0, "C"=>0.0)
        flags["ap1_study_reference_buses"] = C._ap1_study_reference_buses(ids, buses, branches)
    end
    index = C._build_system_ids(static, ids, branches, buses, D(); expansion_policy=policy)
    return C._build_pm_snapshot(static, profiles, 1, buses, index, branches,
        Dict{String,D}(), flags, D[], "synthetic1", 1.0, 1.0, "raise", "hard_fail",
        D(), D(), D(), D("paper_a_ap1"=>D("enabled"=>true)), D(), 100.0)
end
@testset "Exact committed Producer reference and lossless snapshot witness" begin
    case = snapshot(true)
    references(c) = sort([b["name"] for b in values(c["bus"]) if b["bus_type"] == 3])
    @test references(case) == ["A", "C"]
    @test references(snapshot(false)) == (revision == "WORKTREE" ? ["A","C"] : ["A"])
    @test all(b->b["vmin"] == 0.95 && b["vmax"] == 1.05, values(case["bus"]))
    dc = only(values(case["dcline"]))
    @test dc["pminf"] == -5.0 && dc["pmaxf"] == 16.0
    @test dc["pmint"] == -16.0 && dc["pmaxt"] == 5.0
    @test dc["loss0"] == dc["loss1"] == 0.0
    @test dc["pf"] == -dc["pt"] == -5.0
end
println("TESTED_GIT_COMMIT=", revision)

