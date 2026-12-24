include("build_registered_d24.jl")
include("NativeG3Solver.jl")
include("WeekStrengthAdmission.jl")
include("NativeStrengthReference.jl")
include("QCRMCurrentRows.jl")
import Gurobi, Mosek, MosekTools
import CSV, Tar

const NativeMOI = JuMP.MOI
const G3Readback = NativeG3Solver.G3NativeReadback

native_sha(path) = open(io -> bytes2hex(sha256(io)), path)
native_json(path, payload) = open(io -> JSON.print(io, payload), path, "w")
const NATIVE_PROBE_SOURCE_SHA = native_sha(@__FILE__)

"""Hash regular MOSEK task members without archive mtime or gzip packaging."""
function native_mosek_content_sha(path)
    files = Set{String}()
    open(path) do compressed
        Tar.list(CSV.CodecZlib.GzipDecompressorStream(compressed)) do member
            member.type == :file || error("Non-regular member in solver task: $(member.path)")
            member.path in files && error("Duplicate member in solver task: $(member.path)")
            push!(files, member.path)
        end
    end
    isempty(files) && error("No native task members")
    return open(path) do compressed
        Tar.tree_hash(CSV.CodecZlib.GzipDecompressorStream(compressed); algorithm="git-sha256")
    end
end

row_signature(coefficients,lo,hi) = (sort!(collect(coefficients);by=first),Float64(lo),Float64(hi))

function expected_scalar_rows(model, column; excluded_refs=())
    rows = Dict{Tuple{Vector{Pair{Int,Float64}},Float64,Float64},Int}()
    for (F,S) in JuMP.list_of_constraint_types(model)
        F <: JuMP.VariableRef && continue
        F <: JuMP.GenericQuadExpr && continue
        S <: Union{NativeMOI.SecondOrderCone,NativeMOI.RotatedSecondOrderCone,NativeMOI.PositiveSemidefiniteConeTriangle,
            NativeMOI.PositiveSemidefiniteConeSquare} && continue
        for c in JuMP.all_constraints(model,F,S)
            c in excluded_refs && continue
            obj = JuMP.constraint_object(c)
            coeffs, constant = G3Readback.coefficients(obj.func,column)
            lo,hi = scalar_bounds(obj.set)
            key = row_signature(coeffs,lo-constant,hi-constant)
            rows[key] = get(rows,key,0)+1
        end
    end
    return rows
end

scalar_bounds(s::NativeMOI.EqualTo) = (s.value,s.value)
scalar_bounds(s::NativeMOI.LessThan) = (-Inf,s.upper)
scalar_bounds(s::NativeMOI.GreaterThan) = (s.lower,Inf)
scalar_bounds(s::NativeMOI.Interval) = (s.lower,s.upper)

function consume_row!(expected, columns, values, lo, hi)
    terms = Dict(Int(i)=>v for (i,v) in zip(columns,values) if !iszero(v))
    key = row_signature(terms,lo,hi)
    haskey(expected,key) || return false
    n = expected[key]-1
    n == 0 ? delete!(expected,key) : (expected[key] = n)
    return true
end

function expected_domains(model)
    domains = Dict(v=>(-Inf,Inf,'C') for v in JuMP.all_variables(model))
    for (F,S) in JuMP.list_of_constraint_types(model)
        F <: JuMP.VariableRef || continue
        for constraint in JuMP.all_constraints(model,F,S)
            object = JuMP.constraint_object(constraint)
            v,s = object.func,object.set
            lo,hi,type = domains[v]
            if s isa NativeMOI.ZeroOne
                domains[v] = (max(lo,0.),min(hi,1.),'B')
            elseif s isa NativeMOI.Integer
                domains[v] = (lo,hi,'I')
            else
                x,y = scalar_bounds(s)
                domains[v] = (max(lo,x),min(hi,y),type)
            end
        end
    end
    return domains
end

function strength_blocks(pm)
    return [block for (_,certificate) in sort!(collect(get(pm.ext,:paper_a_certificates,Dict()));by=first)
        for block in (certificate.kind in ("LOCAL","LOCAL-LIFT") ? certificate.blocks : (certificate,))]
end

function psd_matrix(block)
    object = JuMP.constraint_object(block.psd)
    n = NativeMOI.side_dimension(object.set)
    mat = Matrix{JuMP.AffExpr}(undef,n,n)
    offset = 0
    for j in 1:n, i in 1:j
        offset += 1
        mat[i,j] = mat[j,i] = object.func[offset]
    end
    return mat
end

function record_column_map(path, model, column)
    open(path,"w") do io
        println(io,"jump_index,native_column")
        for v in JuMP.all_variables(model)
            println(io,JuMP.index(v).value,',',column(v))
        end
    end
end

function gurobi_values(native, n)
    obj = zeros(n)
    variable_types = zeros(Cchar,n)
    sense = Ref{Cint}()
    constant = Ref{Cdouble}()
    G3Readback.ok(Gurobi.GRBgetdblattrarray(native,"Obj",0,n,obj))
    G3Readback.ok(Gurobi.GRBgetcharattrarray(native,"VType",0,n,variable_types))
    G3Readback.ok(Gurobi.GRBgetintattr(native,"ModelSense",sense))
    G3Readback.ok(Gurobi.GRBgetdblattr(native,"ObjCon",constant))
    return (;obj,variable_types,sense=sense[],constant=constant[])
end

