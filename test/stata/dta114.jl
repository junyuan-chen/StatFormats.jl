using DataFrames, Tables

# Independent wire words, including the documented on-disk double minimum.
# No timestamp, unspecified padding or binary files from an external writer.
const bounds114 = [
    (0x81, 0x8001, 0x80000001, 0xfeffffff, 0xffefffffffffffff),
    (0xf3, 0x3039, 0xf8a432eb, 0xbfa00000, 0x3ff0000000000001),
    (0x00, 0x0000, 0x00000000, 0x80000000, 0x0000000000000000),
    (0x64, 0x7fe4, 0x7fffffe4, 0x7effffff, 0x7fdfffffffffffff),
]

function fixture114(little, rows; names=["b", "i", "l", "f", "d"],
                    codes=0xfb:0xff, expansions=[], pad=0x00)
    io = IOBuffer()
    word(x) = write(io, little ? htol(x) : hton(x))
    field(s, width) = write(io, s, 0x00, fill(pad, width - sizeof(s) - 1))
    write(io, 0x72, little ? 0x02 : 0x01, 0x01, 0x00)
    word(Int16(length(names)))
    word(Int32(length(rows)))
    field(" Numeric ", 81)
    write(io, zeros(UInt8, 18))
    for code in codes
        write(io, code)
    end
    for name in names
        field(name, 33)
    end
    word(Int16(1))
    word(Int16(0))
    write(io, fill(pad, 2 * (length(names) - 1)))
    for name in names
        field(name == "i" ? "%td" : "%9.0g", 49)
    end
    for name in names
        field(name == "b" ? "yesno" : "", 33)
    end
    for name in names
        field("Label: $name", 81)
    end
    for (kind, bytes) in expansions
        write(io, UInt8(kind))
        word(Int32(length(bytes)))
        write(io, bytes)
    end
    write(io, zeros(UInt8, 5))
    for row in rows, x in row
        word(x)
    end
    return take!(io)
end

function load114(bytes)
    mktempdir() do dir
        path = joinpath(dir, "test.dta")
        write(path, bytes)
        @inferred readstata(path)
    end
end

struct TestPath114
    filename::String
    handles::Vector{IOStream}
end

function Base.open(path::TestPath114, mode::AbstractString; lock)
    @test mode == "r" && lock === false
    io = open(path.filename, mode; lock)
    push!(path.handles, io)
    return io
end

@testset "Local path inputs" begin
    mktempdir() do dir
        filename = joinpath(dir, "numeric.dta")
        path = TestPath114(filename, IOStream[])
        @test_throws SystemError readstata(path)
        bytes = fixture114(true, bounds114)
        write(filename, bytes)
        expected = @inferred readstata(filename)
        for input in (SubString(filename), path)
            t = @inferred readstata(input)
            @test typeof(t) === typeof(expected) === StataTable
            @test t.names == expected.names
            @test isequal(t.columns, expected.columns)
        end
        @test !isopen(only(path.handles))
        write(filename, bytes[1:end-1])
        @test_throws ArgumentError readstata(path)
        @test length(path.handles) == 2 && !isopen(last(path.handles))
    end
end

function checkcolumns114(t, flags)
    @test t.hasmissing isa Vector{Bool}
    @test t.hasmissing == flags
    schema = Tables.schema(t)
    df = DataFrame(t)
    @test size(df) == size(t)
    @test propertynames(df) == schema.names == t.names
    for (j, T) in enumerate((Int8, Int16, Int32, Float32, Float64))
        raw = t.columns[j]
        @test raw isa StatFormats.StataColumn{T}
        U = flags[j] ? Union{Missing,T} : T
        col = Tables.getcolumn(t, j)
        @test col === (flags[j] ? raw : raw.data)
        @test col === Tables.getcolumn(t, t.names[j]) === Tables.getcolumn(t, U, j, t.names[j])
        @test schema.types[j] === eltype(col) === U
        @test df[!, j] isa Vector{U}
        @test !Base.mightalias(df[!, j], raw.data)
        @test isequal(df[!, j], col)
    end
    return df
