using ExplicitImports
using GeometricExamples

# Non-public symbols explicitly imported in `src/`.
const NON_PUBLIC_IMPORTS = (
    :LineBreak,  # Markdown
    :Paragraph  # Markdown
)

# Qualified accesses routed through a dependency that imports the symbol from
# its owning package (`GeometricBase`), which is not a direct dependency.
const NON_OWNER_QUALIFIED = (
    :ntime,  # GeometricBase (via GeometricIntegratorsBase)
)

# Non-public symbols accessed via qualified names in `src/`.
const NON_PUBLIC_QUALIFIED = (
    :Solution,              # GeometricIntegratorsBase
    :Success,               # GeometricSolutions.ReturnCode
    :T,                     # GeometricSolutions.ReturnCode
    :Unstable,              # GeometricSolutions.ReturnCode
    :ntime,                 # GeometricBase (via GeometricIntegratorsBase)
    :projection_parameter  # GeometricIntegrators.Integrators
)

# `src/common.jl` uses implicit imports from Logging, Markdown, CairoMakie,
# and GeometricIntegrators.
test_explicit_imports(GeometricExamples;
    no_implicit_imports = false,
    all_explicit_imports_are_public = (; ignore = NON_PUBLIC_IMPORTS),
    all_qualified_accesses_via_owners = (; ignore = NON_OWNER_QUALIFIED),
    all_qualified_accesses_are_public = (; ignore = NON_PUBLIC_QUALIFIED))