function gurobi_interval_slack!(expected, row, take, attributes, original, occurrences, quadratics)
    row["sense"]=="=" || return nothing
    columns,coefficients = row["columns_zero_based"],row["coefficients"]
    candidate = findall(c -> !(c in original) && occurrences[c+1]==1 && !(c in quadratics),columns)
    length(candidate)==1 || return nothing
    j = only(candidate)
    c = Int(columns[j])
    lo,hi = take["lower_bounds"][c+1],take["upper_bounds"][c+1]
    a,rhs = coefficients[j],row["rhs"]
    -Gurobi.GRB_INFINITY < lo < hi < Gurobi.GRB_INFINITY && abs(a)==1 &&
        Char(attributes.variable_types[c+1])=='C' && iszero(attributes.obj[c+1]) || return nothing
    # a*x + c*s = rhs is projected only when the actual independently
    # bounded, zero-cost slack appears in this equation alone.
    exact(z) = Rational{BigInt}(z)
    left,right = minmax(exact(rhs)-exact(a)*exact(lo),exact(rhs)-exact(a)*exact(hi))
    lower,upper = Float64(left),Float64(right)
    (exact(lower),exact(upper)) == (left,right) || return nothing
    other = eachindex(columns) .!= j
    consume_row!(expected,columns[other],coefficients[other],lower,upper) || return nothing
    return c
end

function native_quadratic_signature(linear, quadratic, lo, hi)
    return (row_signature(linear,lo,hi),sort!(collect(quadratic);by=first))
end

function verify_explicit_quadratics(model, column, native_rows; coordinate_path=nothing)
    expected = Dict{Any,Vector{Int}}()
    for (F,S) in JuMP.list_of_constraint_types(model)
        F <: JuMP.GenericQuadExpr || continue
        for ref in JuMP.all_constraints(model,F,S)
            object = JuMP.constraint_object(ref)
            linear,constant = G3Readback.coefficients(object.func.aff,column)
            quadratic = Dict(minmax(column(a),column(b))=>Float64(c)
                for (c,a,b) in JuMP.quad_terms(object.func) if !iszero(c))
            lo,hi = scalar_bounds(object.set)
            key = native_quadratic_signature(linear,quadratic,lo-constant,hi-constant)
            push!(get!(expected,key,Int[]),JuMP.index(ref).value)
        end
    end
    coordinate_rows = NamedTuple[]
    for row in native_rows
        linear = Dict(Int(i)=>v for (i,v) in zip(row["linear_columns_zero_based"],row["linear_coefficients"]) if !iszero(v))
        quadratic = Dict(minmax(Int(i),Int(j))=>v for (i,j,v) in
            zip(row["quadratic_i_zero_based"],row["quadratic_j_zero_based"],row["quadratic_coefficients"]) if !iszero(v))
        rhs,sense = row["rhs"],row["sense"]
        key = native_quadratic_signature(linear,quadratic,sense=="<" ? -Inf : rhs,sense==">" ? Inf : rhs)
        original = get(expected,key,nothing)
        isnothing(original) && error("Unmatched explicit native quadratic row")
        if !isnothing(coordinate_path)
            length(original)==1 || error("LPACC quadratic row has ambiguous original coordinates")
            push!(coordinate_rows,(;native_quadratic_ordinal=row["index_zero_based"],original_constraint_index=only(original),
                linear_columns=row["linear_columns_zero_based"],
                linear_coefficients=row["linear_coefficients"],
                quadratic_i=row["quadratic_i_zero_based"],quadratic_j=row["quadratic_j_zero_based"],
                quadratic_coefficients=row["quadratic_coefficients"],rhs,sense))
        end
        popfirst!(original)
        isempty(original) && delete!(expected,key)
    end
    isempty(expected) || error("Missing explicit native quadratic rows")
    isnothing(coordinate_path) || native_json(coordinate_path,coordinate_rows)
    return length(native_rows)
end

