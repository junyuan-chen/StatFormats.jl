# Release 114, §4. The positive range above the maximum is reserved for
# missing values. In particular the floating-point codes are NOT contiguous.
_stata_max(::Type{Int8}) = Int8(100)
_stata_max(::Type{Int16}) = Int16(32740)
_stata_max(::Type{Int32}) = Int32(2147483620)
_stata_max(::Type{Float32}) = reinterpret(Float32, 0x7effffff)
_stata_max(::Type{Float64}) = reinterpret(Float64, 0x7fdfffffffffffff)
_stata_missing(x::T) where T = x > _stata_max(T)

# Keep the on-disk width without a validity array or a missing-value prescan.
struct StataColumn{T} <: AbstractVector{Union{Missing,T}}
    data::Vector{T}
end

Base.size(c::StataColumn) = size(c.data)
Base.IndexStyle(::Type{<:StataColumn}) = IndexLinear()
Base.@propagate_inbounds function Base.getindex(c::StataColumn{T}, i::Int) where T
    x = c.data[i]
    return _stata_missing(x) ? missing : x
end

const StataNumericColumn = Union{StataColumn{Int8}, StataColumn{Int16},
    StataColumn{Int32}, StataColumn{Float32}, StataColumn{Float64}}

"""
    StataTable

Column-oriented result of [`readstata`](@ref). `size(table)` returns the
observation and variable counts. `byteorder` and `label` describe the file;
`names`, `storage`, `formats` and `labels` describe variables in file order.
`hasmissing` records which columns contained missing values at read time.
`Tables.getcolumn(table, name_or_index)` returns a read-only wrapper for
those columns and the mutable backing vector otherwise. Mutating a backing
vector changes the table but does not update the flags.

`DataFrame(table)` copies the columns. Widen a clean copy with
`allowmissing!` before assigning `missing`.

`Tables.namedtupleiterator(table)` yields named tuples lazily;
`Tables.rowtable(table)` collects them. Both specialize on the column names
and types, so these conversions are limited to 1024 columns to bound compiler
work. Use `Tables.rows(table)` for wider tables or to avoid specialization.
"""
struct StataTable
    nobs::Int
    byteorder::Symbol
    label::String
    names::Vector{Symbol}
    storage::Vector{Symbol}
    formats::Vector{String}
    labels::Vector{String}
    columns::Vector{StataNumericColumn}
    hasmissing::Vector{Bool}
    index::Dict{Symbol,Int}
end

Base.size(t::StataTable) = (t.nobs, length(t.columns))
Tables.istable(::Type{StataTable}) = true
Tables.columnaccess(::Type{StataTable}) = true
Tables.columns(t::StataTable) = t
Tables.columnnames(t::StataTable) = t.names
function Tables.getcolumn(t::StataTable, i::Int)
    col = t.columns[i]
    return t.hasmissing[i] ? col : col.data
end
Tables.getcolumn(t::StataTable, name::Symbol) = Tables.getcolumn(t, t.index[name])
Tables.getcolumn(t::StataTable, ::Type{T}, i::Int, ::Symbol) where T = Tables.getcolumn(t, i)

function Tables.schema(t::StataTable)
    types = Type[eltype(Tables.getcolumn(t, i)) for i in eachindex(t.columns)]
    return Tables.Schema(t.names, types; stored=true)
end

# Tables treats a stored schema as too wide for named rows. Specialize only
# on explicit conversion, using references to the exposed columns.
function Tables.namedtupleiterator(t::StataTable)
    length(t.columns) <= 1024 || throw(ArgumentError(
        "NamedTuple rows support at most 1024 columns; use Tables.rows(table) instead"))
    cols = NamedTuple{Tuple(t.names)}(Tuple(Tables.getcolumn(t, i) for i in eachindex(t.columns)))
    return Tables.namedtupleiterator(cols)
end

Tables.rowtable(t::StataTable) = collect(Tables.namedtupleiterator(t))
