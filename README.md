# StatFormats.jl

StatFormats.jl is developing native Julia support for Stata, SAS and SPSS
data files. The first reader supports **numeric Stata `.dta` release 114**
in both byte orders. The API is provisional.

## Reading Stata Data

```julia
using StatFormats, Tables

t = readstata("example.dta")
size(t)                         # (observations, variables)
t.byteorder, t.label            # :little or :big, dataset label
t.names, t.storage              # variable names and Stata storage types
t.formats, t.labels             # display formats and variable labels
x = Tables.getcolumn(t, 1)      # or Tables.getcolumn(t, :variable_name)

using DataFrames               # optional
df = DataFrame(t)
```

`readstata` accepts strings and local path objects such as
`FilePathsBase.Path("example.dta")` directly. FilePathsBase is optional.

`StataTable` stores materialized, read-only columns in file order. Each
column has element type `Union{Missing,T}`, including when no values are
missing. For `:byte`, `:int`, `:long`, `:float` and `:double`, `T` is
`Int8`, `Int16`, `Int32`, `Float32` and `Float64`, respectively. The reader
unpacks blocks of rows into native-width vectors. Indexing interprets missing
codes without a prescan or separate mask. Names and types are stored at
runtime, not encoded in the table or Tables.jl schema type.

## Scope and Limits

- Only [release 114](https://www.stata.com/help.cgi?dta_114) files with at
  least one variable are supported. Release 115 and strings are rejected.
  Date and time values remain numeric. Value-label tables after the data are
  neither decoded nor validated. Metadata strings retain the original bytes
  up to the first NUL; non-ASCII text is not transcoded and may not be UTF-8.
- Ordinary and tagged missing values collapse to `missing`. This includes
  **all** finite floats and doubles above their Stata maxima. The reader
  accepts the on-disk double minimum (`-floatmax(Float64)`), even though it
  is below Stata's arithmetic `c(mindouble)`. As a reader policy it rejects
  IEEE nonfinites, floats below the specified minimum and integer `typemin`.
- Expansion payloads are skipped by length, reserving room for the terminator
  and observations. Type 1 requires at least 67 bytes. Unknown types have no
  assumed minimum. This can differ from Stata 19, which skipped a 69-byte
  type 2 field but rejected a three-byte one.