function probe_gurobi!(out, model, blocks, opt; explicit_quadratics=false,
                       quadratic_coordinate_path=nothing, retain_interval_map=false)
    NativeG3Solver.configure_bridges!(model,opt)
    NativeMOI.Utilities.attach_optimizer(JuMP.backend(model))
    native = JuMP.unsafe_backend(model)
    mapped_columns = Dict(v=>Int(Gurobi.c_column(native,JuMP.optimizer_index(v))) for v in JuMP.all_variables(model))
    column(v) = mapped_columns[v]
    take = G3Readback.gurobi_data(native)
    n = length(take["lower_bounds"])
    attributes = gurobi_values(native,n)
    rows = expected_scalar_rows(model,column)
    expected_count = sum(values(rows);init=0)
    domains = expected_domains(model)
    original = Set(column(v) for v in keys(domains))
    length(original)==length(domains) || error("Non-injective Gurobi original column map")
    occurrences = zeros(Int,n)
    for row in take["linear_rows"], c in row["columns_zero_based"]
        occurrences[c+1] += 1
    end
    quadratic_columns = Set(c for row in take["quadratic_rows"] for key in
        ("linear_columns_zero_based","quadratic_i_zero_based","quadratic_j_zero_based") for c in row[key])
    interval_slacks = Int[]
    interval_map = NamedTuple[]
    extra_rows = 0
    unmatched = Any[]
    for row in take["linear_rows"]
        rhs,sense = row["rhs"],row["sense"]
        lo = sense=="<" ? -Inf : rhs
        hi = sense==">" ? Inf : rhs
        consume_row!(rows,row["columns_zero_based"],row["coefficients"],lo,hi) && continue
        slack = gurobi_interval_slack!(rows,row,take,attributes,original,occurrences,quadratic_columns)
        if isnothing(slack)
            extra_rows += 1
            length(unmatched)<24 && push!(unmatched,row)
        else
            push!(interval_slacks,slack)
            if retain_interval_map
                i = findfirst(==(slack),row["columns_zero_based"])
                push!(interval_map,(; native_column_zero_based=slack,
                    row_zero_based=row["index_zero_based"], slack_coefficient=row["coefficients"][i],
                    slack_lower=take["lower_bounds"][slack+1], slack_upper=take["upper_bounds"][slack+1],
                    rhs=row["rhs"], columns_zero_based=row["columns_zero_based"],
                    coefficients=row["coefficients"]))
            end
        end
    end
    if !isempty(rows)
        record_column_map(joinpath(out,"native_columns.csv"),model,column)
        diagnostics = [
            Dict("terms"=>terms,"lower"=>isfinite(lo) ? lo : nothing,
                "upper"=>isfinite(hi) ? hi : nothing,"multiplicity"=>mult)
            for ((terms,lo,hi),mult) in Iterators.take(rows,24)
        ]
        native_json(joinpath(out,"scalar_row_mismatch.json"),Dict(
            "native_extra_rows"=>extra_rows,"expected_count"=>expected_count,
            "missing_original_count"=>sum(values(rows);init=0),"sample_missing_original"=>diagnostics,
            "sample_extra_native"=>unmatched,"optimized"=>false))
        error("Actual Gurobi scalar rows differ. See scalar_row_mismatch.json")
    end
    objective,constant = G3Readback.coefficients(JuMP.objective_function(model),column)
    attributes.sense == 1 && attributes.constant == constant || error("Actual Gurobi objective sense/constant differ")
    for (v,(lo,hi,type)) in domains
        k = column(v)+1
        lo = isfinite(lo) ? lo : -Gurobi.GRB_INFINITY
        hi = isfinite(hi) ? hi : Gurobi.GRB_INFINITY
        actual = (take["lower_bounds"][k],take["upper_bounds"][k],Char(attributes.variable_types[k]))
        actual==(lo,hi,type) || error("Native domain differs at column $k, JuMP index $(JuMP.index(v).value): " *
            "expected $((lo,hi,type)), read $actual")
    end
    all(get(objective,i-1,0.)==c for (i,c) in enumerate(attributes.obj)) ||
        error("Actual Gurobi objective coefficients differ")
    cone_count = sum(length(c.cones) for c in blocks;init=0)
    quadratic_rows = take["quadratic_rows"]
    original_columns = Set(values(mapped_columns))
    operating_quadratics = explicit_quadratics ? filter(row ->
        all(in(original_columns),row["linear_columns_zero_based"]) &&
        all(in(original_columns),row["quadratic_i_zero_based"]) &&
        all(in(original_columns),row["quadratic_j_zero_based"]),quadratic_rows) : []
    explicit_count = explicit_quadratics ?
        verify_explicit_quadratics(model,column,operating_quadratics;coordinate_path=quadratic_coordinate_path) : 0
    extra_rows == 3cone_count && n == length(domains)+length(interval_slacks)+3cone_count &&
        length(take["quadratic_rows"]) == cone_count+explicit_count || error("Unaccounted Gurobi bridge rows or columns")
    for i in 0:n-1
        G3Readback.ok(Gurobi.GRBsetstrattrelement(native,"VarName",i,"V$i"))
    end
    for i in 0:length(take["linear_rows"])-1
        G3Readback.ok(Gurobi.GRBsetstrattrelement(native,"ConstrName",i,"R$i"))
    end
    G3Readback.ok(Gurobi.GRBupdatemodel(native))
    record_column_map(joinpath(out,"native_columns.csv"),model,column)
    cone_report = isempty(blocks) ? nothing :
        NativeG3Solver.native_certificate_readback!(out,model,Dict(enumerate(blocks)))
    if explicit_quadratics && !isempty(blocks)
        cone_indices = [entry["native_quadratic_row_zero_based"]
            for entry in cone_report["native_coordinate_ledger"]]
        operating_indices = Set(row["index_zero_based"] for row in operating_quadratics)
        length(Set(cone_indices)) == cone_count &&
            isempty(intersect(operating_indices,cone_indices)) &&
            union(operating_indices,cone_indices) == Set(row["index_zero_based"] for row in quadratic_rows) ||
            error("Operating and strength quadratic rows are not an exact native partition")
    end
    path = joinpath(out,isempty(blocks) ? "native.mps" : "g3_actual_native.mps")
    isempty(blocks) && G3Readback.ok(Gurobi.GRBwrite(native,path))
    reopened = Ref{Ptr{Gurobi.GRBmodel}}()
    G3Readback.ok(Gurobi.GRBreadmodel(Gurobi.GRBgetenv(native),path,reopened))
    try
        take == G3Readback.gurobi_data(reopened[]) &&
            attributes == gurobi_values(reopened[],n) || error("Reopened Gurobi model differs from attached model")
    finally
        Gurobi.GRBfreemodel(reopened[])
    end
    report = Dict("mapped_scalar_rows"=>expected_count,"mapped_original_variables"=>length(domains),
        "native_interval_slacks_exact"=>length(interval_slacks),
        "native_cones"=>cone_count,"native_file"=>basename(path),"native_model_sha256"=>native_sha(path),
        "g3_readback"=>cone_report,"objective"=>WeekStrengthAdmission.native_cost(model,native),
        "reopened_binary64_equal"=>true, "explicit_quadratic_rows"=>explicit_count)
    if retain_interval_map
        map_path = joinpath(out,"native_interval_projection.json")
        native_json(map_path,sort!(interval_map;by=x->x.native_column_zero_based))
        report["native_interval_projection_sha256"] = native_sha(map_path)
    end
    return report
end

function mosek_bounds(task, index, getter)
    kind,lo,hi = getter(task,index)
    lower = kind in (Mosek.MSK_BK_LO,Mosek.MSK_BK_RA,Mosek.MSK_BK_FX) ? lo : -Inf
    upper = kind in (Mosek.MSK_BK_UP,Mosek.MSK_BK_RA,Mosek.MSK_BK_FX) ? hi : Inf
    return lower,upper
end

