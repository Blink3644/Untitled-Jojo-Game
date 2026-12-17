# Online session recorder (netlogs)

Every online match records a per-tick network log on both sides, so a desync or a snap
can be read back exactly instead of recreated. Code: `scripts/net/net_recorder.gd`
(`Lobby.netlog`). Turn it off with `--no-netlog`. Solo and dummy-only play record nothing.

## Where the files go
`user://netlogs/<session>/` (on Windows `%APPDATA%\Godot\app_userdata\Untitled JoJo Game\netlogs\`):

- `host.log` or `client.log`: written on this PC.
- `host.received.log` or `client.received.log`: the other side's log, sent over the
  network once a second while playing (zstd, channel 3, apart from game traffic). The last
  second can be missing if the match ended abruptly; the sender's own file is complete.

Both PCs hold both halves, so whoever reports a bug has everything. The host makes the
session id (`YYYY-MM-DD_HH-MM-SS_xxxx`, its local time) and sends it to the client on join.
The newest 15 sessions are kept; a file stops at 96 MB (the host writes about 40 MB an hour).

## Reading them
The analysis script (`netlog_compare.py`) is a standalone tool kept outside the repo, in
Elijah's `Jojo Game\tools\netlog` folder. It lines the logs up by the client's input seq
and lists divergence, big corrections (with what the host decided and which fight fields
differed), input starvation, hitches, lag compensation and remote-view stalls, and can print
both logs merged on one clock around a moment (`--around SEQ`).

## Format (version 1)
Header lines start with `#` (`#key=value`: role, peer, other_peer, session, build,
fingerprint, sim_latency_ms, tick_rate, and the enum names `actions`, `results`,
`fight_fields`, so readers never hard-code them). Then one tab-separated record per line.
Every record starts with its type, `ms` (since this side started recording) and `tick`
(`Engine.get_physics_frames()`), except `N`.

| Type | Side | Fields after ms, tick |
|---|---|---|
| `S` | host | peer, seq, used, queue, x, y, z, vx, vy, vz, facing, action, frame, serial, hp, stamina, hamon. One per player per tick. `seq` = input just simulated (the client's numbering for the client's player). `used` = client inputs consumed this tick (0 = starved, 2+ = backlog catch-up), `queue` = still waiting. |
| `P` | client | seq, x, y, z, action, frame, serial, hp, input flags (NetCodec.FLAG_*), move x, move y, camera yaw, face. Own prediction after each input. |
| `C` | client | ack, replayed, diverge (prediction for the acked input vs host, -1 if unknown), error (correction the player sees), ex, ey, ez, host x, host z, host action, predicted action, differing fight fields (`name:predicted>host`). Only when the client rewinds. |
| `V` | client | peer, ack, x, y, z, action, frame, serial. A host state for another player arrived. |
| `L` | host | attacker, target, attacker action, rewind s, seen x, seen z, now x, now z, gap m, reached 0/1. Lag compensation per swing check. |
| `H` / `h` | host / client | Arena hit args: attacker, target, result, damage, hp, from_front, hitstop, swing key, zone (0 head, 1 chest, 2 gut: where it landed, MoveData.hit_zones), and on the host the move name. `h` = received on the client. |
| `N` | both | ms, tick, peer, round trip ms. |
| `F` | both | frames last second, physics ticks last second, process ms, physics ms. |
| `E` | both | free text: round, ko, clash, slow time, end. |

Lining up: client `P` seq N and host `S` (client's peer) seq N are the same input. Client `V`
ack N for the host's player matches host `S` (peer 1) seq N. Clocks differ per PC; the script
estimates the offset from input arrival and ping.
