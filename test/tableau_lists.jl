using Test
using GeometricIntegrators
import GeometricProblems
using GeometricExamples

# Integrate every method of every family for a single time step on every problem. This is a
# smoke test of the method lists against the current GeometricIntegrators: it catches renamed or
# removed methods, which is the failure mode a version bump of the ecosystem produces. Whether a
# method converges on a given problem is the subject of the woven pages, not of this test.

include("helpers/tableaus.jl")

const problems = (
    GeometricProblems.LotkaVolterra2d,
    GeometricProblems.LotkaVolterra2dSingular,
    GeometricProblems.MasslessChargedParticle,
    GeometricProblems.PointVortices
)

const nt = 1

# GeometricIntegrators refuses the internal stage projection, and the symplectic projection of the
# three `VPRKLobattoIIIC` methods, whose `R∞` is zero; every other projection of every method is
# listed.
@testset "Projections" begin
    @test first.(GeometricExamples.PROJECTIONS) ==
          ("pnone", "pstandard", "psymmetric", "psymplectic", "pmidpoint")
    @test length(tableaus_vprk_gauss()) == 6 * 5
    @test length(tableaus_vprk_lobatto()) == 7 * 3 * 5 - 3
    @test !any(run -> occursin(r"^vprk_lobatto_IIIC\d_psymplectic$", run[2]),
        tableaus_vprk_lobatto())
    @test count(run -> endswith(run[2], "_psymplectic"), tableaus_vprk_lobatto()) == 6 * 3
end

@testset "$(nameof(problem))" for problem in problems
    Δt = problem.Δt

    @testset "$(family)" for (family, list) in tableaus_ode
        ode = problem.odeproblem(; timestep = Δt, timespan = (0.0, nt * Δt))
        @testset "$(run[2])" for run in list
            @test integrates(ode, run[1])
        end
    end

    @testset "$(family)" for (family, list) in tableaus_iode
        iode = problem.iodeproblem(; timestep = Δt, timespan = (0.0, nt * Δt))
        @testset "$(run[2])" for run in list
            @test integrates(iode, run[1])
        end
    end
end