function socwr_angle_rows!(out, model)
    rows = NamedTuple[]
    scales = Dict{JuMP.ConstraintRef,Float64}()
    cuts = 0
    for S in (NativeMOI.LessThan{Float64},NativeMOI.GreaterThan{Float64})
        for row in JuMP.all_constraints(model,JuMP.AffExpr,S)
            expr = JuMP.constraint_object(row).func
            coeffs = collect(values(expr.terms))
            tangent = length(coeffs)==2 && any(c->abs(c)==tan(pi/2),coeffs)
            companion = S==NativeMOI.GreaterThan{Float64} && length(coeffs)==3 &&
                count(c -> -1e-14 < c < 0.0, coeffs)==2 && count(c -> 1.0 < c < 8.0, coeffs)==1
            tangent || companion || continue
            rhs = JuMP.normalized_rhs(row)
            iszero(expr.constant) || error("Unexpected SOC-WR angle constant")
            if tangent
                sort(abs.(coeffs))==[1.,tan(pi/2)] && iszero(rhs) || error("Unexpected SOC-WR tangent row")
            else
                abs(rhs)<1e-14 || error("Unexpected SOC-WR companion cut")
                cuts += 1
            end
            exponent = tangent ? -26 : 20
            scale = ldexp(1.,exponent)
            terms = [(JuMP.index(v).value,c) for (c,v) in JuMP.linear_terms(expr)]
            push!(rows,(;row=JuMP.index(row).value,sense=string(S),terms,rhs,scale))
            scales[row] = scale
            for (c,v) in collect(JuMP.linear_terms(expr))
                scaled = ldexp(c,exponent)
                ldexp(scaled,-exponent)==c || error("SOC-WR angle coefficient round trip failed")
                JuMP.set_normalized_coefficient(row,v,scaled)
            end
            scaled_rhs = ldexp(rhs,exponent)
            ldexp(scaled_rhs,-exponent)==rhs || error("SOC-WR angle RHS round trip failed")
            JuMP.set_normalized_rhs(row,scaled_rhs)
        end
    end
    cuts==2496 && length(rows)==4992 || error("Incomplete SOC-WR angle roster")
    model.ext[:paper_a_original_row_scales] = scales
    path = joinpath(out,"socwr_original_angle_rows.json")
    native_json(path,rows)
    return native_sha(path)
end

function verify_socwr_cones!(out, model, column, task, strength_refs;
                             expected_operating=3744, prefix="socwr")
    indices = Set{Int}()
    rows = NamedTuple[]
    strength = NamedTuple[]
    for (F,S) in JuMP.list_of_constraint_types(model)
        S <: Union{NativeMOI.SecondOrderCone,NativeMOI.RotatedSecondOrderCone} || continue
        kind = S <: NativeMOI.SecondOrderCone ? Mosek.MSK_DOMAIN_QUADRATIC_CONE :
            Mosek.MSK_DOMAIN_RQUADRATIC_CONE
        for ref in JuMP.all_constraints(model,F,S)
            obj = JuMP.constraint_object(ref)
            acc = JuMP.optimizer_index(ref).value
            acc in indices && error("Duplicate SOC-WR native cone")
            push!(indices,acc)
            Mosek.getdomaintype(task,Mosek.getaccdomain(task,acc))==kind ||
                error("SOC-WR cone domain differs")
            afes = Mosek.getaccafeidxlist(task,acc)
            offset = Mosek.getaccb(task,acc)
            length(afes)==length(obj.func)==length(offset) || error("SOC-WR cone dimension differs")
            coordinates = map(eachindex(afes)) do k
                afe = afes[k]
                _,cols,vals = Mosek.getafefrow(task,afe)
                coeffs,constant = G3Readback.coefficients(convert(JuMP.AffExpr,obj.func[k]),column)
                Dict(Int(i)=>v for (i,v) in zip(cols,vals) if !iszero(v))==coeffs &&
                    Mosek.getafeg(task,afe)==0. && -offset[k]==constant ||
                    error("SOC-WR affine cone coordinate differs at $acc/$k")
                (;afe,cols,vals,constant)
            end
            destination = ref in strength_refs ? strength : rows
            push!(destination,(;acc,kind=S <: NativeMOI.SecondOrderCone ? "SOC" : "RSOC",coordinates))
        end
    end
    indices==Set(1:Mosek.getnumacc(task)) && length(rows)==expected_operating &&
        length(strength)==length(strength_refs) || error("Incomplete SOC-WR native cone roster")
    path = joinpath(out,prefix*"_operating_cones.json")
    native_json(path,sort!(rows;by=r->r.acc))
    if !isempty(strength)
        native_json(joinpath(out,"socwr_strength_cones.json"),sort!(strength;by=r->r.acc))
    end
    return native_sha(path)
end

function verify_qcrm_cone_polynomial(cone, source)
    RationalCoefficient = Rational{BigInt}
    coefficients() = Dict{Tuple{Int,Int},RationalCoefficient}()
    index(v) = JuMP.index(v).value
    expected = coefficients()
    sign = source.sense=="GE" ? -1 : 1
    expected[(0,0)] = sign*(RationalCoefficient(source.func.aff.constant)-RationalCoefficient(source.rhs))
    for (c,v) in JuMP.linear_terms(source.func.aff)
        expected[(0,index(v))] = sign*RationalCoefficient(c)
    end
    for (c,u,v) in JuMP.quad_terms(source.func)
        expected[minmax(index(u),index(v))] = sign*RationalCoefficient(c)
    end
    coords = map(JuMP.constraint_object(cone).func) do coordinate
        expr = convert(JuMP.AffExpr,coordinate)
        terms = Dict(index(v)=>RationalCoefficient(c) for (c,v) in JuMP.linear_terms(expr))
        terms[0] = RationalCoefficient(expr.constant)
        terms
    end
    actual = coefficients()
    function add_product!(left,right,weight)
        for (i,c) in left, (j,d) in right
            k = minmax(i,j)
            actual[k] = get(actual,k,0) + weight*c*d
        end
    end
    add_product!(coords[1],coords[2],-2)
    for tail in coords[3:end]
        add_product!(tail,tail,1)
    end
    filter!(p->!iszero(last(p)),expected)
    filter!(p->!iszero(last(p)),actual)
    key = first(keys(expected))
    scale = get(actual,key,0)/expected[key]
    scale>0 && keys(actual)==keys(expected) &&
        all(actual[k]==scale*v for (k,v) in expected) ||
        error("QCRM original row $(source.row) is not a positive multiple of its rotated-cone polynomial")