end

function checknamedrows114(t, expected)
    R = NamedTuple{(:b, :i, :l, :f, :d), Tuple{map(eltype, expected)...}}
    rows = R[R(row) for row in zip(expected...)]
    it = Tables.namedtupleiterator(t)
    @test eltype(it) === R
    @test length(it) == length(rows)
    for result in (collect(it), Tables.rowtable(t))
        @test result isa Vector{R}
        @test isequal(result, rows)
    end
    @test Tuple(Tables.schema(t).types) == fieldtypes(R)
    for j in eachindex(expected)
        @test isequal(Tables.getcolumn(t, j), expected[j])
    end
end

@testset "Numeric values and metadata, little=$little" for little in (true, false)
    empty_table = load114(fixture114(little, []))
    @test size(empty_table) == (0, 5)
    checkcolumns114(empty_table, falses(5))

    t = load114(fixture114(little, bounds114; pad=0xff))
    @test t isa StataTable
    @test size(t) == (4, 5)
    @test t.byteorder == (little ? :little : :big)
    @test t.label == " Numeric "
    @test t.names == [:b, :i, :l, :f, :d]
    @test t.storage == [:byte, :int, :long, :float, :double]
    @test t.formats == ["%9.0g", "%td", "%9.0g", "%9.0g", "%9.0g"]
    @test t.labels == ["Label: $name" for name in "bilfd"]
    expected = (Int8[-127, -13, 0, 100], Int16[-32767, 12345, 0, 32740],
                Int32[-2147483647, -123456789, 0, 2147483620],
                Float32[-floatmax(Float32)/2, -1.25, -0.0, floatmax(Float32)/2],
                [-floatmax(Float64), nextfloat(1.0), 0.0, floatmax(Float64)/2])
    @test Tables.istable(t) && Tables.columnaccess(t)
    @test Tables.columns(t) === t
    @test Tables.columnnames(t) == t.names
    checkcolumns114(t, falses(5))
    checknamedrows114(empty_table, map(empty, expected))
    checknamedrows114(t, expected)
    for i in eachindex(t.names)
        col = Tables.getcolumn(t, i)
        @test isequal(col, expected[i])
        @test_throws BoundsError col[0]
        @test_throws BoundsError col[5]
    end
    @test_throws KeyError Tables.getcolumn(t, :unknown)
    @test_throws BoundsError Tables.getcolumn(t, 6)

    rows = copy(bounds114)
    for k in 0:26
        push!(rows, (101+k, 32741+k, 2147483621+k, 0x7f000000 + (k << 11),
                     0x7fe0000000000000 + (Int64(k) << 40)))
    end
    # Unnamed finite values between .a and .b, and beyond .z.
    push!(rows, (101, 32741, 2147483621, 0x7f000801, 0x7fe0010000000001),
                (127, 32767, 2147483647, 0x7f7fffff, 0x7fefffffffffffff))
    tagged = load114(fixture114(little, rows))
    checkcolumns114(tagged, trues(5))
    @test size(tagged) == (33, 5)
    @test typeof(Tables.schema(t)) === typeof(Tables.schema(tagged))
    for j in 1:5
        col = Tables.getcolumn(tagged, j)
        @test isequal(col[1:4], expected[j])
        @test all(ismissing, col[5:end])
        @test_throws BoundsError col[0]
    end
    @test ismissing(first(Iterators.drop(Tables.rows(tagged), 4)).b)
end

@testset "Lazy NamedTuple rows with late missings" begin
    rows = [bounds114[2], (0x65, 0x0002, 0x7fffffff, 0x80000000, 0x7fe0000000000000)]
    t = load114(fixture114(true, rows))
    checknamedrows114(t, (Union{Missing,Int8}[-13, missing], Int16[12345, 2],
                          Union{Missing,Int32}[-123456789, missing], Float32[-1.25, -0.0],
                          Union{Missing,Float64}[nextfloat(1.0), missing]))

    it = Tables.namedtupleiterator(t)
    row, state = iterate(it)
    @test typeof(row) === eltype(it)
    snapshot = Tables.rowtable(t)
    Tables.getcolumn(t, :i)[2] = 3
    @test first(iterate(it, state)).i === Int16(3)
    @test snapshot[2].i === Int16(2)
