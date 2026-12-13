using Test
using GeometricIntegrators
import GeometricProblems
using GeometricExamples: run_convergence

# How a convergence study reports its refinements: a run that completes all its time steps, with
# or without failed nonlinear solves, is usable, and one that stops early has crashed. One Newton
# iteration at `f_abstol = 0` never converges, and the singular Lotka-Volterra Lagrangian gives a
# singular matrix at the first step of `VPRKLobattoIIIA(3)`.

const LV = GeometricProblems.LotkaVolterra2d
const LVS = GeometricProblems.LotkaVolterra2dSingular

const CAPPED = (max_iterations = 1, f_abstol = 0.0)

# Runs a study of two coarse refinements and one reference refinement in a temporary directory and
# returns its stdout and whether it wrote the solution figure.
function study(problem, method, file; kwargs...)
    mktempdir() do dir
        cd(dir) do
            path = joinpath(dir, "stdout.md")
            open(path, "w") do io
                redirect_stdout(io) do
                    run_convergence(problem, "Lotka-Volterra 2d", ((method, file),), (),
                        joinpath(dir, "figures"); nrefine = 2, nreference = 1, kwargs...)
                end
            end
            figure = joinpath(dir, "figures", "convergence_$(file)_solution.png")
            read(path, String), isfile(figure)
        end
    end
end

@testset "A study whose runs complete with failed solves" begin
    problem = LV.iodeproblem(; timestep = 0.01, timespan = (0.0, 0.1))
    output, plotted = study(problem, VPRKGauss(2), "capped"; options = CAPPED)

    report = "Completed with failed nonlinear solves at 3 of 3 time steps " *
             "(Δt = 0.01, 0.005, 0.0025): solver error – MaxIters."
    @test occursin(report, output)
    @test !occursin("Crashed", output)
    @test plotted
end

@testset "A study with the gallery's options" begin
    problem = LV.iodeproblem(; timestep = 0.01, timespan = (0.0, 0.1))
    output, plotted = study(problem, VPRKGauss(2), "default")

    @test !occursin("Completed with failed nonlinear solves", output)
    @test !occursin("Crashed", output)
    @test plotted
end

@testset "A study whose runs stop" begin
    problem = LVS.iodeproblem(; timestep = 0.01, timespan = (0.0, 1.0))
    output, plotted = study(problem, VPRKLobattoIIIA(3), "singular")

    report = "Crashed at 3 of 3 time steps (Δt = 0.01, 0.005, 0.0025): " *
             "solver error – InternalLinearSolveFailed."
    @test occursin(report, output)
    @test !occursin("Completed with failed nonlinear solves", output)
    @test !plotted
end