end

function qcrm_operating_cones!(model)
    originals = Dict{JuMP.ConstraintRef,NamedTuple}()
    function record(row, cone, kind)
        obj = JuMP.constraint_object(row)
        lower = obj.set isa NativeMOI.GreaterThan
        source = (;kind,row=JuMP.index(row).value,func=obj.func,
            rhs=lower ? obj.set.lower : obj.set.upper,sense=lower ? "GE" : "LE")
        verify_qcrm_cone_polynomial(cone,source)
        originals[cone] = source
    end
    conify_qcrm_currents!(model,1248; preserve=(row,cone) -> record(row,cone,"current"))
    inequalities = (NativeMOI.LessThan{Float64},NativeMOI.GreaterThan{Float64})
    for S in inequalities, row in JuMP.all_constraints(model,JuMP.QuadExpr,S)
        obj = JuMP.constraint_object(row)
        lower = S==NativeMOI.GreaterThan{Float64}
        normalized = lower ? -obj.func : obj.func
        bound = lower ? -obj.set.lower : obj.set.upper
        terms = collect(JuMP.quad_terms(normalized))
        isempty(terms) && error("QCRM quadratic row has no quadratic terms")
        coefficient = first(terms)[1]
        isfinite(coefficient) && coefficient > 0 &&
            all(a == b && c == coefficient for (c,a,b) in terms) ||
            error("Unexpected QCRM operating quadratic row")
        # With [a*(rhs-affine), 1/2, a*x], the cone polynomial is a times
        # the original inequality polynomial. This avoids rounding sqrt(a).
        # This encodes a*sum(x²) ≤ rhs - affine without rounding a square root.
        rhs = bound - normalized.aff
        head = coefficient * rhs
        exact(c,scaled) = Rational{BigInt}(c)*Rational{BigInt}(coefficient) == Rational{BigInt}(scaled)
        exact(rhs.constant, head.constant) &&
            Rational{BigInt}(rhs.constant) == Rational{BigInt}(bound) - Rational{BigInt}(normalized.aff.constant) &&
            all(exact(c,JuMP.coefficient(head,v)) for (c,v) in JuMP.linear_terms(rhs)) ||
            error("Inexact QCRM quadratic coefficient transmission")
        tail = [coefficient*x for (_,x,_) in terms]
        cone = JuMP.@constraint(model,[head;0.5;tail] in JuMP.RotatedSecondOrderCone())
        record(row,cone,"squares")
        JuMP.delete(model,row)
    end
    remaining = [(F,S,JuMP.num_constraints(model,F,S)) for (F,S) in JuMP.list_of_constraint_types(model)
        if F <: JuMP.GenericQuadExpr && JuMP.num_constraints(model,F,S)>0]
    isempty(remaining) || error("Unaccounted QCRM quadratic rows: $remaining")
    length(originals)==1248+24*37+1248+2496 ||
        error("Incomplete QCRM operating quadratic roster: $(length(originals))")
    model.ext[:paper_a_original_qcrm_rows] = originals
    return originals
end

function scale_qcrm_small_scalar_rows!(out, model)
    rows = NamedTuple[]
    scales = model.ext[:paper_a_original_row_scales]
    for S in (NativeMOI.LessThan{Float64},NativeMOI.GreaterThan{Float64}),
            row in JuMP.all_constraints(model,JuMP.AffExpr,S)
        obj = JuMP.constraint_object(row)
        terms = [(c,v) for (c,v) in JuMP.linear_terms(obj.func) if !iszero(c)]
        isempty(terms) && continue
        smallest = minimum(abs(c) for (c,_) in terms)
        smallest >= 2.0^-40 && continue
        iszero(obj.func.constant) && !haskey(scales,row) ||
            error("Unexpected previously scaled or non-normalized QCRM affine row")
        # MOSEK omitted nonzero McCormick endpoint coefficients near cos(pi/2).
        # A positive power of two preserves the whole row exactly.
        exponent = first(k for k in 1:32 if ldexp(smallest,k)>=2.0^-40)
        maximum(abs(ldexp(c,exponent)) for (c,_) in terms) <= 2.0^26 ||
            error("QCRM affine row needs a separately qualified scaling")
        rhs = JuMP.normalized_rhs(row)
        scaled_rhs = ldexp(rhs,exponent)
        ldexp(scaled_rhs,-exponent)==rhs || error("QCRM affine RHS round trip failed")
        for (c,v) in terms
            scaled = ldexp(c,exponent)
            ldexp(scaled,-exponent)==c || error("QCRM affine coefficient round trip failed")
            JuMP.set_normalized_coefficient(row,v,scaled)
        end
        JuMP.set_normalized_rhs(row,scaled_rhs)
        scales[row] = ldexp(1.0,exponent)
        push!(rows,(;row=JuMP.index(row).value,sense=string(S),rhs,scale=scales[row],
            terms=[(JuMP.index(v).value,c) for (c,v) in terms]))
    end
    isempty(rows) && error("QCRM affine endpoint row inventory is empty")
    path = joinpath(out,"qcrm_original_small_scalar_rows.json")
    native_json(path,rows)
    return (;sha256=native_sha(path),count=length(rows))
end

