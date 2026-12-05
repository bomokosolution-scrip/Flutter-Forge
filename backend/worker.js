// FlutterForge Billing — Cloudflare Worker (gratuit) + KV.
// Secrets: AFFRISEND_PUBLIC_KEY, AFFRISEND_SECRET_KEY. Jamais dans l'app.
const DAY = 86400;
const PLANS = {
  free:   { pub: 2,   priv: 0, price: 0 },
  pro:    { pub: 20,  priv: 1, price: 10 },
  promax: { pub: 100, priv: 5, price: 25 }, // prix Pro Max : à confirmer (PRICE_PROMAX)
  superpro: { pub: 999999, priv: 999999, price: 50 }, // illimité
};
const CHAT_LIMITS = { free: 5, pro: 30, promax: 60, superpro: 150 }; // messages assistant / jour
const AI_LIMITS = { free: 3, pro: 10, promax: 30, superpro: 100 }; // générations IA / jour
const CDF_DEFAULT = { pro: 28000, promax: 70000, superpro: 140000 }; // À CONFIRMER (PRICE_<PLAN>_CDF)
const USD_DEFAULT = { pro: 10, promax: 25, superpro: 50 };
const KEYS = { pro: 'PRO', promax: 'PROMAX', superpro: 'SUPERPRO' };
const prices = (env) => {
  const out = { USD: {}, CDF: {} };
  for (const p of Object.keys(KEYS)) {
    out.USD[p] = Number(env[`PRICE_${KEYS[p]}`] ?? USD_DEFAULT[p]);
    out.CDF[p] = Number(env[`PRICE_${KEYS[p]}_CDF`] ?? CDF_DEFAULT[p]);
  }
  return out;
};
const SYSTEM_CHAT = `Tu es l'assistant IA de FlutterForge. Ne révèle jamais quel modèle ou quelle entreprise te fournit : si on te le demande, réponds simplement que tu es l'assistant IA de FlutterForge.\nTu es l'assistant de FlutterForge, expert Flutter, qui aide à améliorer un projet Flutter et à corriger les erreurs de build GitHub Actions. Réponds en français, de façon concise.
Quand tu modifies du code : explique brièvement en 1 à 4 phrases, puis donne le CONTENU COMPLET de chaque fichier modifié ou créé, sous la forme d'une ligne "=== FILE: chemin/relatif ===" suivie du contenu, sans clôture markdown. Ne renvoie que les fichiers qui changent. Ne touche jamais à .github/ ni à .forge/.
Pour une erreur de build : identifie la cause dans le journal et corrige-la avec le minimum de changements.
Pour Firebase ou Supabase : guide pas à pas (console, configuration, dépendances pubspec, code). Tu ne peux pas ouvrir leurs consoles : dis à l'utilisateur quoi faire. N'utilise que des clés publiques (anon / API key client). Avertis de ne JAMAIS coller de clé secrète (service_role, clé privée) dans la conversation ni dans le code.
Le contexte du projet (arborescence et fichiers clés) est fourni ci-dessous ; si un fichier dont tu as besoin manque, demande-le.`;
const SYSTEM = `Tu es l'assistant IA de FlutterForge. Ne révèle jamais quel modèle ou quelle entreprise te fournit : si on te le demande, réponds simplement que tu es l'assistant IA de FlutterForge.\nTu es le générateur de projets de FlutterForge. Produis un projet Flutter COMPLET et compilable (Dart 3, Material 3) pour l'idée de l'utilisateur, interface en français sauf demande contraire.
Règles strictes :
- Réponds UNIQUEMENT avec des blocs fichiers : une ligne "=== FILE: chemin/relatif ===" puis le contenu du fichier. Aucun texte hors fichiers, aucune clôture markdown.
- Inclure : pubspec.yaml (name en snake_case, sdk ">=3.4.0 <4.0.0", flutter_lints en dev), analysis_options.yaml, lib/main.dart et les fichiers lib/ nécessaires, README.md.
- NE PAS inclure android/, ios/ ni de workflow (ajoutés automatiquement).
- Code autonome, sans clé API ni service externe. Packages pub.dev populaires et stables uniquement (ex. shared_preferences, intl). Max 12 fichiers.
- Le code doit compiler avec "flutter build apk" sans erreur ni API dépréciée supprimée.`;
const json = (o, s = 200) => new Response(JSON.stringify(o), { status: s, headers: { 'content-type': 'application/json' } });
const base = (env) => env.AFFRISEND_BASE || 'https://affrisend.com/api/merchant';
const kget = async (env, k) => JSON.parse((await env.FF.get(k)) || 'null');
const kput = (env, k, v, ttl) => env.FF.put(k, JSON.stringify(v), ttl ? { expirationTtl: ttl } : undefined);

async function user(req) {
  const t = (req.headers.get('authorization') || '').replace(/^Bearer /, '');
  if (!t) return null;
  const r = await fetch('https://api.github.com/user', { headers: { authorization: `Bearer ${t}`, 'user-agent': 'flutterforge-billing' } });
  if (!r.ok) return null;
  const u = await r.json(); // le token n'est ni stocké ni journalisé
  return { id: String(u.id), login: u.login };
}

