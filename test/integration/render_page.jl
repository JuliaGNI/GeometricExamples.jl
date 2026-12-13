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

# The reference page is Weave 0.10.12's output on Julia 1.13, whose Markdown standard library
# prints a hard line break, `LineBreak()`, as an empty line; Julia 1.15 prints it as a line that
# holds only `\`. On a Julia other than 1.13 the comparison drops such a line first.
hardbreaks(s) = VERSION.minor == 13 ? s : replace(s, r"^\\$"m => "")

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
        @test normalise(hardbreaks(got)) ==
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
        # `pwd()` returns the resolved path, and a temporary directory can lie below a link, such as
        # `/var` on macOS, so the directories are compared by `realpath`
        cd(cwd) do
            path = render_page(source, "out", EmptyModule)
            @test path == joinpath(realpath(cwd), "out", "cwd.md") ||
                  path == joinpath(cwd, "out", "cwd.md")
            @test realpath(pwd()) == realpath(cwd)
            @test isfile(joinpath(cwd, "out", "run.md"))
            @test !isfile(joinpath(cwd, "run.md"))
            printed = strip(split(read(path, String), '\n')[3])
            @test realpath(printed) == realpath(joinpath(cwd, "out"))
        end
        @test realpath(pwd()) == realpath(before)
    end
end

@testset "The decided edges" begin
    mktempdir() do dir
        out = joinpath(dir, "out")

        # a chunk with a value: Weave would print it, the driver refuses it
        source = write_page(dir, "value.jmd", "# Value\n\n```julia\n1 + 1\n```\n")
        err = raised(() -> render_page(source, out, EmptyModule))
        @test err isa ArgumentError
        @test err isa ArgumentError &&
              err.msg ==
              "a chunk's value must be nothing, as Weave would display it: $(source):4"
        @test !isfile(joinpath(out, "value.md"))

        # an exception of a chunk's code propagates as `include_string` raises it
        source = write_page(dir, "boom.jmd",
            "# Boom\n\n```julia\nprint(\"before\")\nnothing\n```\n\n```julia\nerror(\"boom\")\n```\n")
        # the caller's directory is entered and read before the call, so that a working directory
        # that an earlier render left unrestored cannot pass for it
        caller = mkpath(joinpath(dir, "caller"))
        err = cd(caller) do
            e = raised(() -> render_page(source, out, EmptyModule))
            @test realpath(pwd()) == realpath(caller)
            e
        end
        @test err isa LoadError
        @test err.file == "$(source):9"
        @test err.line == 1
        @test err.error == ErrorException("boom")
        @test occursin(source, sprint(showerror, err))
        @test !isfile(joinpath(out, "boom.md"))

        # a chunk header with options, in either of Weave's forms
        for header in ("```julia; echo = true", "```julia{echo = true}", "```{julia}")
            source = write_page(dir, "options.jmd", "# Options\n\n$(header)\nnothing\n```\n")
            err = raised(() -> render_page(source, out, EmptyModule))
            @test err isa ArgumentError
            @test err isa ArgumentError &&
                  err.msg == "a chunk header with options is not supported: $(source):3"
            @test !isfile(joinpath(out, "options.md"))
        end

        # inline code, also with the `j` at the end of a line, and the form `julia …`
        for line in ("Two and three make `j 2 + 3`.", "Two and three make `j\n2 + 3`.",
            "Two and three make `julia 2 + 3`.")
            source = write_page(dir, "inline.jmd", "# Inline\n\n$(line)\n")
            err = raised(() -> render_page(source, out, EmptyModule))
            @test err isa ArgumentError
            @test err isa ArgumentError &&
                  err.msg == "inline code is not supported: $(source):3"
            @test !isfile(joinpath(out, "inline.md"))
        end

        # a chunk that the file does not close
        source = write_page(dir, "unclosed.jmd", "# Unclosed\n\n```julia\nnothing\n")
        err = raised(() -> render_page(source, out, EmptyModule))
        @test err isa ArgumentError
        @test err isa ArgumentError &&
              err.msg == "the julia chunk is not closed: $(source):3"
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

@testset "Other chunk fences, inline code lines and a YAML header" begin
    mktempdir() do dir
        out = joinpath(dir, "out")
        options = "a chunk header with options is not supported"
        fence = "a chunk fence other than ```julia is not supported"
        bang = "an inline code line `! …` is not supported"
        yaml = "a YAML header is not supported"
        cases = (("tilde.jmd", "# Page\n\n~~~julia\nnothing\n~~~\n", 3, fence),
            ("tilde-braces.jmd", "# Page\n\n~~~{julia}\nnothing\n~~~\n", 3, fence),
            ("braces.jmd", "# Page\n\n```{julia}\nnothing\n```\n", 3, options),
            ("bang.jmd", "# Page\n\n! 2 + 3\n", 3, bang),
            ("bang-bare.jmd", "# Page\n\n!\n2 + 3\n", 3, bang),
            ("yaml.jmd", "---\ntitle: Page\n---\n\n# Page\n", 1, yaml))
        for (name, text, line, phrase) in cases
            source = write_page(dir, name, text)
            err = raised(() -> render_page(source, out, EmptyModule))
            @test err isa ArgumentError
            @test err isa ArgumentError && err.msg == "$(phrase): $(source):$(line)"
            @test !isfile(joinpath(out, first(splitext(name)) * ".md"))
        end
        # The same characters elsewhere on a line, and a `---` below the first line, are text.
        text = "# Page\n\nA line with ! 2 + 3 and ~~~julia inside.\n\n" *
               "![figure](figure.png)\n\n---\n\nText.\n"
        source = write_page(dir, "text.jmd", text)
        @test read(render_page(source, out, EmptyModule), String) == text
    end
end