function probe_mosek!(out, model, blocks; socwr=false, qcrm=false, block_coordinates=nothing)
    angle_sha = socwr || qcrm ? socwr_angle_rows!(out,model) : nothing
    qcrm_scaling = qcrm ? scale_qcrm_small_scalar_rows!(out,model) : nothing
    qcrm_rows = qcrm ? qcrm_operating_cones!(model) : nothing
    edge = (socwr || qcrm) && !isempty(blocks) && all(b->b.kind=="G3",blocks)
    strength_refs = edge ? Set(c for b in blocks for c in b.cones) : Set{JuMP.ConstraintRef}()
    edge && length(strength_refs)!=46176 && error("Incomplete LOCAL edge cone roster")
    if (socwr || qcrm) && (isempty(blocks) || edge)
        NativeMOI.Utilities.attach_optimizer(JuMP.backend(model))
        Mosek.writedata(JuMP.unsafe_backend(model).task,joinpath(out,"native.task.gz"))
        report = Dict{String,Any}("native_task_sha256"=>native_sha(joinpath(out,"native.task.gz")),
            "original_angle_rows_sha256"=>angle_sha)
    else
        NativeStrengthReference.configure_g0!(model)
        matrices = Dict(i=>psd_matrix(c) for (i,c) in enumerate(blocks))
        metadata = isnothing(block_coordinates) ? Dict() : Dict("block_coordinates"=>block_coordinates)
        report = NativeStrengthReference.export_g0!(out,model,matrices;metadata)
    end
    native = JuMP.unsafe_backend(model)
    mapped_columns = Dict(v=>Int(MosekTools.column(native,JuMP.optimizer_index(v)).value) for v in JuMP.all_variables(model))
    column(v) = mapped_columns[v]
    task = Mosek.maketask()
    Mosek.readdata(task,joinpath(out,"native.task.gz"))
    rows = expected_scalar_rows(model,column)
    expected_count = sum(values(rows);init=0)
    _,bar_rows,_,_,_,_ = Mosek.getbarablocktriplet(task)
    bar_rows = Set(bar_rows)
    for row in 1:Mosek.getnumcon(task)
        row in bar_rows && continue
        _,cols,vals = Mosek.getarow(task,row)
        lo,hi = mosek_bounds(task,row,Mosek.getconbound)
        if !consume_row!(rows,cols,vals,lo,hi)
            if socwr || qcrm
                native_json(joinpath(out,(qcrm ? "qcrm" : "socwr")*"_scalar_mismatch.json"),Dict(
                    "row"=>row,"columns"=>cols,"coefficients"=>vals,
                    "lower"=>isfinite(lo) ? lo : nothing,"upper"=>isfinite(hi) ? hi : nothing))
            end
            error("Extra original MOSEK scalar row $row")
        end
    end
    isempty(rows) || error("Actual MOSEK scalar rows differ")
    domains = expected_domains(model)
    Mosek.getnumvar(task)==length(domains) &&
        (socwr || qcrm ? Mosek.getnumbarvar(task)==(edge ? 0 : length(blocks)) : Mosek.getnumacc(task)==0) ||
        error("Unaccounted MOSEK scalar columns or conic domains")
    if socwr
        report["original_angle_rows_sha256"] = angle_sha
        report["operating_cones_sha256"] = verify_socwr_cones!(out,model,column,task,strength_refs)
        report["operating_cones"] = 3744
        report["native_problem_class"] = isempty(blocks) || edge ? "SOCP" : "SDP_WITH_OPERATING_CONES"
        if edge
            report["strength_cones"] = length(strength_refs)
            report["strength_cones_sha256"] = native_sha(joinpath(out,"socwr_strength_cones.json"))
        end
    end
    if qcrm
        report["original_angle_rows_sha256"] = angle_sha
        report["original_small_scalar_rows_sha256"] = qcrm_scaling.sha256
        report["scaled_small_scalar_rows"] = qcrm_scaling.count
        report["operating_cones"] = 1248+24*37+1248+2496
        report["operating_cones_sha256"] = verify_socwr_cones!(out,model,column,task,strength_refs;
            expected_operating=report["operating_cones"],prefix="qcrm")
        coordinates = map(collect(qcrm_rows)) do (cone,source)
            acc = JuMP.optimizer_index(cone).value
            quadratic = [(JuMP.index(a).value,JuMP.index(b).value,c) for (c,a,b) in JuMP.quad_terms(source.func)]
            affine = [(JuMP.index(v).value,c) for (c,v) in JuMP.linear_terms(source.func.aff)]
            (;source.kind,source.row,source.sense,cone=JuMP.index(cone).value,acc,
                quadratic,affine,constant=source.func.aff.constant,source.rhs)
        end
        path = joinpath(out,"qcrm_original_quadratics.json")
        native_json(path,sort!(coordinates;by=r->r.acc))
        report["original_quadratic_coordinate_sha256"] = native_sha(path)
        report["native_problem_class"] = isempty(blocks) || edge ? "SOCP" : "SDP_WITH_OPERATING_CONES"
        if edge
            report["strength_cones"] = length(strength_refs)
            report["strength_cones_sha256"] = native_sha(joinpath(out,"socwr_strength_cones.json"))
        end
    end
    objective,constant = G3Readback.coefficients(JuMP.objective_function(model),column)
    Mosek.getobjsense(task)==Mosek.MSK_OBJECTIVE_SENSE_MINIMIZE &&
        Mosek.getcfix(task)==constant || error("Actual MOSEK objective sense/constant differ")
    for (v,(lo,hi,type)) in domains
        k = column(v)
        expected_type = type=='C' ? Mosek.MSK_VAR_TYPE_CONT : Mosek.MSK_VAR_TYPE_INT
        (socwr || type=='C') && Mosek.getvartype(task,k)==expected_type &&
            mosek_bounds(task,k,Mosek.getvarbound)==(lo,hi) &&
            Mosek.getcj(task,k)==get(objective,k,0.) || error("Actual MOSEK column differs at $k")
    end
    record_column_map(joinpath(out,"native_columns.csv"),model,column)
    return merge(report,Dict("mapped_scalar_rows"=>expected_count,
        "mapped_original_variables"=>length(domains),"native_file"=>"native.task.gz",
        "native_model_sha256"=>report["native_task_sha256"],
        "objective"=>WeekStrengthAdmission.native_cost(model,native),
        "psd_verification_status"=>((socwr || qcrm) && (isempty(blocks) || edge) ? "NOT_APPLICABLE" : "INDEPENDENT_TRIANGLE_CHECK_REQUIRED")))
