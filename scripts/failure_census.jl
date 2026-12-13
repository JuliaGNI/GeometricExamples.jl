#
# The census of the gallery's outcomes: every run of the trajectory pages of the four
# GeometricProblems problems, through `integrate_partial`, over 1000 time steps of each problem's
# own time step `Δt`. The pages run 10⁴ steps, so a run that fails after step 1000 counts as
# complete here.
#
#   julia --project=. scripts/failure_census.jl [problem ...]
#
# With no argument it takes all four problems. It prints one line per run and then one line per
# problem, tab-separated:
#
#   RUN      problem  page  file  last_good  nt  outcome
#   SUMMARY  problem  complete=<a>  failedsolves=<b>  stopped=<c>
#
# `outcome` is `complete` (all `nt` steps copied, `err === nothing`), `failedsolves:<message>` (all
# steps copied, `err !== nothing`: some solves failed) or `stopped:<message>` (fewer than `nt` steps
# copied), with `<message>` from `_failure_message(err)`.
#
# The script reads only `integrate_partial`'s `(sol, last_good, err)`, `_failure_message`,
# `quiet_solver_warnings!`, the alias `GIB`, the list functions `tableaus_*`, the problem modules
# of `src/` and the pages of `weave/`, all of the tree whose `GeometricExamples` the environment
# loads. It runs on any tree that keeps these names.
#

using GeometricExamples

const GE = GeometricExamples
const ROOT = pkgdir(GeometricExamples)
const NSTEPS = 1000

# The trajectory pages of each problem, as `PAGES` of `docs/weave.jl` lists them, and the problem's
# module in `src/<problem>.jl`. The convergence page of the point vortices calls no `run_list`.
const TRAJECTORY_PAGES = ("erk", "firk-gauss", "firk-lobatto", "vprk-gauss", "vprk-srk3",
    "vprk-lobatto", "vprk-lobatto-symplectic", "vprk-radau")

const PROBLEMS = (
    ("lotka-volterra-2d", :LotkaVolterra2dExamples, TRAJECTORY_PAGES),
    ("lotka-volterra-2d-singular", :LotkaVolterra2dSingularExamples,
        filter(startswith("vprk"), TRAJECTORY_PAGES)),
    ("massless-charged-particle", :MasslessChargedParticleExamples,
        filter(!=("vprk-lobatto"), TRAJECTORY_PAGES)),
    ("point-vortices", :PointVorticesExamples, TRAJECTORY_PAGES)
)

# The one `run_list` call of a trajectory page. The census rebuilds the problem over `NSTEPS`
# steps, which is the page's run only when the page builds it over `nt` steps of `Δt`, so a page of
# another form stops the census.
const RUN_LIST = r"^run_list\((odeproblem|iodeproblem)\(timestep = Δt, timespan = \(0\.0, Δt \* nt\)\), \"[^\"]+\", (tableaus_[a-z0-9_]+)\(\)\)$"m

function page_call(problem, page)
    source = joinpath(ROOT, "weave", "$(problem)-$(page).jmd")
    m = match(RUN_LIST, read(source, String))
    m === nothing && error("$(source) holds no run_list call of the census's form")
    (Symbol(m[1]), Symbol(m[2]))
end

# The outcome field of a run's line. The message is on one line, so that the line keeps its seven
# fields.
function outcome(last_good, nt, err)
    last_good == nt && err === nothing && return "complete"
    message = replace(GE._failure_message(err), r"\s+" => " ")
    last_good == nt ? "failedsolves:$(message)" : "stopped:$(message)"
end

function census(problem, mod, pages)
    counts = Dict("complete" => 0, "failedsolves" => 0, "stopped" => 0)

    for page in pages
        constructor, list = page_call(problem, page)
        timespan = :((0.0, Δt * $(NSTEPS)))
        prob = Core.eval(mod, :($(constructor)(timestep = Δt, timespan = $(timespan))))

        for (method, file) in Core.eval(mod, :($(list)()))
            sol, last_good, err = GE.integrate_partial(prob, method)
            nt = GE.GIB.ntime(sol)
            result = outcome(last_good, nt, err)
            counts[first(split(result, ':'))] += 1
            println(join(("RUN", problem, page, file, last_good, nt, result), '\t'))
            flush(stdout)
        end
    end

    classes = ("complete", "failedsolves", "stopped")
    println(join(("SUMMARY", problem, ("$(c)=$(counts[c])" for c in classes)...), '\t'))
    flush(stdout)
end

const SELECTED = isempty(ARGS) ? first.(PROBLEMS) : ARGS

for name in SELECTED
    name ∈ first.(PROBLEMS) ||
        error("unknown problem \"$(name)\"; expected one of " *
              join(first.(PROBLEMS), ", "))
end

for (problem, _, _) in PROBLEMS
    problem ∈ SELECTED && include(joinpath(ROOT, "src", "$(problem).jl"))
end

# The solver warnings of the failing runs go to the log filter; the outcome of each run is on its
# line.
GE.quiet_solver_warnings!()

for (problem, modname, pages) in PROBLEMS
    problem ∈ SELECTED && census(problem, getfield(Main, modname), pages)
end
