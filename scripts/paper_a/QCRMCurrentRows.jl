import JuMP

"""Replace each original p² + q² ≤ u*v current row with its exact rotated cone."""
function conify_qcrm_currents!(model, expected_count; preserve=(_row, _cone) -> nothing)
    originals = JuMP.QuadExpr[]
    for row in JuMP.all_constraints(model, JuMP.QuadExpr, JuMP.MOI.LessThan{Float64})
        expr = JuMP.constraint_object(row).func
        terms = collect(JuMP.quad_terms(expr))
        length(terms) == 3 || continue
        cross = [(a,b) for (c,a,b) in terms if a != b && c == -1]
        squared = [a for (c,a,b) in terms if a == b && c == 1]
        length(cross) == 1 && length(squared) == 2 || continue
        u,v = only(cross)
        all(t -> JuMP.has_lower_bound(t) && JuMP.lower_bound(t) >= 0, (u,v)) &&
            isempty(expr.aff.terms) && iszero(expr.aff.constant) && iszero(JuMP.normalized_rhs(row)) ||
            error("QCRM current cone requires nonnegative factors and zero affine residual")
        p,q = squared
        cone = JuMP.@constraint(model, [0.5*u,v,p,q] in JuMP.RotatedSecondOrderCone())
        preserve(row, cone)
        push!(originals, expr)
        JuMP.delete(model, row)
    end
    length(originals) == expected_count || error("Incomplete QCRM rotated-current conversion")
    return originals
end
