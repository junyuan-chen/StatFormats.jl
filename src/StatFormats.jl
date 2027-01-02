module StatFormats

import Tables

export readstata, StataTable

include("stata/table.jl")
include("stata/dta114.jl")

end # module StatFormats
