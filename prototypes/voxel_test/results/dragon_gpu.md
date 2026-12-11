# Dragon GPU run (2026-12-11)

Ryzen 5 7600X, Radeon RX 7900 XT (driver 32.0.32015.7029), 32 GB DDR5-6000, Windows 10 19045, Godot 4.8-stable console build, Vulkan 1.4, Forward+, windowed, VSync off.
Full JSON files stay on that PC in %APPDATA%\Godot\app_userdata\Voxel Tech Test (M1b)\ (gpu_a_vs10.json, gpu_b_vs05.json, gpu_host.json, gpu_client.json). Summary is in docs/tech-test.md.

| Run | Avg FPS (0 / 50 / 200 zombies) | Frame p99 ms | Frame max ms |
| --- | --- | --- | --- |
| A: 0.10 m | 1370.4 / 858.4 / 483.8 | 1.39 / 1.67 / 3.70 | 27.06 / 25.46 / 16.64 |
| B: 0.05 m world, 0.03 m hero | 605.3 / 427.6 / 306.7 | 10.08 / 13.33 / 13.33 | 38.86 / 35.33 / 44.95 |
| Host 0.10 m | 788.1 / 759.8 / 349.7 | 8.33 / 1.86 / 8.33 | 26.85 / 16.54 / 61.22 |
| Client 0.10 m (stages shifted: 50 / 200 / 200) | 825.8 / 772.3 / 420.7 | 8.33 / 2.78 / 8.33 | 16.56 / 16.51 / 61.21 |

Network at 200 zombies: host up 273.1 kbit/s, client down 278.4 kbit/s. Late join: 11 hits, 176 bytes, 27 ms replay. world_matches_host: true.
