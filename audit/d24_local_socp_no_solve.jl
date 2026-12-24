include(joinpath(@__DIR__, "..", "scripts", "paper_a", "probe_registered_d24_native.jl"))

case_path, case_sha, inputs, cost, output = ARGS
parent = realpath(dirname(output))
Sys.iswindows() && startswith(uppercase(replace(parent, '\\'=>'/')), "E:/") ||
    error("Native evidence must stay on E:")
diskstat(parent).available >= 1_000_000_000 || error("Insufficient space for native evidence")
mkdir(output)

psd = build_prepared_d24(case_path, case_sha, inputs, cost, "LOCAL", 1, false)
soc = build_prepared_d24(case_path, case_sha, inputs, cost, "LOCAL", 1, true)
model = soc.pm.model
JuMP.relax_integrality(model)
psd.profile == soc.profile && psd.source_hashes == soc.source_hashes || error("Input identity")

idx(v) = JuMP.index(v).value
canonical(f) = G3Readback.coefficients(f, idx)
original_domains = Dict(idx(v)=>d for (v,d) in expected_domains(psd.pm.model))
soc_domains = Dict(idx(v)=>d for (v,d) in expected_domains(model))
all(get(soc_domains,k,nothing)==d for (k,d) in original_domains) || error("Original variable domains differ")
all(d[3]=='C' for d in values(soc_domains)) || error("Noncontinuous variable")
canonical(JuMP.objective_function(psd.pm.model)) == canonical(JuMP.objective_function(model)) ||
    error("Original cost differs")

psd_blocks = strength_blocks(psd.pm)
soc_blocks = strength_blocks(soc.pm)
length(psd_blocks) == length(soc_blocks) == 888 || error("LOCAL block count")
for (p,s) in zip(psd_blocks,soc_blocks)
    matrix = psd_matrix(p)
    n = size(matrix,1)
    edges = [(i,j) for i in 1:n for j in i+1:n if !iszero(matrix[i,j])]
    all(isempty(matrix[i,j].terms) && isfinite(matrix[i,j].constant) &&
        matrix[i,j].constant <= 0 for i in 1:n for j in i+1:n) || error("PSD is not fixed symmetric Z")
    edges == s.edges || error("Missing or extra structural edge")
    for (k,(i,j)) in enumerate(edges)
        a,b = s.q[k,1],s.q[k,2]
        cone = JuMP.constraint_object(s.cones[k])
        cone.set == NativeMOI.SecondOrderCone(3) || error("Cone dimension")
        all(canonical(f)==canonical(g) for (f,g) in zip(cone.func,
            (a+b,a-b,2matrix[i,j]))) || error("Cone coefficient differs")
    end
    for i in 1:n
        diagonal = s.residue[i] + sum((i==a ? s.q[k,1] : s.q[k,2])
            for (k,(a,b)) in enumerate(edges) if i==a || i==b; init=0.0)
        canonical(diagonal)==canonical(matrix[i,i]) || error("PSD diagonal coefficient differs")
    end
end
edge_count = sum(length(s.edges) for s in soc_blocks)
original = expected_scalar_rows(psd.pm.model,idx)
soc_rows = expected_scalar_rows(model,idx)
all(get(soc_rows,row,0)>=count for (row,count) in original) || error("Original scalar rows differ")
sum(values(soc_rows))-sum(values(original)) == sum(length(s.rows) for s in soc_blocks) ||
    error("Unexpected added scalar rows")

settings = Dict("FeasibilityTol"=>1e-8,"OptimalityTol"=>1e-9,"IntFeasTol"=>1e-8,
    "MIPGap"=>1e-8,"NonConvex"=>0,"Seed"=>20261020,"Threads"=>1,"TimeLimit"=>338.39755)
opt = JuMP.optimizer_with_attributes(Gurobi.Optimizer, settings...)
JuMP.set_optimizer(model,opt)
report = probe_gurobi!(output,model,soc_blocks,opt)
env = Gurobi.GRBgetenv(JuMP.unsafe_backend(model))
for (key,value) in settings
    actual = Ref(value isa Int ? Cint(0) : Cdouble(0))
    getter = value isa Int ? Gurobi.GRBgetintparam : Gurobi.GRBgetdblparam
    G3Readback.ok(getter(env,key,actual))
    actual[] == value || error("Native setting differs: $(key)")
end
native_json(joinpath(output,"receipt.json"),merge(report,Dict(
    "position"=>"D24-C-LOCAL-A1","optimization_performed"=>false,"original_psd_blocks"=>888,
    "exact_structural_edges"=>edge_count,"original_scalar_rows"=>sum(values(original)),
    "continuous_variables"=>length(soc_domains),"case_sha256"=>case_sha,
    "source_hashes"=>soc.source_hashes,"profile_sha256"=>soc.profile,
    "solver_version"=>string(Gurobi._GUROBI_VERSION),"julia_version"=>string(VERSION),
    "settings"=>NativeG3Solver.recorded_options(opt),"native_settings_match"=>true,
    "audit_source_sha256"=>native_sha(@__FILE__))))
