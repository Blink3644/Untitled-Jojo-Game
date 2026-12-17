class_name AviWriter
extends RefCounted
## Writes JPEG frames into a Motion-JPEG .avi, the simplest video file every player opens
## (Windows Media Player, VLC, browsers via ffmpeg). No encoder needed: each frame is
## already a JPEG, the file only wraps them in a RIFF header and an index.
## Layout: RIFF 'AVI ' { LIST 'hdrl' { avih, LIST 'strl' { strh, strf } }, LIST 'movi' { 00dc... }, idx1 }

const AVIF_HASINDEX: int = 0x10
const AVIIF_KEYFRAME: int = 0x10


## Writes `frames` (JPEG bytes, all the same size) at `fps`. Returns OK or the file error.
static func write(path: String, frames: Array[PackedByteArray], width: int, height: int, fps: int) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	var biggest: int = 0
	for jpg: PackedByteArray in frames:
		biggest = maxi(biggest, jpg.size())
	var count: int = frames.size()

	f.store_buffer("RIFF".to_ascii_buffer())
	var riff_size_at: int = f.get_position()
	f.store_32(0)
	f.store_buffer("AVI ".to_ascii_buffer())

	# Header list: avih (56 bytes) + strl (strh 56 + strf 40) = 4 + 64 + 12 + 64 + 48.
	f.store_buffer("LIST".to_ascii_buffer())
	f.store_32(4 + (8 + 56) + (12 + (8 + 56) + (8 + 40)))
	f.store_buffer("hdrl".to_ascii_buffer())

	f.store_buffer("avih".to_ascii_buffer())
	f.store_32(56)
	f.store_32(int(1_000_000.0 / fps))  # microseconds per frame
	f.store_32(biggest * fps)  # max bytes per second
	f.store_32(0)  # padding granularity
	f.store_32(AVIF_HASINDEX)
	f.store_32(count)
	f.store_32(0)  # initial frames
	f.store_32(1)  # streams
	f.store_32(biggest)  # suggested buffer size
	f.store_32(width)
	f.store_32(height)
	for i: int in 4:
		f.store_32(0)

	f.store_buffer("LIST".to_ascii_buffer())
	f.store_32(4 + (8 + 56) + (8 + 40))
	f.store_buffer("strl".to_ascii_buffer())

	f.store_buffer("strh".to_ascii_buffer())
	f.store_32(56)
	f.store_buffer("vids".to_ascii_buffer())
	f.store_buffer("MJPG".to_ascii_buffer())
	f.store_32(0)  # flags
	f.store_16(0)  # priority
	f.store_16(0)  # language
	f.store_32(0)  # initial frames
	f.store_32(1)  # scale
	f.store_32(fps)  # rate: rate / scale = frames per second
	f.store_32(0)  # start
	f.store_32(count)  # length in frames
	f.store_32(biggest)
	f.store_32(0xFFFFFFFF)  # quality: default
	f.store_32(0)  # sample size: varies per frame
	f.store_16(0)
	f.store_16(0)
	f.store_16(width)
	f.store_16(height)

	f.store_buffer("strf".to_ascii_buffer())
	f.store_32(40)
	f.store_32(40)  # BITMAPINFOHEADER size
	f.store_32(width)
	f.store_32(height)
	f.store_16(1)  # planes
	f.store_16(24)  # bits per pixel
	f.store_buffer("MJPG".to_ascii_buffer())
	f.store_32(width * height * 3)
	for i: int in 4:
		f.store_32(0)

	f.store_buffer("LIST".to_ascii_buffer())
	var movi_size_at: int = f.get_position()
	f.store_32(0)
	var movi_at: int = f.get_position()
	f.store_buffer("movi".to_ascii_buffer())
	var offsets := PackedInt32Array()
	for jpg: PackedByteArray in frames:
		# idx1 offsets count from the 'movi' tag.
		offsets.append(f.get_position() - movi_at)
		f.store_buffer("00dc".to_ascii_buffer())
		f.store_32(jpg.size())
		f.store_buffer(jpg)
		if jpg.size() % 2 == 1:
			f.store_8(0)  # RIFF chunks are word aligned
	var movi_end: int = f.get_position()

	f.store_buffer("idx1".to_ascii_buffer())
	f.store_32(count * 16)
	for i: int in count:
		f.store_buffer("00dc".to_ascii_buffer())
		f.store_32(AVIIF_KEYFRAME)
		f.store_32(offsets[i])
		f.store_32(frames[i].size())
	var end: int = f.get_position()

	f.seek(movi_size_at)
	f.store_32(movi_end - movi_at)
	f.seek(riff_size_at)
	f.store_32(end - 8)
	var err: Error = f.get_error()
	f.close()
	return err if err != ERR_FILE_EOF else OK
