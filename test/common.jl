using Test
using Logging
using GeometricIntegrators
import GeometricProblems
using GeometricExamples
using GeometricExamples: _failure_message, run_integrator, QuietLogger, QUIET_LOG_COUNT

# How `integrate_partial` classifies a run of GeometricIntegratorsBase by its `retcode` and
# counters, how `run_integrator` reports it, and the log filter of the page builds. The runs are
# short and their outcomes are those of the solver options and the problems, not of round-off:
# one Newton iteration at `f_abstol = 0` never converges, the singular Lotka-Volterra Lagrangian
# gives a singular matrix at the first step of `VPRKLobattoIIIA(3)`, and `RK416` at `Δt = 1`
# overflows on the Lotka-Volterra problem.

include("../src/lotka-volterra-2d.jl")

const LV = GeometricProblems.LotkaVolterra2d
const LVS = GeometricProblems.LotkaVolterra2dSingular

# 10 steps
capped_problem() = LV.iodeproblem(; timestep = 0.01, timespan = (0.0, 0.1))

const CAPPED = (max_iterations = 1, f_abstol = 0.0)

@testset "A capped run completes with MaxIters" begin
    sol, last_good, err = integrate_partial(capped_problem(), VPRKGauss(2); options = CAPPED)

    @test ntime(sol) == 10
    @test last_good == 10
    @test err == sol.retcode
    @test string(err) == "MaxIters"
    @test sol.stats.nnonlinconvfail == 10
    @test _failure_message(err) == "solver error – MaxIters"
end

@testset "A run with the gallery's options succeeds" begin
    sol, last_good, err = integrate_partial(capped_problem(), VPRKGauss(2))

    @test last_good == 10
    @test err === nothing
    @test string(sol.retcode) == "Success"
end

@testset "A singular first step stops the run" begin
    prob = LVS.iodeproblem(; timestep = 0.01, timespan = (0.0, 1.0))
    sol, last_good, err = integrate_partial(prob, VPRKLobattoIIIA(3))

    @test ntime(sol) == 100
    @test last_good == 0
    @test string(err) == "InternalLinearSolveFailed"
    @test _failure_message(err) == "solver error – InternalLinearSolveFailed"
    @test all(n -> sol.q[n] == sol.q[0], 1:100)
    @test all(n -> sol.p[n] == sol.p[0], 1:100)
end

@testset "A NaN ends an explicit run" begin
    prob = LV.odeproblem(; timestep = 1.0, timespan = (0.0, 100.0))
    sol, last_good, err = integrate_partial(prob, RK416())

    @test ntime(sol) == 100
    @test err === :nan
    @test last_good == 16
    @test !any(n -> any(isnan, sol.q[n]), 0:100)
    @test all(n -> sol.q[n] == sol.q[16], 17:100)
    @test _failure_message(err) == "NaNs detected in the solution"
end

# A vector field that throws past `t = 0.045`: the step that ends at `t = 0.05` throws, after four
# steps were copied.
function throwing_field!(v, t, q, params)
    t > 0.045 && throw(DomainError(t, "the vector field is not defined past t = 0.045"))
    v .= q
    nothing
end

@testset "A step that throws stops the run" begin
    prob = ODEProblem(throwing_field!, (0.0, 0.1), 0.01, [1.0])
    sol, last_good, err = integrate_partial(prob, ExplicitEuler())

    @test ntime(sol) == 10
    @test err isa DomainError
    # The solution's own counters stay empty, so `last_good` is the run's count.
    @test sol.stats.naccept == 0
    @test last_good == 4
    @test sol.q[4] ≈ [1.01^4]
    @test all(n -> sol.q[n] == sol.q[4], 5:10)
    @test _failure_message(err) == "domain error"
end

@testset "A refused option fails the build of the integrator" begin
    sol, last_good, err = integrate_partial(capped_problem(), VPRKGauss(2);
        options = (f_abstol = 1E-14, verbosity = 0))

    @test last_good == 0
    @test err isa ArgumentError
    @test all(n -> sol.q[n] == sol.q[0], 1:10)
end

@testset "The report of a capped run" begin
    output = mktempdir() do dir
        cd(dir) do
            path = joinpath(dir, "stdout.md")
            open(path, "w") do io
                redirect_stdout(io) do
                    run_integrator(capped_problem(), VPRKGauss(2),
                        LotkaVolterra2dExamples.PLOT_RECIPES, "figures", "capped", ".png";
                        options = CAPPED)
                end
            end
            read(path, String)
        end
    end

    report = "Simulation completed all 10 time steps, but the nonlinear solve failed " *
             "in 10 of them: solver error – MaxIters."
    @test occursin(report, output)
    @test !occursin("crashed", output)
end

@testset "The report of a stopped run" begin
    output = mktempdir() do dir
        cd(dir) do
            path = joinpath(dir, "stdout.md")
            prob = LVS.iodeproblem(; timestep = 0.01, timespan = (0.0, 1.0))
            open(path, "w") do io
                redirect_stdout(io) do
                    run_integrator(prob, VPRKLobattoIIIA(3),
                        LotkaVolterra2dExamples.PLOT_RECIPES, "figures", "singular", ".png")
                end
            end
            read(path, String)
        end
    end

    report = "Simulation crashed after 0 of 100 time steps: " *
             "solver error – InternalLinearSolveFailed."
    @test occursin(report, output)
    @test !occursin("completed", output)
end

@testset "The log filter and its control" begin
    from_gib(logger) = filter(r -> nameof(r._module) === :GeometricIntegratorsBase, logger.logs)

    control = Test.TestLogger()
    with_logger(control) do
        integrate_partial(capped_problem(), VPRKGauss(2); options = CAPPED)
    end
    @test any(r -> r.level == Logging.Warn, from_gib(control))

    parent = Test.TestLogger()
    count = QUIET_LOG_COUNT[]
    with_logger(QuietLogger(parent)) do
        integrate_partial(capped_problem(), VPRKGauss(2); options = CAPPED)
    end
    @test isempty(from_gib(parent))
    @test QUIET_LOG_COUNT[] > count
end

@testset "quiet_solver_warnings! installs the filter alone" begin
    previous = global_logger()
    try
        quiet_solver_warnings!()
        @test global_logger() isa QuietLogger
        @test global_logger().parent === previous
    finally
        global_logger(previous)
    end
    @test GeometricExamples.solver_options() ===
          (f_abstol = 1E-14, f_reltol = 1E-14, max_iterations = 100)
end
