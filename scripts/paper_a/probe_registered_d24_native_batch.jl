include("probe_registered_d24_native.jl")

"""Attach each predeclared D24 native qualification cell without optimizing."""
function probe_d24_native_batch(case_path, case_sha, inputs, cost_bridge, ledger_path, root)
    root = realpath(root)
    Sys.iswindows() && startswith(uppercase(replace(root,'\\'=>'/')),"E:/") ||
        error("Native qualification root must resolve to E:")
    ledger = JSON.parsefile(ledger_path)
    seen = Set{String}()
    for cell in ledger["cells"]
        id = cell["position"]
        occursin(r"\AD24-[CI]-[A-Z0-9-]+\z",id) || error("Invalid registered position: $id")
        id in seen && error("Duplicate native qualification position: $id")
        push!(seen,id)
        output = joinpath(root,id)
        failure = output * "_failure.json"
        ispath(output) || ispath(failure) || continue
        error("Preserved position already exists: $id")
    end
    for cell in ledger["cells"]
        id = cell["position"]
        target, alpha, integer, scenario = (cell[k] for k in ("target","build_alpha","integer","scenario"))
        output = joinpath(root,id)
        println("BEGIN ",id)
        flush(stdout)
        try
            built = build_prepared_d24(case_path,case_sha,inputs,cost_bridge,target,alpha,integer;scenario)
            solver = target in ("LOCAL","G0") && !integer ? MosekTools.Optimizer : Gurobi.Optimizer
            optimizer = JuMP.optimizer_with_attributes(solver,cell["production_solver_settings"]...)
            (;receipt) = probe_d24_native!(built,output;case_sha256=case_sha,optimizer,
                objective_divisor=cell["objective_divisor"])
            println("RESULT ",id," ",JSON.json(receipt))
        catch err
            err isa InterruptException && rethrow()
            detail = sprint(showerror,err,catch_backtrace())
            native_json(output * "_failure.json",Dict("position"=>id,
                "optimization_performed"=>false,"status"=>"NATIVE_QUALIFICATION_FAILED","error"=>detail))
            println("FAILURE ",id," ",first(detail,min(600,length(detail))))
        end
        flush(stdout)
        GC.gc()
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS)==6 || error("Usage: probe_registered_d24_native_batch.jl CASE CASE_SHA NATIVE_CSV_DIR COST_BRIDGE CELLS_JSON OUTPUT_ROOT")
    probe_d24_native_batch(ARGS...)
end