end

function lift_socwr_operating_quadratics!(out, model, strength_blocks)
    strength = Set(ref for block in strength_blocks for ref in block.cones)
    ledger = NamedTuple[]
    for (F,S) in JuMP.list_of_constraint_types(model)
        S <: Union{NativeMOI.SecondOrderCone,NativeMOI.RotatedSecondOrderCone} || continue
        rotated = S <: NativeMOI.RotatedSecondOrderCone
        heads = rotated ? 2 : 1
        for ref in JuMP.all_constraints(model,F,S)
            ref in strength && continue
            obj = JuMP.constraint_object(ref)
            dimension = length(obj.func)
            dimension==(rotated ? 4 : 3) || error("Unexpected SOC-WR operating cone dimension")
            coordinates = map(obj.func) do coordinate
                cols,constant = G3Readback.coefficients(convert(JuMP.AffExpr,coordinate),v->JuMP.index(v).value)
                terms = sort!(collect(cols);by=first)
                (;cols=first.(terms),vals=last.(terms),constant)
            end
            y = JuMP.@variable(model,[1:dimension])
            for k in 1:dimension
                k<=heads && JuMP.set_lower_bound(y[k],0.)
                JuMP.@constraint(model,y[k]==obj.func[k])
            end
            head = rotated ? 2*y[1]*y[2] : y[1]^2
            JuMP.@constraint(model,sum(y[k]^2 for k in (heads+1):dimension)<=head)
            push!(ledger,(;kind=rotated ? "RSOC" : "SOC",coordinates,
                lift_indices=[JuMP.index(v).value for v in y]))
            JuMP.delete(model,ref)
        end
    end
    count(row->row.kind=="SOC",ledger)==2496 && count(row->row.kind=="RSOC",ledger)==1248 ||
        error("Incorrect SOC-WR operating cone lift roster")
    path = joinpath(out,"socwr_lifted_operating_cones.json")
    native_json(path,ledger)
    return native_sha(path)
end