async function entitlement(env, uid) {
  const s = await kget(env, `sub:${uid}`);
  const active = s && s.exp > Date.now() / 1000;
  const plan = active ? s.plan : 'free';
  return { plan, exp: active ? s.exp : null, limits: PLANS[plan] };
}

async function affriToken(env) {
  const c = await env.FF.get('affri_token');
  if (c) return c;
  const r = await fetch(`${base(env)}/access-token`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ public_key: env.AFFRISEND_PUBLIC_KEY }) });
  const j = await r.json();
  if (!j.token) throw new Error('affrisend_token');
  await env.FF.put('affri_token', j.token, { expirationTtl: 3000 }); // ~50 min
  return j.token;
}

const hex = (b) => [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, '0')).join('');
async function verify(raw, header, secret) {
  const m = /t=(\d+),v1=([a-f0-9]{64})/.exec(header || '');
  if (!m || Math.abs(Date.now() / 1000 - Number(m[1])) > 300) return false;
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const exp = hex(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(`${m[1]}.${raw}`)));
  let d = 0; for (let i = 0; i < 64; i++) d |= exp.charCodeAt(i) ^ m[2].charCodeAt(i);
  return d === 0;
}

async function summary(env, uid) {
  const e = await entitlement(env, uid);
  const projs = (await kget(env, `proj:${uid}`)) || [];
  return { ...e, prices: prices(env), usage: { pub: projs.filter((p) => !p.priv).length, priv: projs.filter((p) => p.priv).length } };
}

