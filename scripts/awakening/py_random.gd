class_name PyRandom
extends RefCounted
## Python's random.Random (MT19937) for integer seeds. The trait sim tools use it so a
## run replays the Python reference sim in docs/reference/trait_sim/ exactly.
## Use RandomNumberGenerator for gameplay randomness, not this.

const _N: int = 624
const _M: int = 397
const _MASK32: int = 0xFFFFFFFF
const _MATRIX_A: int = 0x9908b0df
const _UPPER: int = 0x80000000
const _LOWER: int = 0x7fffffff

var _mt: PackedInt64Array = PackedInt64Array()
var _index: int = _N


func _init(seed_value: int = 0) -> void:
	set_seed(seed_value)


## Same as Python's random.seed(n) for an int n.
func set_seed(seed_value: int) -> void:
	var key: Array[int] = []
	var rest: int = absi(seed_value)
	while rest > 0:
		key.append(rest & _MASK32)
		rest = rest >> 32
	if key.is_empty():
		key.append(0)
	_init_by_array(key)


## A uniform 32-bit integer (MT19937 genrand_uint32).
func next_uint32() -> int:
	if _index >= _N:
		_generate()
	var y: int = _mt[_index]
	_index += 1
	y ^= y >> 11
	y ^= (y << 7) & 0x9d2c5680
	y ^= (y << 15) & 0xefc60000
	y ^= y >> 18
	return y & _MASK32


## Python's getrandbits(k) for 1 <= k <= 32.
func getrandbits(k: int) -> int:
	assert(k >= 1 and k <= 32)
	return next_uint32() >> (32 - k)


## Python's _randbelow(n): uniform int in [0, n), by rejection sampling.
func randbelow(n: int) -> int:
	assert(n >= 1 and n <= 0xFFFFFFFF)
	var k: int = _bit_length(n)
	var r: int = getrandbits(k)
	while r >= n:
		r = getrandbits(k)
	return r


## Python's choice(seq) for an array of length n: returns the picked index.
func choice_index(n: int) -> int:
	return randbelow(n)


static func _bit_length(n: int) -> int:
	var bits: int = 0
	while n > 0:
		bits += 1
		n = n >> 1
	return bits


func _init_genrand(s: int) -> void:
	_mt.resize(_N)
	_mt[0] = s & _MASK32
	for i: int in range(1, _N):
		var prev: int = _mt[i - 1]
		_mt[i] = (1812433253 * (prev ^ (prev >> 30)) + i) & _MASK32
	_index = _N


func _init_by_array(key: Array[int]) -> void:
	_init_genrand(19650218)
	var i: int = 1
	var j: int = 0
	var k: int = maxi(_N, key.size())
	while k > 0:
		var prev: int = _mt[i - 1]
		_mt[i] = ((_mt[i] ^ ((prev ^ (prev >> 30)) * 1664525)) + key[j] + j) & _MASK32
		i += 1
		j += 1
		if i >= _N:
			_mt[0] = _mt[_N - 1]
			i = 1
		if j >= key.size():
			j = 0
		k -= 1
	k = _N - 1
	while k > 0:
		var prev: int = _mt[i - 1]
		_mt[i] = ((_mt[i] ^ ((prev ^ (prev >> 30)) * 1566083941)) - i) & _MASK32
		i += 1
		if i >= _N:
			_mt[0] = _mt[_N - 1]
			i = 1
		k -= 1
	_mt[0] = 0x80000000


func _generate() -> void:
	var y: int
	for kk: int in range(0, _N - _M):
		y = (_mt[kk] & _UPPER) | (_mt[kk + 1] & _LOWER)
		_mt[kk] = _mt[kk + _M] ^ (y >> 1) ^ (_MATRIX_A if (y & 1) else 0)
	for kk: int in range(_N - _M, _N - 1):
		y = (_mt[kk] & _UPPER) | (_mt[kk + 1] & _LOWER)
		_mt[kk] = _mt[kk + (_M - _N)] ^ (y >> 1) ^ (_MATRIX_A if (y & 1) else 0)
	y = (_mt[_N - 1] & _UPPER) | (_mt[0] & _LOWER)
	_mt[_N - 1] = _mt[_M - 1] ^ (y >> 1) ^ (_MATRIX_A if (y & 1) else 0)
	_index = 0
