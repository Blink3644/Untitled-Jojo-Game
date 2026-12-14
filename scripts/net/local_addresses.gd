class_name LocalAddresses
extends RefCounted
## Picks the address a friend should type to join this machine.
## Tailscale hands out IPv4 addresses in 100.64.0.0/10 (100.64.x.x to 100.127.x.x).


## The first Tailscale IPv4 address in the list, or "" if there is none.
static func tailscale_ip(addresses: PackedStringArray) -> String:
	for a: String in addresses:
		var o: PackedInt32Array = _octets(a)
		if o.size() == 4 and o[0] == 100 and o[1] >= 64 and o[1] <= 127:
			return a
	return ""


## The address to give friends: Tailscale first, then LAN, else "".
static func share_ip(addresses: PackedStringArray) -> String:
	var ts: String = tailscale_ip(addresses)
	return ts if not ts.is_empty() else lan_ip(addresses)


## The first private LAN IPv4 address (192.168/16, 10/8, 172.16/12), or "" if there is none.
static func lan_ip(addresses: PackedStringArray) -> String:
	for a: String in addresses:
		var o: PackedInt32Array = _octets(a)
		if o.size() != 4:
			continue
		if (o[0] == 192 and o[1] == 168) or o[0] == 10 or (o[0] == 172 and o[1] >= 16 and o[1] <= 31):
			return a
	return ""


## Four octets for a dotted IPv4 string, or an empty array for anything else (IPv6, junk).
static func _octets(address: String) -> PackedInt32Array:
	var parts: PackedStringArray = address.split(".")
	if parts.size() != 4:
		return PackedInt32Array()
	var out := PackedInt32Array()
	for p: String in parts:
		if not p.is_valid_int():
			return PackedInt32Array()
		var n: int = p.to_int()
		if n < 0 or n > 255:
			return PackedInt32Array()
		out.append(n)
	return out
