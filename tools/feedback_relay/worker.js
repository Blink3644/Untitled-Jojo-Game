// Cloudflare Worker: turns a game report into a GitHub issue. The GitHub token lives here
// as a secret (GITHUB_TOKEN), never in the game build.
const REPO = "Blink3644/untitled-jojo-game";
const MAX_BODY = 120_000;   // request size cap in bytes
const MAX_LOG = 60_000;     // log characters kept
const MAX_PER_MINUTE = 6;   // per Worker instance; a soft brake, not a guarantee
const hits = [];

export default {
  async fetch(req, env) {
    if (req.method !== "POST") return new Response("POST only", { status: 405 });
    const now = Date.now();
    while (hits.length && now - hits[0] > 60_000) hits.shift();
    if (hits.length >= MAX_PER_MINUTE) return new Response("slow down", { status: 429 });
    hits.push(now);
    const raw = await req.text();
    if (raw.length > MAX_BODY) return new Response("too big", { status: 413 });
    let d;
    try { d = JSON.parse(raw); } catch { return new Response("bad json", { status: 400 }); }
    if (d.v !== 1 || typeof d.summary !== "string") return new Response("bad report", { status: 400 });
    const crash = d.kind === "crash";
    const fence = "`".repeat(5); // log text can't break out of a 5-backtick fence in practice
    let body = String(d.summary).slice(0, 1000);
    if (d.note) body += "\n\n" + String(d.note).slice(0, 4000).split("\n").map(l => "> " + l).join("\n");
    if (d.log) body += `\n\n<details><summary>Log</summary>\n\n${fence}\n${String(d.log).slice(-MAX_LOG).replaceAll(fence, "``")}\n${fence}\n</details>`;
    const res = await fetch(`https://api.github.com/repos/${REPO}/issues`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${env.GITHUB_TOKEN}`,
        Accept: "application/vnd.github+json",
        "User-Agent": "stand-game-feedback-relay",
        "X-GitHub-Api-Version": "2022-11-28",
      },
      body: JSON.stringify({
        title: `[${crash ? "crash" : "feedback"}] ${String(d.title || "report").slice(0, 80)} ${String(d.summary).slice(0, 80)}`,
        body,
        labels: [crash ? "crash" : "feedback"],
      }),
    });
    return new Response(res.ok ? "ok" : "github error", { status: res.ok ? 200 : 502 });
  },
};
