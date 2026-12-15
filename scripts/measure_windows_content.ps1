# Godot 4.3 appends a PCK followed by a little-endian uint64 size and GDPC.
function Measure-WindowsGameContent([string]$Path) {
    $limit = 90000000L
    $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($Path))
    try {
        $stream = $reader.BaseStream
        $raw = $stream.Length
        if ($raw -lt 16) { throw "Truncated EXE: $Path" }
        $stream.Position = $raw - 12
        $size = $reader.ReadInt64()
        $magic = 0x43504447 # GDPC
        if ($reader.ReadUInt32() -ne $magic -or $size -lt 4 -or $size -ge ($raw - 12)) {
            throw "Invalid embedded PCK footer: $Path"
        }
        $content = $size + 12
        $stream.Position = $raw - $content
        if ($reader.ReadUInt32() -ne $magic) { throw "Invalid embedded PCK header: $Path" }
        if ($content -gt $limit) {
            throw "Windows content exceeds hard limit: content_bytes=$content max_content_bytes=$limit"
        }
        [pscustomobject]@{
            raw_bytes = $raw
            engine_bytes = $raw - $content
            content_bytes = $content
            max_content_bytes = $limit
            headroom_bytes = $limit - $content
        }
    } finally {
        $reader.Dispose()
    }
}
