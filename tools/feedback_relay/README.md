# Feedback relay (one-time setup, about 10 minutes)

The game posts feedback and crash reports here. The Worker opens a GitHub issue using a token
that only the Worker knows. Nothing secret is in the game.

1. Make a free Cloudflare account (cloudflare.com).
2. On GitHub: Settings > Developer settings > Personal access tokens > Fine-grained tokens >
   Generate. Repository access: only `untitled-jojo-game`. Permission: Issues = Read and write.
   Nothing else. Copy the token.
3. In the repo: create issue labels `feedback` and `crash` (optional; issues work without them).
4. On a computer with Node: `cd tools/feedback_relay`, then
   `npx wrangler login`, `npx wrangler deploy`, `npx wrangler secret put GITHUB_TOKEN` (paste the token).
5. Wrangler prints a `https://stand-game-feedback.<you>.workers.dev` URL. Put it in `RELAY_URL`
   in `autoload/crash_reporter.gd` (or tell Claude to), then make the next release.

If someone spams the URL, you get junk issues, nothing worse. Fix: delete the Worker or rotate the token.
The Worker caps size and rate (6/min per instance, a soft brake).
