using Test
using Markdown
using Markdown: MD, Paragraph, LineBreak

include(joinpath(@__DIR__, "..", "..", "docs", "render_page.jl"))

const FIXTURES = joinpath(@__DIR__, "..", "fixtures")

# The module of the fixture page: its chunks call `fixture_run`, which prints Markdown as the
# runs of a page do.
module FixtureModule
using Markdown
using Markdown: MD, Paragraph, LineBreak
_linebreak(io) = show(io, "text/markdown", MD(Paragraph([LineBreak()])))
function fixture_run(k)
    show(stdout, "text/markdown", Markdown.parse("## Method $(k)"))
    _linebreak(stdout)
    show(stdout, "text/markdown", Markdown.parse("[Plots](method$(k).md)"))
    _linebreak(stdout)
    show(stdout, "text/markdown",
        Markdown.parse("**Simulation crashed after $(k) of 10 time steps: solver error – Unstable.**"))
    _linebreak(stdout)
    show(stdout, "text/markdown", Markdown.parse("![fixture](figures/method$(k).png)"))
    nothing
end
end

module EmptyModule end

# Markdown reads trailing spaces and runs of blank lines the same, and Weave writes more blank
# lines around a chunk's output than the driver does.
normalise(s) = strip(replace(join(rstrip.(split(s, '\n')), '\n'), r"\n{3,}" => "\n\n"))

# Writes `text` as the page `name` into a new directory and returns its path.
function write_page(dir, name, text)
    source = joinpath(dir, name)
    write(source, text)
    source
end

# The exception that `f` raises, or `nothing`.
function raised(f)
    try
        f()
    catch err
        return err
    end
    nothing
end

@testset "The fixture renders as Weave rendered it" begin
    mktempdir() do dir
        out = joinpath(dir, "new", "out")
        path = render_page(joinpath(FIXTURES, "page.jmd"), out, FixtureModule)
        @test path == joinpath(out, "page.md")
        @test isabspath(path)
        @test isfile(path)
        got = read(path, String)
        @test !occursin("fixture_run", got)
        @test !occursin("```julia", got)
        @test normalise(got) ==
              normalise(read(joinpath(FIXTURES, "page.expected.md"), String))
    end
end

@testset "A chunk runs in the output directory" begin
    mktempdir() do dir
        source = write_page(dir, "cwd.jmd", """
            # Working directory

            ```julia
            write("run.md", "a page of a run")
            print(pwd())
            nothing
            ```
            """)
        cwd = mkpath(joinpath(dir, "elsewhere"))
        before = pwd()
        cd(cwd) do
            path = render_page(source, "out", EmptyModule)
            @test path == joinpath(realpath(cwd), "out", "cwd.md") ||
                  path == joinpath(cwd, "out", "cwd.md")
            @test pwd() == realpath(cwd) || pwd() == cwd
            @test isfile(joinpath(cwd, "out", "run.md"))
            @test !isfile(joinpath(cwd, "run.md"))
            printed = strip(split(read(path, String), '\n')[3])
            @test realpath(printed) == realpath(joinpath(cwd, "out"))
        end
        @test pwd() == before
    end
end

@testset "The decided edges" begin
    mktempdir() do dir
        out = joinpath(dir, "out")

        # a chunk with a value: Weave would print it, the driver refuses it
        source = write_page(dir, "value.jmd", "# Value\n\n```julia\n1 + 1\n```\n")
        err = raised(() -> render_page(source, out, EmptyModule))
        @test err isa ArgumentError
        @test occursin("$(source):4", err.msg)
        @test !isfile(joinpath(out, "value.md"))

        # an exception of a chunk's code propagates as `include_string` raises it
        source = write_page(dir, "boom.jmd",
            "# Boom\n\n```julia\nprint(\"before\")\nnothing\n```\n\n```julia\nerror(\"boom\")\n```\n")
        before = pwd()
        err = raised(() -> render_page(source, out, EmptyModule))
        @test err isa LoadError
        @test err.file == "$(source):9"
        @test err.line == 1
        @test err.error == ErrorException("boom")
        @test occursin(source, sprint(showerror, err))
        @test !isfile(joinpath(out, "boom.md"))
        @test pwd() == before

        # a chunk header with options, in either of Weave's forms
        for header in ("```julia; echo = true", "```julia{echo = true}", "```{julia}")
            source = write_page(dir, "options.jmd", "# Options\n\n$(header)\nnothing\n```\n")
            err = raised(() -> render_page(source, out, EmptyModule))
            @test err isa ArgumentError
            @test occursin("$(source):3", err.msg)
            @test !isfile(joinpath(out, "options.md"))
        end

        # inline code, in either of its forms
        for line in ("Two and three make `j 2 + 3`.", "Two and three make `julia 2 + 3`.")
            source = write_page(dir, "inline.jmd", "# Inline\n\n$(line)\n")
            err = raised(() -> render_page(source, out, EmptyModule))
            @test err isa ArgumentError
            @test occursin("$(source):3", err.msg)
            @test !isfile(joinpath(out, "inline.md"))
        end

        # a chunk that the file does not close
        source = write_page(dir, "unclosed.jmd", "# Unclosed\n\n```julia\nnothing\n")
        err = raised(() -> render_page(source, out, EmptyModule))
        @test err isa ArgumentError
        @test occursin("$(source):3", err.msg)
        @test !isfile(joinpath(out, "unclosed.md"))

        # a page without a chunk is copied unchanged, into a new directory
        text = "# Plain\n\nText with `code`.\n\n```math\nx^{2}\n```\n\n```\nverbatim\n```\n"
        source = write_page(dir, "plain.jmd", text)
        @test read(render_page(source, joinpath(dir, "plain-out"), EmptyModule), String) ==
              text

        # trailing spaces after the opening and the closing fence
        source = write_page(dir, "spaces.jmd", "# Spaces\n\n```julia  \nprint(\"out\")\n```  \nafter\n")
        @test read(render_page(source, out, EmptyModule), String) ==
              "# Spaces\n\nout\nafter\n"
    end
end