end

@testset "Wide NamedTuple conversion" for n in (1024, 1025)
    names = string.("x", 1:n)
    row = collect(Int16, 1:n)
    row[end] = 32741
    t = load114(fixture114(true, [row]; names, codes=fill(0xfc, n)))
    if n == 1024
        for result in (Tables.namedtupleiterator(t), Tables.rowtable(t))
            r = only(result)
            @test collect(keys(r)) == Symbol.(names)
            @test r.x101 === Int16(101)
            @test ismissing(r[end])
        end
    else
        @test_throws "Tables.rows" Tables.namedtupleiterator(t)
        @test_throws "Tables.rows" Tables.rowtable(t)
    end
    @test Tables.schema(t).names == Symbol.(names)
    @test Tables.getcolumn(t, 101) === t.columns[101].data
    @test ismissing(Tables.getcolumn(only(Tables.rows(t)), n))
    df = DataFrame(t)
    @test size(df) == (1, n)
    @test df.x101 !== Tables.getcolumn(t, 101)
    @test ismissing(df[1, end])
end

@testset "Missing flags across blocks, little=$little" for little in (true, false)
    # Two full blocks of 19-byte rows and a partial final block. Only the
    # first row has missing b/f, only the last has missing l/d, and i is clean.
    rows = fill(bounds114[3], 14001)
    rows[1] = (0x65, 0x0001, 0x00000000, 0x7f000801, 0x0000000000000000)
    rows[end] = (0x00, 0x0002, 0x7fffffff, 0x00000000, 0x7fefffffffffffff)
    t = load114(fixture114(little, rows))
    df = checkcolumns114(t, [true, false, true, true, true])
    for (j, positions) in enumerate(([1], Int[], [length(rows)], [1], [length(rows)]))
        @test findall(ismissing, Tables.getcolumn(t, j)) == positions
    end
    @test ismissing(t.columns[1][1]) && ismissing(t.columns[5][end])
    @test ismissing(first(Tables.rows(t)).f)
    @test ismissing(first(Iterators.drop(Tables.rows(t), length(rows)-1)).l)

    # Clean Tables columns alias storage. Default DataFrame copies do not.
    Tables.getcolumn(t, :i)[1] = 3
    @test t.columns[2][1] == 3 && df.i[1] == 1
    df.i[1] = 4
    @test t.columns[2][1] == 3
    @test_throws MethodError df.i[1] = missing
    allowmissing!(df, :i)
    df.i[1] = missing
    df.b[1] = 5
    df.b[2] = missing
    @test ismissing(df.i[1]) && t.columns[2][1] == 3
    @test ismissing(t.columns[1][1]) && t.columns[1][2] == 0
end

@testset "Invalid after missing, little=$little" for little in (true, false)
    rows = fill(bounds114[3], 14001)
    rows[1] = (0x65, 0x7fe5, 0x7fffffe5, 0x7f000801, 0x7fefffffffffffff)
    # One bad word in the same block or in the partial final block.
    for (j, word) in ((1, 0x80), (2, 0x8000), (3, 0x80000000),
                      (4, 0xff7fffff), (4, 0x7f800000), (4, 0x7fc00000),
                      (5, 0xfff0000000000000), (5, 0x7ff8000000000000))
        for i in (2, length(rows))
            rows[i] = Base.setindex(bounds114[3], word, j)
            @test_throws "out-of-range numeric value" load114(fixture114(little, rows))
            rows[i] = bounds114[3]
        end
    end
end

