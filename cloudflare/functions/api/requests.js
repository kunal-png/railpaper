// POST /api/requests: a ticket from the website becomes a GitHub issue in the
// Railpaper repo (label "ticket"), so it arrives in the owner's GitHub
// notifications and email. Secret GITHUB_TOKEN: a fine-grained token with
// Issues read/write on that one repo, nothing else.
const REPO = 'kunal-png/railpaper';
const KINDS = new Set(['Destination', 'Feature']);

const gh = (env) => ({
  Authorization: `Bearer ${env.GITHUB_TOKEN}`, Accept: 'application/vnd.github+json',
  'User-Agent': 'railpaper-site', 'X-GitHub-Api-Version': '2022-11-28',
});
const json = (body, status = 200) => new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });
// plain text only: no markdown links, mentions or HTML from strangers
const clean = (s, max) => String(s ?? '').replace(/[\u0000-\u001f\u007f]/g, ' ').replace(/[<>\[\]@`]/g, '').replace(/\s+/g, ' ').trim().slice(0, max);

export async function onRequestPost({ request, env }) {
  if (!env.GITHUB_TOKEN) return json({ error: 'not configured' }, 503);
  const origin = request.headers.get('Origin');
  if (origin && new URL(origin).host !== new URL(request.url).host) return json({ error: 'forbidden' }, 403);
  if (Number(request.headers.get('Content-Length') || 0) > 2000) return json({ error: 'too large' }, 413);
  let body;
  try { body = await request.json(); } catch { return json({ error: 'bad request' }, 400); }
  const kind = KINDS.has(body?.kind) ? body.kind : null;
  const idea = clean(body?.idea, 140), name = clean(body?.name, 60);
  if (!kind || !idea) return json({ error: 'bad request' }, 400);

  // flood guard: at most 30 tickets an hour in total
  const since = new Date(Date.now() - 3600_000).toISOString();
  const recent = await fetch(`https://api.github.com/repos/${REPO}/issues?labels=ticket&state=all&since=${since}&per_page=31`, { headers: gh(env) });
  if (recent.ok && (await recent.json()).filter((i) => i.created_at >= since).length >= 30) return json({ error: 'busy' }, 429);

  const res = await fetch(`https://api.github.com/repos/${REPO}/issues`, {
    method: 'POST',
    headers: gh(env),
    body: JSON.stringify({
      title: `${kind === 'Destination' ? 'World' : 'Feature'}: ${idea.slice(0, 80)}`,
      body: `${idea}\n\n${name ? `From: ${name}\n` : ''}Sent from the website ticket booth.`,
      labels: ['ticket', kind === 'Destination' ? 'world' : 'feature'],
    }),
  });
  if (!res.ok) return json({ error: 'could not file' }, 502);
  const issue = await res.json();
  return json({ id: issue.number });
}

export const onRequest = () => json({ error: 'method not allowed' }, 405);