function probe_d24_native!(built, output; case_sha256, optimizer=nothing, objective_divisor=1.0,
                           allow_bplus_d=false, retain_interval_map=false, t02_production=false)
    parent = realpath(dirname(abspath(output)))
    macro2 = get(built,:macro2_route,nothing)
    Sys.iswindows() || error("Native evidence is bound to the local Windows evidence host")
    if t02_production
        macro2==:island_local_lift || error("T02 native evidence requires the island LOCAL lift")
        RegisteredD24Evidence.t02_custody_directory(parent)
    else
        drive_prefix = macro2!==nothing ? macro2_custody_prefix(parent) : allow_bplus_d ?
            "D:/RESEARCHRESULTS/FLEXPLAN_UC_GSCR/M2A_S3_S4_BPLUS_669D01D_20261205/" : "E:/"
        startswith(uppercase(replace(parent,'\\'=>'/')),drive_prefix) ||
            error("Resolved native output parent is outside the authorized location")
    end
    diskstat(parent).available >= (macro2===nothing ? 1_000_000_000 : 8 * 2^30) ||
        error("Insufficient disk space for native evidence")
    out = joinpath(parent,basename(output))
    mkdir(out)
    model = built.pm.model
    conditioning = nothing
    if objective_divisor != 1.0
        conditioned,conditioning = NativeG3Solver.condition_objective(
            JuMP.objective_function(model); divisor=objective_divisor)
        conditioning["effective_divisor"]==objective_divisor ||
            error("Native objective requested and effective divisors differ")
        JuMP.set_objective_function(model,conditioned)
    end
    blocks = strength_blocks(built.pm)
    conic = built.target in ("G0","LOCAL")
    lpacc = hasproperty(built,:pf) && built.pf=="LPACC"
    socwr = hasproperty(built,:pf) && built.pf=="SOC-WR"
    qcrm = hasproperty(built,:pf) && built.pf=="QCRM"
    socwr_qcp = socwr && (built.integer || macro2==:unscaled_edge) && built.target in ("G0","LOCAL","M0-ALL","G2")
    backend = macro2==:unscaled_edge ? :gurobi :
        qcrm || (socwr && !socwr_qcp) || (conic && !built.integer && !lpacc) ? :mosek : :gurobi
    opt = isnothing(optimizer) ? NativeG3Solver.optimizer(;backend) : optimizer
    NativeG3Solver.is_native(opt) && NativeG3Solver.backend_name(opt)==(backend==:mosek ? "MOSEK" : "Gurobi") ||
        error("Native probe optimizer does not support this registered route")
    if macro2==:unscaled_edge
        settings = NativeG3Solver.recorded_options(opt)
        get(settings,"NonConvex",nothing)==0 && get(settings,"Threads",nothing)==1 &&
            get(settings,"QCPDual",nothing)==1 || error("Macro 2 Gurobi requires guarded continuous QCP dual settings")
    end
    start = time_ns()
    angle_sha = socwr_qcp ? socwr_angle_rows!(out,model) : nothing
    operating_lift_sha = socwr_qcp ? lift_socwr_operating_quadratics!(out,model,conic ? blocks : []) : nothing
    JuMP.set_optimizer(model,opt)
    explicit_quadratics=built.target=="L-COL" || lpacc || socwr_qcp
    quadratic_coordinate_path=lpacc || (macro2!==nothing && socwr_qcp) ?
        joinpath(out,"original_quadratic_coordinates.json") : nothing
    block_coordinates = macro2==:island_local_lift ?
        [(;hour,island=block.island,indices=block.indices,
            w_jump_indices=[JuMP.index(v).value for v in block.w])
            for (hour,certificate) in sort!(collect(built.pm.ext[:paper_a_certificates]);by=first)
            for block in certificate.blocks] : nothing
    report = backend == :gurobi ? probe_gurobi!(out,model,conic ? blocks : [],opt;
        explicit_quadratics,quadratic_coordinate_path,retain_interval_map) :
        probe_mosek!(out,model,conic ? blocks : [];socwr,qcrm,block_coordinates)
    native = JuMP.unsafe_backend(model)
    if socwr && built.integer
        report["native_problem_class"] = socwr_qcp ? "MIQCP" : "MISOCP"
    end
    if socwr_qcp
        report["original_angle_rows_sha256"] = angle_sha
        report["operating_lift_sha256"] = operating_lift_sha
        report["explicit_quadratic_rows"]==3744 || error("Incomplete SOC-WR operating QCP roster")
        qcp_class, mip_class = Ref{Cint}(), Ref{Cint}()
        G3Readback.ok(Gurobi.GRBgetintattr(native,"IsQCP",qcp_class))
        G3Readback.ok(Gurobi.GRBgetintattr(native,"IsMIP",mip_class))
        qcp_class[]==1 && mip_class[]==Int(built.integer) || error("SOC-WR exact lift native class differs")
        report["native_problem_class"] = built.integer ? "MIQCP" : "QCP"
    end
    if macro2!==nothing
        report["macro2_route"] = string(macro2)
        report["powerflow"] = built.pf
        isnothing(quadratic_coordinate_path) ||
            (report["original_quadratic_coordinate_sha256"] = native_sha(quadratic_coordinate_path))
    end
    meta = Dict("optimization_performed"=>false,"backend"=>string(backend),
        "status"=>backend==:mosek && ((!socwr && !qcrm) || (qcrm && built.target=="G0")) ?
            "SCALAR_NATIVE_PASS_PSD_INDEPENDENT_CHECK_PENDING" : "SCOPED_NATIVE_TRANSMISSION_PASS",
        "source_case_sha256"=>case_sha256,"profile_sha256"=>built.profile,"target"=>built.target,
        "scenario"=>built.scenario,"scenario_delta_sha256"=>
            (hasproperty(built,:scenario_delta) ? built.scenario_delta["delta_sha256"] : nothing),
        "model_formulation"=>built.model_formulation,"alpha"=>built.alpha,"integer"=>built.integer,
        "source_hashes"=>built.source_hashes,"native_settings"=>NativeG3Solver.recorded_options(opt),
        "julia_version"=>string(VERSION),
        "solver_version"=>backend==:gurobi ? string(Gurobi._GUROBI_VERSION) : string(Mosek.getversion()),
        "native_domains"=>WeekStrengthAdmission.inventory(native;continuous=backend==:mosek && !built.integer),
        "column_map_sha256"=>native_sha(joinpath(out,"native_columns.csv")),
        "probe_source_sha256"=>NATIVE_PROBE_SOURCE_SHA,
        "elapsed_s"=>(time_ns()-start)/1e9)
    receipt = merge(meta,report)
    receipt["objective_divisor"] = Float64(objective_divisor)
    receipt["objective_conditioning"] = conditioning
    if lpacc
        receipt["powerflow"]=built.pf
        receipt["original_quadratic_coordinate_sha256"]=native_sha(quadratic_coordinate_path)
        receipt["explicit_quadratic_rows"]==3744 || error("unexpected D24 LPACC cosine and MVA quadratic roster")
        qcp_class, mip_class = Ref{Cint}(), Ref{Cint}()
        G3Readback.ok(Gurobi.GRBgetintattr(native,"IsQCP",qcp_class))
        G3Readback.ok(Gurobi.GRBgetintattr(native,"IsMIP",mip_class))
        qcp_class[]==1 && mip_class[]==Int(built.integer) || error("native LPACC QCP/domain mismatch")
        receipt["native_problem_class"] = built.integer ? "MIQCP" : "QCP"
    end
    artifact = joinpath(out,receipt["native_file"])
    receipt["native_model_content_sha256"] = backend==:mosek ?
        native_mosek_content_sha(artifact) : receipt["native_model_sha256"]
    receipt["native_model_content_hash_scheme"] = backend==:mosek ?
        "mosek-task-tar-git-sha256-v1" : "sha256-raw-bytes-v1"
    native_json(joinpath(out,"native_probe_receipt.json"),receipt)
    return (;model,receipt)
end

function macro2_custody_prefix(path)
    resolved = uppercase(replace(realpath(path),'\\'=>'/')) * "/"
    roots = ("E:/RESEARCHRESULTS/FLEXPLAN_UC_GSCR/M2A_MACRO2_5D2D0AE/",
             "D:/RESEARCHRESULTS/FLEXPLAN_UC_GSCR/M2A_MACRO2_5D2D0AE/")
    candidates = filter(root->startswith(resolved,root),roots)
    length(candidates)==1 || error("Macro 2 output must resolve within its dedicated E: or D: custody")
    return only(candidates)
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) in (8,10) || error("Usage: probe_registered_d24_native.jl CASE CASE_SHA NATIVE_CSV_DIR COST_BRIDGE TARGET ALPHA continuous|integer OUTPUT [SCENARIO SETTINGS_JSON]")
    case_path,case_sha,inputs,cost_bridge,target,threshold,domain,output = ARGS[1:8]
    domain in ("continuous","integer") || error("Unknown decision domain")
    integer = domain=="integer"
    scenario = length(ARGS)==10 ? ARGS[9] : "nominal"
    built = build_prepared_d24(case_path,case_sha,inputs,cost_bridge,target,parse(Int,threshold),integer;scenario)
    optimizer = nothing
    divisor = 1.0
    if length(ARGS)==10
        config = JSON.parsefile(ARGS[10])
        solver = target in ("LOCAL","G0") && !integer ? MosekTools.Optimizer : Gurobi.Optimizer
        optimizer = JuMP.optimizer_with_attributes(solver,config["production_solver_settings"]...)
        divisor = config["objective_divisor"]
    end
    println(JSON.json(probe_d24_native!(built,output;case_sha256=case_sha,optimizer,objective_divisor=divisor).receipt))
end