@testset "Schema changes and partial final block" begin
    a = load114(fixture114(false, []; names=["x"], codes=[0xfd]))
    @test size(a) == (0, 1)
    @test size(DataFrame(a)) == (0, 1)
    @test a.hasmissing == [false]
    @test Tables.getcolumn(a, 1) === a.columns[1].data
    @test Tables.schema(a).types == [Int32]
    rows = [(Float64(i), Int16(-i)) for i in 1:14001]
    b = load114(fixture114(true, rows; names=["label", "y"], codes=[0xff, 0xfc]))
    @test typeof(a) === typeof(b) === StataTable
    @test typeof(Tables.schema(a)) === typeof(Tables.schema(b))
    @test Tables.getcolumn(b, :label) == 1:14001
    @test Tables.getcolumn(b, :y) == -1:-1:-14001

    # Refuse inconsistent internal ranges before entering the packed load loop.
    col = b.columns[1]
    bytes = zeros(UInt8, 8)
    @test_throws ArgumentError StatFormats._unpack!(col, bytes, 1, 8, 0, 1, true)
    @test_throws ArgumentError StatFormats._unpack!(col, bytes, 0, 8, 0, 2, true)
    @test_throws ArgumentError StatFormats._unpack!(col, bytes, 0, 8, length(col), 1, true)
    @test_throws BoundsError StatFormats._scan(col.data, 0, 1)
    @test_throws BoundsError StatFormats._scan(col.data, 1, length(col)+1)
end

@testset "Expansion bounds, little=$little" for little in (true, false)
    characteristic = [0x62; zeros(UInt8, 32); 0x78; zeros(UInt8, 32); 0x00]
    expansions = [(1, characteristic), (2, UInt8[1, 2, 3]), (1, characteristic)]
    bytes = fixture114(little, bounds114; expansions)
    @test Tables.getcolumn(load114(bytes), :b) == [-127, -13, 0, 100]
    # All reported lengths are in file order, not host order.
    for n in (0, 66)
        @test_throws ArgumentError load114(fixture114(little, bounds114;
            expansions=[(1, zeros(UInt8, n))]))
    end
    for n in (-1, 1_000_000, 156)
        bad = copy(bytes)
        # 156 would swallow the following records and enter the data.
        bad[1108:1111] = reinterpret(UInt8, [little ? htol(Int32(n)) : hton(Int32(n))])
        @test_throws ArgumentError load114(bad)
    end
    bytes[end-76] = 0x01 # Last byte of the five-zero terminator
    @test_throws ArgumentError load114(bytes)
end

@testset "Malformed and unsupported files" begin
    base = fixture114(true, bounds114)
    @test length(base) == 1111 + 4 * 19
    for n in (0, 1, 108, 109, 279, 536, 1105, 1106, 1110, 1111, length(base)-1)
        @test_throws ArgumentError load114(base[1:n])
    end
    for (i, x) in ((1, 113), (1, 115), (2, 3), (3, 2), (4, 1),
                   (5, 0), (6, 255), (10, 128), (10, 127), (109, 1),
                   (110, 0), (110, 244), (110, 250), (115, 0), (148, 0x62),
                   (280, 6), (282, 1), (1108, 1))
        bad = copy(base)
        bad[i] = x
        @test_throws ArgumentError load114(bad)
    end
    for field in (11:91, 115:147, 292:340, 537:569, 702:782)
        bad = copy(base)
        bad[field] .= 0x41
        @test_throws ArgumentError load114(bad)
    end
    # Preserve legacy label bytes; no implicit transcoding.
    base[11] = 0xe9
    @test codeunits(load114(base).label)[1] == 0xe9
    for (code, x) in ((0xfb, 0x80), (0xfc, 0x8000), (0xfd, 0x80000000),
                      (0xfe, -floatmax(Float32)), (0xfe, Inf32), (0xfe, NaN32),
                      (0xff, Inf), (0xff, -Inf), (0xff, NaN))
        @test_throws ArgumentError load114(fixture114(false, [(x,)]; names=["x"], codes=[code]))
    end
end
