module RegisteredOriginalCoordinates

import JuMP
import PowerModels as PM

function original_coordinates(built)
    pm = built.pm
    hours = sort!(collect(PM.nw_ids(pm)))
    coordinates = NamedTuple[]
    for t in hours, (sym, container) in PM.var(pm,t)
        entries = if container isa JuMP.Containers.DenseAxisArray
            ((repr(k),container[k...]) for k in Iterators.product(axes(container)...))
        elseif container isa AbstractDict || container isa AbstractArray
            ((repr(k),v) for (k,v) in pairs(container))
        else
            ()
        end
        for (key,v) in entries
            v isa JuMP.VariableRef || continue
            push!(coordinates,(;snapshot=t, container=string(sym), coordinate=key,
                variable_index=JuMP.index(v).value))
        end
    end
    for project in built.expansion.projects
        name = project.project.name
        push!(coordinates,(;snapshot=0,container="renewable_capacity",coordinate=name,
            variable_index=JuMP.index(project.installed).value))
        for t in hours
            push!(coordinates,(;snapshot=t,container="renewable_dispatch",coordinate=name,
                variable_index=JuMP.index(project.dispatch[t]).value))
            if project.reactive_dispatch!==nothing
                push!(coordinates,(;snapshot=t,container="renewable_reactive_dispatch",coordinate=name,
                    variable_index=JuMP.index(project.reactive_dispatch[t]).value))
            end
        end
    end
    for (t,certificate) in get(pm.ext,:paper_a_certificates,Dict())
        blocks = certificate.kind=="LOCAL" ? certificate.blocks : [certificate]
        for (block,cert) in enumerate(blocks)
            cert.kind=="G3" || continue
            for (edge,(from,to)) in enumerate(cert.edges), side in 1:2
                push!(coordinates,(;snapshot=t,container="edge_q",coordinate=repr((block,from,to,side)),
                    variable_index=JuMP.index(cert.q[edge,side]).value))
            end
        end
    end
    return sort!(coordinates;by=x->(x.snapshot,x.container,x.coordinate,x.variable_index))
end

end
