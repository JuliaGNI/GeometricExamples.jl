#
# Render one page of `weave/` into Markdown: the text of the page is copied, and each Julia chunk
# is replaced by what its code prints, as Weave renders a page with
# `:echo => false, :results => "raw"` and doctype "github", up to blank lines. The driver uses no
# package.
#

"""
    render_page(source, out_dir, mod)

Write the Markdown page of the `.jmd` file `source` to `<out_dir>/<stem of source>.md`, creating
`out_dir`, and return its absolute path.

A line outside a chunk is copied, and so is a fenced block of another language, such as
```` ```math ````. A chunk opens with a line that is ```` ```julia ```` and trailing spaces, and
closes with a line that is ```` ``` ```` and trailing spaces. Its code is evaluated in `mod` by
`Base.include_string(mod, code, "<source>:<n>")`, with `n` the page line of its first code line,
with `out_dir` as the working directory, and with standard output written into the page in place
of the chunk. The pages of the runs and the figures, which the chunks write by relative paths,
therefore land beside the page.

The page is written only after every chunk has run. An exception of a chunk's code propagates as
`include_string` raises it, a `LoadError` that names the page and the line, and no page is
written. The working directory is restored in every case.

An `ArgumentError` that names the page and the line refuses what Weave would render otherwise:
a chunk whose value is not `nothing`, which Weave would display; a chunk header with options or
in another form (```` ```julia; … ````, ```` ```julia{…} ```` or ```` ```{julia} ````); a chunk
opened by ```` ~~~julia ```` or ```` ~~~{julia} ````; inline code, `` `j …` ``, and a line that
starts with `!` and white space or is `!` alone; a YAML header, a first line that is `---`; and a
chunk that the file does not close. It also refuses `` `julia …` ``, which Weave copies as text.
"""
function render_page(source::AbstractString, out_dir::AbstractString, mod::Module)
    lines = split(read(source, String), '\n')
    path = abspath(joinpath(out_dir, splitext(basename(source))[1] * ".md"))
    where(n) = "$(source):$(n)"
    page = String[]
    i = 1
    while i <= length(lines)
        line = lines[i]
        if startswith(line, "```julia") || startswith(line, "```{julia")
            rstrip(line) == "```julia" ||
                throw(ArgumentError("a chunk header with options is not supported: $(where(i))"))
            j = findnext(l -> rstrip(l) == "```", lines, i + 1)
            j === nothing &&
                throw(ArgumentError("the julia chunk is not closed: $(where(i))"))
            push!(page, run_chunk(join(lines[(i + 1):(j - 1)], '\n'), where(i + 1), out_dir, mod))
            i = j + 1
        else
            occursin(r"`j(ulia)?(\s|$)", line) &&
                throw(ArgumentError("inline code is not supported: $(where(i))"))
            startswith(line, r"~~~\{?julia") &&
                throw(ArgumentError("a chunk fence other than ```julia is not supported: $(where(i))"))
            occursin(r"^!(\s|$)", line) &&
                throw(ArgumentError("an inline code line `! …` is not supported: $(where(i))"))
            i == 1 && rstrip(line) == "---" &&
                throw(ArgumentError("a YAML header is not supported: $(where(i))"))
            push!(page, line)
            i += 1
        end
    end
    mkpath(out_dir)
    write(path, join(page, '\n'))
    path
end

# Evaluate the code of one chunk in `mod` with the working directory `out_dir`, and return what
# it prints. `redirect_stdout` takes a file, not an `IOBuffer`.
function run_chunk(code, name, out_dir, mod)
    mkpath(out_dir)
    mktemp() do tmp, io
        value = cd(out_dir) do
            redirect_stdout(io) do
                Base.include_string(mod, code, name)
            end
        end
        value === nothing ||
            throw(ArgumentError("a chunk's value must be nothing, as Weave would display it: $(name)"))
        close(io)
        read(tmp, String)
    end
end
