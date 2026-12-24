include("t01_saved_evidence_delta.jl")

function g0_candidate_point(dir, coordinates, model)
    key(x)=(x.snapshot,String(x.container),String(x.coordinate))
    values=Dict(x.variable_index=>Float64(x.value) for x in CSV.File(joinpath(dir,"full_primal.csv")))
    aliases=Dict{Tuple{Int,String,String},Float64}()
    for row in CSV.File(joinpath(dir,"variable_coordinates.csv"))
        value=values[row.variable_index]
        get(aliases,key(row),value)==value || error("Conflicting saved coordinate aliases")
        aliases[key(row)]=value
    end
    original=Dict{Int,Float64}()
    for row in coordinates
        value=aliases[key(row)]
        get(original,row.variable_index,value)==value || error("Conflicting G0 coordinate aliases")
        original[row.variable_index]=value
    end
    return Dict(v=>original[JuMP.index(v).value] for v in JuMP.all_variables(model))
end

function replay_g0_primal_candidates(registration, archive, output)
    ispath(output) && error("Preserve existing G0 receiver evidence")
    native_sha(registration)==R1A_BASE_REGISTRATION || error("Wrong historical T02 registration")
    gate=JSON.parsefile(registration)
    built=build_prepared_d24(gate["prepared_case_path"],BPLUS_T02_CASE_SHA,gate["native_csv_dir"],
        gate["cost_bridge"],"G0",2,false;series=true,bplus_core=true,pf="DCP")
    built.profile=="b300a65ca2b8a4e61eb6672b40f0b3d6376ad62444a11166c322eccc1fb8a503" &&
        built.source_hashes==gate["source_hashes"] || error("Wrong original G0 profile")
    coordinates=RegisteredD24Evidence.original_coordinates(built)
    raw=JSON.parsefile(gate["prepared_case_path"])
    op=t->FP.PaperADiagnostics.series_incidence(raw,t)
    results=Dict{String,Any}()
    for (name,target,hash) in (
        ("002","LOCAL-A2-PSD-EXACT_PSD","25a3f6e9d543542d9140304f44009115a3193f79d840da31c6462fe6b5a248b0"),
        ("003","M0-ALL-A2-PSD","e2c6c84be879fcd8d288fe69204b3a334b0231496600386faf7e9c408bb46e64"),
        ("007","G1-A2-PSD","97acf1f697cdaea6a1688ae789419bf73a9dd47781616a898a7c0e1079c6f71a"),
    )
        dir=joinpath(archive,"P-Q70-D24-DCP-C-"*target)
        audit_manifest(dir,hash,("full_primal.csv","variable_coordinates.csv","position_spec.json"))
        spec=JSON.parsefile(joinpath(dir,"position_spec.json"))
        spec["source_case_sha256"]==BPLUS_T02_CASE_SHA && spec["source_hashes"]==built.source_hashes &&
            spec["build_alpha"]==2 && !spec["integer"] && spec["scenario"]=="nominal" ||
            error("Wrong saved donor identity")
        point=g0_candidate_point(dir,coordinates,built.pm.model)
        results[name]=merge(g0_summary(built,point,op),(;manifest_sha256=hash))
    end
    native_json(output,Dict("scope"=>"D24_DCP_C_G0_SAVED_PRIMAL_RECEIVERS",
        "optimizer_calls"=>0,"presolve_calls"=>0,"native_models_built"=>0,"cases"=>results,
        "source_sha256"=>native_sha(@__FILE__)))
end

length(ARGS)==3 || error("Expected T02 registration, original attempt archive and output JSON")
replay_g0_primal_candidates(ARGS...)