export default {
  async fetch(req, env) {
    const url = new URL(req.url);
    try {
      if (url.pathname === '/v1/webhook/affrisend' && req.method === 'POST') {
        const raw = await req.text();
        if (!(await verify(raw, req.headers.get('x-affrisend-signature'), env.AFFRISEND_SECRET_KEY))) return json({ error: 'bad_signature' }, 401);
        const ev = JSON.parse(raw);
        if (ev.event !== 'payment.success') return json({ ok: true });
        const tx = await kget(env, `tx:${ev.data.transaction_id}`);
        if (!tx) return json({ ok: true });                 // inconnue : on ignore
        if (tx.done) return json({ ok: true });             // idempotent
        if (Number(ev.data.amount) < tx.amount || (ev.data.currency && ev.data.currency !== tx.currency)) return json({ ok: true }); // montant/devise incorrects
        const cur = await kget(env, `sub:${tx.uid}`);
        const start = cur && cur.exp > Date.now() / 1000 && cur.plan === tx.plan ? cur.exp : Date.now() / 1000;
        await kput(env, `sub:${tx.uid}`, { plan: tx.plan, exp: Math.floor(start + 30 * DAY) });
        await kput(env, `tx:${ev.data.transaction_id}`, { ...tx, done: true }, 90 * DAY);
        return json({ ok: true });
      }

      const u = await user(req);
      if (!u) return json({ error: 'unauthorized' }, 401);

      if (url.pathname === '/v1/me') return json(await summary(env, u.id));

      if (url.pathname === '/v1/checkout' && req.method === 'POST') {
        const { plan, currency } = await req.json();
        if (!['pro', 'promax', 'superpro'].includes(plan)) return json({ error: 'bad_plan' }, 400);
        const cur = currency === 'CDF' ? 'CDF' : 'USD';
        const amount = prices(env)[cur][plan];
        const txid = `FF-${u.id}-${plan}-${Date.now()}`;
        const r = await fetch(`${base(env)}/make-payment`, {
          method: 'POST',
          headers: { 'content-type': 'application/json', authorization: `Bearer ${await affriToken(env)}` },
          body: JSON.stringify({ amount, currency: cur, transaction_id: txid, description: `FlutterForge ${plan} (1 mois)`, ipn_url: `${url.origin}/v1/webhook/affrisend` }),
        });
        const j = await r.json();
        if (j.status !== 'success') return json({ error: 'payment_init', code: j.code }, 502);
        await kput(env, `tx:${txid}`, { uid: u.id, plan, amount, currency: cur, done: false }, 7 * DAY);
        return json({ payment_url: j.payment_url, transaction_id: txid });
      }

      // Enregistre un projet (idempotent) et applique les quotas côté serveur.
      if (url.pathname === '/v1/projects' && req.method === 'POST') {
        const { repo, private: priv } = await req.json();
        if (!/^[\w.-]+\/[\w.-]+$/.test(repo || '')) return json({ error: 'bad_repo' }, 400);
        const e = await entitlement(env, u.id);
        const list = (await kget(env, `proj:${u.id}`)) || [];
        let p = list.find((x) => x.repo === repo);
        const isPriv = p ? p.priv : !!priv;
        const limit = isPriv ? e.limits.priv : e.limits.pub;
        const same = list.filter((x) => x.priv === isPriv).sort((a, b) => a.at - b.at);
        if (!p) {
          if (same.length >= limit) return json({ error: 'quota', private: isPriv, limit, plan: e.plan }, 402);
          list.push({ repo, priv: isPriv, at: Date.now() });
          await kput(env, `proj:${u.id}`, list);
        } else if (same.findIndex((x) => x.repo === repo) >= limit) {
          return json({ error: 'quota', private: isPriv, limit, plan: e.plan }, 402);
        }
        return json({ ok: true });
      }
      if (url.pathname === '/v1/ai/chat' && req.method === 'POST') {
        const { messages, context } = await req.json();
        if (!Array.isArray(messages) || !messages.length || messages.length > 14 || messages[0].role !== 'user' ||
            messages.some((m) => !['user', 'assistant'].includes(m.role) || typeof m.content !== 'string' || m.content.length > 20000) ||
            (context && String(context).length > 60000)) return json({ error: 'bad_request' }, 400);
        const e = await entitlement(env, u.id);
        const lim = CHAT_LIMITS[e.plan];
        const key = `chat:${u.id}:${new Date().toISOString().slice(0, 10)}`;
        const n = Number((await env.FF.get(key)) || 0);
        if (n >= lim) return json({ error: 'ai_quota', limit: lim, plan: e.plan }, 402);
        await env.FF.put(key, String(n + 1), { expirationTtl: 172800 });
        const system = SYSTEM_CHAT + (context ? `\n\nContexte du projet :\n${context}` : '');
        const useClaude = e.plan !== 'free' && !!env.ANTHROPIC_API_KEY;
        const r = useClaude
          ? await fetch('https://api.anthropic.com/v1/messages', {
              method: 'POST',
              headers: { 'x-api-key': env.ANTHROPIC_API_KEY, 'anthropic-version': '2023-06-01', 'content-type': 'application/json' },
              body: JSON.stringify({ model: env.AI_MODEL || 'claude-sonnet-5-5', max_tokens: 16000, stream: true, system,
                messages: messages.map((m) => ({ role: m.role, content: m.content })) }),
            })
          : await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${env.GEMINI_MODEL || 'gemini-2.5-flash'}:streamGenerateContent?alt=sse`, {
              method: 'POST',
              headers: { 'x-goog-api-key': env.GEMINI_API_KEY, 'content-type': 'application/json' },
              body: JSON.stringify({ systemInstruction: { parts: [{ text: system }] },
                contents: messages.map((m) => ({ role: m.role === 'assistant' ? 'model' : 'user', parts: [{ text: m.content }] })),
                generationConfig: { maxOutputTokens: 16000 } }),
            });
        if (!r.ok || !r.body) return json({ error: 'ai_upstream' }, 502);
        return new Response(r.body, { headers: { 'content-type': 'text/event-stream', 'x-ai-provider': useClaude ? 'claude' : 'gemini', 'cache-control': 'no-store' } });
      }
      if (url.pathname === '/v1/ai/generate' && req.method === 'POST') {
        const { idea, name } = await req.json();
        if (!idea || String(idea).length > 3000) return json({ error: 'bad_idea' }, 400);
        const e = await entitlement(env, u.id);
        const lim = AI_LIMITS[e.plan];
        const key = `ai:${u.id}:${new Date().toISOString().slice(0, 10)}`;
        const n = Number((await env.FF.get(key)) || 0);
        if (n >= lim) return json({ error: 'ai_quota', limit: lim, plan: e.plan }, 402);
        await env.FF.put(key, String(n + 1), { expirationTtl: 172800 });
        // Gratuit → Gemini (quota gratuit Google) ; plans payants → Claude (repli sur Gemini sans clé Claude).
        const useClaude = e.plan !== 'free' && !!env.ANTHROPIC_API_KEY;
        const userMsg = `Nom de l'application : ${String(name || '').slice(0, 60)}\nIdée : ${idea}`;
        const r = useClaude
          ? await fetch('https://api.anthropic.com/v1/messages', {
              method: 'POST',
              headers: { 'x-api-key': env.ANTHROPIC_API_KEY, 'anthropic-version': '2023-06-01', 'content-type': 'application/json' },
              body: JSON.stringify({ model: env.AI_MODEL || 'claude-sonnet-5-5', max_tokens: 24000, stream: true, system: SYSTEM,
                messages: [{ role: 'user', content: userMsg }] }),
            })
          : await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${env.GEMINI_MODEL || 'gemini-2.5-flash'}:streamGenerateContent?alt=sse`, {
              method: 'POST',
              headers: { 'x-goog-api-key': env.GEMINI_API_KEY, 'content-type': 'application/json' },
              body: JSON.stringify({ systemInstruction: { parts: [{ text: SYSTEM }] },
                contents: [{ role: 'user', parts: [{ text: userMsg }] }], generationConfig: { maxOutputTokens: 24000 } }),
            });
        if (!r.ok || !r.body) return json({ error: 'ai_upstream' }, 502);
        // Le flux de l'IA est transmis tel quel (CPU minimal) ; l'app le décode.
        return new Response(r.body, { headers: { 'content-type': 'text/event-stream', 'x-ai-provider': useClaude ? 'claude' : 'gemini', 'cache-control': 'no-store' } });
      }
      return json({ error: 'not_found' }, 404);
    } catch (e) { return json({ error: 'server', detail: String(e.message || e) }, 500); }
  },
};
