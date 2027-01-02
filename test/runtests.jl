using Test
using StatFormats

const tests = [
    "stata/dta114",
]

selected = isempty(ARGS) ? tests : ARGS
all(in(tests), selected) || error("Unknown test selection: $ARGS")

printstyled("Running tests:\n", color=:blue, bold=true)

@testset "StatFormats" begin
    for test in selected
        @testset "$test" begin
            include("$test.jl")
        end
    end
end
