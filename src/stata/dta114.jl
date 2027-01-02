# Layout and numeric limits: https://www.stata.com/help.cgi?dta_114
const DTA114_STORAGE = (:byte, :int, :long, :float, :double)
const DTA114_TYPES = (Int8, Int16, Int32, Float32, Float64)

_dta_error(message) = throw(ArgumentError("Stata .dta: $message"))
_ordered(x, little) = little ? ltoh(x) : ntoh(x)

# Fixed-width metadata fields can contain arbitrary bytes after the first NUL.
function _field(bytes, start, width)
    for i in start:start+width-1
        bytes[i] == 0 && return String(@view bytes[start:i-1])
    end
    _dta_error("unterminated metadata field")
end

function _fields(io, n, width)
    bytes = read!(io, Vector{UInt8}(undef, n * width))
    return [_field(bytes, i, width) for i in 1:width:length(bytes)]
end

function _check_sort(io, n, little)
    keys = read!(io, Vector{Int16}(undef, n + 1))
    seen = falses(n)
    for key in keys
        i = _ordered(key, little)
        i == 0 && return
        1 <= i <= n && !seen[i] || _dta_error("invalid sort key")
        seen[i] = true
    end
    _dta_error("unterminated sort list")
end

# The limit excludes all observation bytes. Even an unknown expansion must
# leave room for another five-byte header (possibly the terminator).
function _skip_expansions(io, little, limit)
    while true
        limit - position(io) >= 5 || _dta_error("truncated expansion or data")
        kind = read(io, UInt8)
        len = _ordered(read(io, Int32), little)
        if kind == 0
            len == 0 || _dta_error("invalid expansion terminator")
            return
        end
        0 <= len <= limit - position(io) - 5 || _dta_error("invalid expansion length")
        kind == 1 && len < 67 && _dta_error("short characteristic")
        skip(io, len)
    end
end

# The file minimum for double is -floatmax(Float64), NOT -_stata_max(Float64).
_invalid_stata(x::Signed) = x == typemin(typeof(x))
_invalid_stata(x::Float32) = !isfinite(x) | (x < -_stata_max(Float32))
_invalid_stata(x::Float64) = !isfinite(x)

# Reduce over contiguous, host-order values rather than the strided input.
# A missing value must never short-circuit validation of the rest of the slice.
function _scan(data::Vector{T}, lo::Int, hi::Int) where T
    @boundscheck checkbounds(data, lo:hi)
    invalid = false
    found = false
    @inbounds @simd for i in lo:hi
        x = data[i]
        invalid |= _invalid_stata(x)
        found |= _stata_missing(x)
    end
    invalid && _dta_error("out-of-range numeric value")
    return found
end

function _unpack!(col::StataColumn{T}, bytes::Vector{UInt8}, offset::Int,
                  stride::Int, done::Int, rows::Int, little) where T
    # Check the entire strided region before the unaligned loads.
    stride >= sizeof(T) && 0 <= offset <= stride - sizeof(T) && rows > 0 &&
        Base.checked_mul(rows, stride) <= length(bytes) || _dta_error("invalid row layout")
    0 <= done <= length(col) - rows || _dta_error("invalid column bounds")
    GC.@preserve bytes begin
        p = pointer(bytes) + offset
        @inbounds @simd for i in 1:rows
            x = _ordered(unsafe_load(Ptr{T}(p + (i - 1) * stride)), little)
            col.data[done+i] = x
        end
    end
    # The destination bounds above also cover this freshly written slice.
    found = @inbounds _scan(col.data, done+1, done+rows)
    return sizeof(T), found
end

function _read_rows!(io, columns, nobs, stride, little)
    # Revisit each packed row once per column while the block is cache-hot.
    # Dispatch on storage once per column per block, never per cell.
    block = min(nobs, max(1, (128 * 1024) ÷ stride))
    bytes = Vector{UInt8}(undef, block * stride)
    hasmissing = fill(false, length(columns))
    done = 0
    while done < nobs
        rows = min(block, nobs - done)
        n = rows * stride
        readbytes!(io, bytes, n) == n || _dta_error("truncated observations")
        offset = 0
        for (j, col) in enumerate(columns)
            width, found = _unpack!(col, bytes, offset, stride, done, rows, little)
            hasmissing[j] |= found
            offset += width
        end
        done += rows
    end
    return hasmissing
end

function _read_dta114(io)
    filesize = stat(io).size
    filesize >= 109 || _dta_error("truncated header")
    release = read(io, UInt8)
    release == 114 || _dta_error("unsupported release $release (expected 114)")
    order = read(io, UInt8)
    order in (1, 2) || _dta_error("invalid byte order")
    little = order == 2
    read(io, UInt8) == 1 && read(io, UInt8) == 0 || _dta_error("invalid file header")
    nvar = Int(_ordered(read(io, Int16), little))
    nobs = Int(_ordered(read(io, Int32), little))
    nvar > 0 && nobs >= 0 || _dta_error("invalid dimensions")
    # 109-byte header, descriptors and variable labels, expansion terminator.
    # nvar is a positive Int16 so the descriptor size and stride fit even Int32.
    filesize >= 111 + 199 * nvar + 5 || _dta_error("truncated descriptors")
    label = _field(read!(io, Vector{UInt8}(undef, 81)), 1, 81)
    read!(io, Vector{UInt8}(undef, 18))[end] == 0 || _dta_error("invalid timestamp")

    codes = read!(io, Vector{UInt8}(undef, nvar))
    stride = 0
    for code in codes
        code >= 251 || _dta_error("unsupported storage type $code")
        stride += sizeof(DTA114_TYPES[code - 250])
    end
    data_size = Base.checked_mul(Int64(stride), nobs)
    data_size <= typemax(Int) || _dta_error("data too large for this platform")

    names = Symbol.(_fields(io, nvar, 33))
    index = Dict{Symbol,Int}()
    for (i, name) in enumerate(names)
        name == Symbol("") && _dta_error("empty variable name")
        haskey(index, name) && _dta_error("duplicate variable name $name")
        index[name] = i
    end
    _check_sort(io, nvar, little)
    formats = _fields(io, nvar, 49)
    _fields(io, nvar, 33) # Check value-label references but do not apply them.
    labels = _fields(io, nvar, 81)
    _skip_expansions(io, little, filesize - data_size)

    columns = Vector{StataNumericColumn}(undef, nvar)
    storage = Vector{Symbol}(undef, nvar)
    for (i, code) in enumerate(codes)
        j = code - 250
        storage[i] = DTA114_STORAGE[j]
        columns[i] = StataColumn(Vector{DTA114_TYPES[j]}(undef, nobs))
    end
    hasmissing = _read_rows!(io, columns, nobs, stride, little)
    return StataTable(nobs, little ? :little : :big, label, names, storage,
                      formats, labels, columns, hasmissing, index)
end

"""
    readstata(path) -> StataTable

Read a numeric Stata release 114 file in either byte order. Pass a string
or a local path object such as `FilePathsBase.Path` that supports
`open(f, path, "r"; lock=false)`.

Ordinary and tagged missing values become `missing`. Formats are retained
as metadata, not applied. String columns and other releases are unsupported.
"""
readstata(path) = open(_read_dta114, path, "r"; lock=false)
