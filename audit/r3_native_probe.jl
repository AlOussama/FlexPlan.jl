using JuMP, MosekTools, Mosek, LinearAlgebra
const MOI=JuMP.MOI
m=Model(MosekTools.Optimizer)
remove_bridge(m,MOI.Bridges.Constraint.SetDotScalingBridge)
@variable(m,x)
c=@constraint(m,Symmetric([x+3 0.5;0.5 4.]) in PSDCone())
MOI.Utilities.attach_optimizer(backend(m))
n=unsafe_backend(m)
println("NATIVE ",typeof(n)," FIELDS ",fieldnames(typeof(n)))
println("BARVARS ",Mosek.getnumbarvar(n.task)," ACC ",Mosek.getnumacc(n.task))
println("BARA ",Mosek.getbarablocktriplet(n.task))
println("PSD TYPES ",MOI.get(n,MOI.ListOfConstraintTypesPresent()))
println("VINDEX ",optimizer_index(x)," ",MosekTools.mosek_index(n,optimizer_index(x)))
for r in 1:Mosek.getnumcon(n.task)
 println("ROW ",r," ",Mosek.getarow(n.task,r)," ",Mosek.getconbound(n.task,r))
end
include("../scripts/paper_a/NativeStrengthReference.jl")
dir=ARGS[1]
mkpath(dir)
println(NativeStrengthReference.export_g0!(dir,m,Dict(1=>[x+3 0.5;0.5 4.])))
