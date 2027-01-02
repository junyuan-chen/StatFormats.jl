# Release 114, §4. The positive range above the maximum is reserved for
# missing values. In particular the floating-point codes are NOT contiguous.
_stata_max(::Type{Int8}) = Int8(100)
_stata_max(::Type{Int16}) = Int16(32740)
_stata_max(::Type{Int32}) = Int32(2147483620)
_stata_max(::Type{Float32}) = reinterpret(Float32, 0x7effffff)
_stata_max(::Type{Float64}) = reinterpret(Float64, 0x7fdfffffffffffff)

# Keep the on-disk width without a validity array or a missing-value prescan.
# Only indexing interprets the reserved range; the columns are read-only.
struct StataColumn{T} <: AbstractVector{Union{Missing,T}}
    data::Vector{T}
end

Base.size(c::StataColumn) = size(c.data)
Base.IndexStyle(::Type{<:StataColumn}) = IndexLinear()
Base.@propagate_inbounds function Base.getindex(c::StataColumn{T}, i::Int) where T
    x = c.data[i]
    return x > _stata_max(T) ? missing : x
end

const StataNumericColumn = Union{StataColumn{Int8}, StataColumn{Int16},
    StataColumn{Int32}, StataColumn{Float32}, StataColumn{Float64}}

"""
    StataTable

Column-oriented result of [`readstata`](@ref). `size(table)` returns the
observation and variable counts. `byteorder` and `label` describe the file;
`names`, `storage`, `formats` and `labels` describe variables in file order.
Use `Tables.getcolumn(table, name_or_index)` to access a read-only column.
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
    index::Dict{Symbol,Int}
end

Base.size(t::StataTable) = (t.nobs, length(t.columns))
Tables.istable(::Type{StataTable}) = true
Tables.columnaccess(::Type{StataTable}) = true
Tables.columns(t::StataTable) = t
Tables.columnnames(t::StataTable) = t.names
Tables.getcolumn(t::StataTable, i::Int) = t.columns[i]
Tables.getcolumn(t::StataTable, name::Symbol) = t.columns[t.index[name]]
Tables.schema(t::StataTable) = Tables.Schema(t.names, eltype.(t.columns); stored=true)
