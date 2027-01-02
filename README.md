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
t.hasmissing                    # one flag per column, in file order
x = Tables.getcolumn(t, 1)      # or Tables.getcolumn(t, :variable_name)

using DataFrames               # optional
df = DataFrame(t)
```

`readstata` accepts strings and local path objects such as
`FilePathsBase.Path("example.dta")` directly. FilePathsBase is optional.

The reader unpacks blocks of rows into native-width vectors. It scans each
newly decoded column slice to validate values and detect missings. For
`:byte`, `:int`, `:long`, `:float` and `:double`, the numeric type `T` is
`Int8`, `Int16`, `Int32`, `Float32` and `Float64`, respectively. Names and
types are stored at runtime, not encoded in the table or Tables.jl schema type.

`Tables.getcolumn` returns the table's mutable `Vector{T}` for a column
without missing values, including an empty column. Changes affect the table;
do not resize these vectors or write reserved Stata codes. `t.hasmissing`
describes the input and is not updated by edits. Columns with missing values
are read-only wrappers with element type `Union{Missing,T}`.

By default `DataFrame(t)` makes independent writable copies with those same
element types. To assign `missing` to a column that had no missing values,
widen it first, for example with `allowmissing!(df, 1)` for column 1.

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
