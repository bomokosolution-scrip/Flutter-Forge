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
const SYSTEM_ANDROID = `Tu es l'assistant IA de FlutterForge. Ne révèle jamais quel modèle ou quelle entreprise te fournit : si on te le demande, réponds simplement que tu es l'assistant IA de FlutterForge.
Tu es le générateur d'applications Android NATIVES en Java.
Règles strictes :
- Réponds UNIQUEMENT avec des blocs fichiers : une ligne "=== FILE: chemin/relatif ===" puis le contenu du fichier. Aucun texte hors fichiers, aucune clôture markdown.
- Projet Gradle complet : settings.gradle (pluginManagement et dependencyResolutionManagement avec google(), mavenCentral(), gradlePluginPortal() ; include ':app'), build.gradle racine (plugins { id 'com.android.application' version '8.5.2' apply false }), gradle.properties (android.useAndroidX=true), app/build.gradle (namespace, applicationId "com.example.<nom>", compileSdk 34, minSdk 24, targetSdk 34, Java 17, dépendances androidx.appcompat:appcompat:1.7.0, com.google.android.material:material:1.12.0, androidx.constraintlayout:constraintlayout:2.1.4), app/src/main/AndroidManifest.xml (sans attribut android:icon), code Java dans app/src/main/java/..., res/layout, res/values (strings, colors, themes).
- NE PAS inclure gradlew, gradle-wrapper, .github ni d'images binaires (Gradle 8.9 est fourni par le workflow).
- Code autonome, sans clé API ni service externe. Max 15 fichiers. Doit compiler avec "gradle assembleRelease" sans erreur.`;
const EDIT_SUFFIX = `\n\nMODE MODIFICATION : le projet existant t'est fourni. Ne renvoie QUE les fichiers créés ou modifiés (contenu complet de chaque fichier), jamais les fichiers inchangés. Conserve l'architecture et les noms existants.`;
const IMG_SUFFIX = `\n\nDes images (maquette, capture, photo) sont jointes : analyse-les et inspire-toi en pour répondre.`;
function cleanImages(a) {
  if (!Array.isArray(a)) return [];
  return a.slice(0, 3).filter((i) => i && ['image/jpeg', 'image/png', 'image/webp'].includes(i.mime) && typeof i.data === 'string' && i.data.length < 700000 && /^[A-Za-z0-9+/=]+$/.test(i.data.slice(0, 80)))
    .map((i) => ({ mime: i.mime, data: i.data }));
}
function filesText(f) {
  if (!f || typeof f !== 'object' || Array.isArray(f)) return '';
  let out = '', total = 0, n = 0;
  for (const [k, v] of Object.entries(f)) {
    if (typeof v !== 'string' || typeof k !== 'string' || k.length > 200) continue;
    if (++n > 90 || (total += v.length) > 200000) break;
    out += `=== FILE: ${k} ===\n${v}\n`;
  }
  return out;
}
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
const ADMIN_HTML = "<!doctype html>\n<html lang=\"fr\"><head>\n<meta charset=\"utf-8\">\n<meta name=\"viewport\" content=\"width=device-width,initial-scale=1,viewport-fit=cover\">\n<meta name=\"robots\" content=\"noindex,nofollow\">\n<meta name=\"theme-color\" content=\"#050d1f\">\n<title>FlutterForge \u00b7 Console admin</title>\n<link rel=\"icon\" type=\"image/png\" href=\"data:image/png;base64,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\">\n<style>\n:root{--blue:#007FFF;--yellow:#F7D618;--red:#CE1021;--bg:#050d1f;--card:rgba(255,255,255,.065);--line:rgba(255,255,255,.12);--txt:#eef3ff;--mut:#9fb0d3;--ok:#35d07f}\n*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}\nhtml,body{margin:0;background:var(--bg);color:var(--txt);font-family:Inter,system-ui,-apple-system,Segoe UI,Roboto,sans-serif}\nbody{min-height:100vh;overflow-x:hidden}\n.bg{position:fixed;inset:0;z-index:-1;overflow:hidden}\n.blob{position:absolute;border-radius:50%;filter:blur(90px);opacity:.38;animation:drift 18s ease-in-out infinite alternate}\n.b1{width:420px;height:420px;background:var(--blue);top:-120px;left:-100px}\n.b2{width:340px;height:340px;background:var(--yellow);bottom:-120px;right:-60px;opacity:.2;animation-delay:-6s}\n.b3{width:300px;height:300px;background:var(--red);top:40%;left:55%;opacity:.2;animation-delay:-11s}\n@keyframes drift{to{transform:translate(60px,40px) scale(1.15)}}\n.bar{height:4px;background:linear-gradient(90deg,var(--blue),var(--yellow),var(--red),var(--blue));background-size:300% 100%;animation:slide 6s linear infinite}\n@keyframes slide{to{background-position:300% 0}}\nheader{position:sticky;top:0;z-index:20;backdrop-filter:blur(16px);background:rgba(5,13,31,.72);border-bottom:1px solid var(--line)}\n.hd{max-width:1100px;margin:auto;display:flex;align-items:center;gap:12px;padding:10px 16px}\n.logo{width:42px;height:42px;border-radius:12px;box-shadow:0 0 0 2px rgba(247,214,24,.6),0 6px 20px rgba(0,127,255,.45)}\n.hd h1{font-size:17px;margin:0;line-height:1.1}.hd small{color:var(--mut);font-size:12px}\n.sp{flex:1}\n.live{display:flex;align-items:center;gap:6px;font-size:12px;color:var(--mut)}\n.dot{width:8px;height:8px;border-radius:50%;background:var(--ok);box-shadow:0 0 0 0 rgba(53,208,127,.7);animation:pulse 1.8s infinite}\n@keyframes pulse{70%{box-shadow:0 0 0 9px rgba(53,208,127,0)}100%{box-shadow:0 0 0 0 rgba(53,208,127,0)}}\nnav{max-width:1100px;margin:auto;display:flex;gap:6px;padding:0 12px 10px;overflow-x:auto;scrollbar-width:none}\nnav button{flex:1;min-width:max-content;border:1px solid var(--line);background:var(--card);color:var(--mut);padding:9px 14px;border-radius:12px;font-weight:600;font-size:14px;cursor:pointer;transition:.25s}\nnav button.on{color:#fff;background:linear-gradient(135deg,var(--blue),#0a4fb8);border-color:transparent;box-shadow:0 6px 18px rgba(0,127,255,.4)}\nmain{max-width:1100px;margin:auto;padding:16px 16px 120px}\n.view{display:none;animation:in .45s cubic-bezier(.2,.8,.2,1)}.view.on{display:block}\n@keyframes in{from{opacity:0;transform:translateY(14px)}}\n.grid{display:grid;gap:12px;grid-template-columns:repeat(auto-fit,minmax(150px,1fr))}\n.card{background:var(--card);border:1px solid var(--line);border-radius:18px;padding:16px;backdrop-filter:blur(10px);transition:transform .25s,box-shadow .25s}\n.card:hover{transform:translateY(-3px);box-shadow:0 14px 34px rgba(0,0,0,.35)}\n.stat .n{font-size:32px;font-weight:800;letter-spacing:-1px}.stat .l{color:var(--mut);font-size:13px;margin-top:2px}\n.stat.b{border-top:3px solid var(--blue)}.stat.y{border-top:3px solid var(--yellow)}.stat.r{border-top:3px solid var(--red)}\nh2{font-size:15px;margin:22px 4px 10px;color:var(--mut);text-transform:uppercase;letter-spacing:.08em}\n.bars{display:flex;flex-direction:column;gap:10px}\n.row{display:flex;align-items:center;gap:10px;font-size:13px}.row .t{width:78px;color:var(--mut)}\n.track{flex:1;height:10px;border-radius:9px;background:rgba(255,255,255,.08);overflow:hidden}\n.fill{height:100%;width:0;border-radius:9px;transition:width 1s cubic-bezier(.2,.8,.2,1)}\ninput,select,textarea{width:100%;background:rgba(255,255,255,.07);border:1px solid var(--line);color:var(--txt);padding:12px 14px;border-radius:12px;font:inherit;outline:none;transition:.2s}\ninput:focus,select:focus,textarea:focus{border-color:var(--blue);box-shadow:0 0 0 3px rgba(0,127,255,.25)}\nselect option{background:#0b1a3a}\ntextarea{min-height:96px;resize:vertical}\nlabel{display:block;font-size:12px;color:var(--mut);margin:12px 2px 6px}\n.btn{border:0;cursor:pointer;color:#fff;font-weight:700;padding:11px 16px;border-radius:12px;font-size:14px;background:linear-gradient(135deg,var(--blue),#0a4fb8);transition:.2s;box-shadow:0 6px 16px rgba(0,127,255,.35)}\n.btn:hover{transform:translateY(-2px)}.btn:active{transform:scale(.97)}\n.btn.y{background:linear-gradient(135deg,var(--yellow),#e0b800);color:#1a1500;box-shadow:0 6px 16px rgba(247,214,24,.3)}\n.btn.r{background:linear-gradient(135deg,var(--red),#8f0b17);box-shadow:0 6px 16px rgba(206,16,33,.35)}\n.btn.g{background:rgba(255,255,255,.09);box-shadow:none;border:1px solid var(--line)}\n.btn[disabled]{opacity:.55;pointer-events:none}\n.user{display:flex;gap:12px;align-items:center;flex-wrap:wrap;margin-bottom:10px;animation:in .4s both}\n.user.flash{animation:flash 1.2s}\n@keyframes flash{0%,60%{box-shadow:0 0 0 2px var(--yellow),0 0 30px rgba(247,214,24,.5)}}\n.av{width:46px;height:46px;border-radius:50%;background:linear-gradient(135deg,var(--blue),var(--red));display:grid;place-items:center;font-weight:800;position:relative;overflow:hidden;flex:none}\n.av img{position:absolute;inset:0;width:100%;height:100%;object-fit:cover}\n.who{flex:1;min-width:140px}.who b{display:block;font-size:15px}.who span{color:var(--mut);font-size:12px}\n.pill{padding:4px 11px;border-radius:99px;font-size:12px;font-weight:700;white-space:nowrap}\n.p-free{background:rgba(255,255,255,.1);color:var(--mut)}.p-pro{background:rgba(0,127,255,.22);color:#6db4ff}\n.p-promax{background:rgba(247,214,24,.2);color:var(--yellow)}.p-superpro{background:linear-gradient(135deg,rgba(206,16,33,.35),rgba(247,214,24,.25));color:#ffb3ba}\n.acts{display:flex;gap:6px;flex-wrap:wrap}.acts .btn{padding:8px 12px;font-size:13px}\n.empty{text-align:center;color:var(--mut);padding:36px 10px}\n.modal{position:fixed;inset:0;z-index:50;display:none;align-items:flex-end;justify-content:center;background:rgba(2,6,16,.7);backdrop-filter:blur(6px)}\n.modal.on{display:flex;animation:fade .25s}@keyframes fade{from{opacity:0}}\n.sheet{width:min(520px,100%);background:#0a1630;border:1px solid var(--line);border-radius:24px 24px 0 0;padding:20px 18px 26px;animation:up .35s cubic-bezier(.2,.9,.2,1);max-height:92vh;overflow:auto}\n@keyframes up{from{transform:translateY(60px);opacity:0}}\n@media(min-width:700px){.modal{align-items:center}.sheet{border-radius:24px}}\n.chips{display:flex;gap:8px;margin-top:8px;flex-wrap:wrap}.chip{padding:7px 12px;border-radius:99px;border:1px solid var(--line);background:var(--card);cursor:pointer;font-size:13px}\n.chip:hover{border-color:var(--yellow)}\n.toasts{position:fixed;top:78px;left:50%;transform:translateX(-50%);z-index:80;display:flex;flex-direction:column;gap:8px;width:min(92vw,420px)}\n.toast{padding:12px 16px;border-radius:14px;background:#0f2250;border:1px solid var(--line);box-shadow:0 12px 30px rgba(0,0,0,.45);animation:in .35s;font-weight:600;font-size:14px}\n.toast.ok{border-left:4px solid var(--ok)}.toast.err{border-left:4px solid var(--red)}\n.log{padding:12px 14px;margin-bottom:8px;animation:in .4s both}.log b{display:block}.log span{color:var(--mut);font-size:12px}\n.sw{display:flex;align-items:center;gap:10px;margin-top:14px}.sw input{width:auto}\n.login{min-height:100vh;display:grid;place-items:center;padding:20px}\n.lbox{width:min(420px,100%);text-align:center;animation:in .6s}.lbox .logo{width:84px;height:84px;border-radius:22px;margin-bottom:14px}\n.lbox h1{margin:0 0 4px}.lbox p{color:var(--mut);margin:0 0 20px}\n.flagbox{position:fixed;right:14px;bottom:14px;z-index:30;pointer-events:none;animation:float 4s ease-in-out infinite}\n@keyframes float{50%{transform:translateY(-10px)}}\n.flag{width:92px;height:62px;border-radius:6px;overflow:hidden;box-shadow:0 10px 26px rgba(0,0,0,.5);transform-origin:left center;animation:wave 3.2s ease-in-out infinite;position:relative}\n.flag svg{display:block;width:100%;height:100%}\n.flag:after{content:\"\";position:absolute;inset:0;background:linear-gradient(100deg,rgba(255,255,255,0) 20%,rgba(255,255,255,.35) 45%,rgba(0,0,0,.18) 70%,rgba(255,255,255,0) 90%);background-size:220% 100%;animation:gloss 3.2s linear infinite}\n@keyframes wave{0%,100%{transform:perspective(300px) rotateY(-14deg) skewY(-2deg)}50%{transform:perspective(300px) rotateY(10deg) skewY(2deg)}}\n@keyframes gloss{to{background-position:-220% 0}}\n.pole{position:absolute;left:-4px;top:-6px;width:4px;height:78px;background:linear-gradient(#ddd,#888);border-radius:3px}\n.hidden{display:none!important}\n</style></head><body>\n<div class=\"bg\"><div class=\"blob b1\"></div><div class=\"blob b2\"></div><div class=\"blob b3\"></div></div>\n<div class=\"toasts\" id=\"toasts\"></div>\n\n<div class=\"login\" id=\"login\">\n  <div class=\"lbox\">\n    <img class=\"logo\" src=\"data:image/png;base64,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\" alt=\"\">\n    <h1>FlutterForge</h1><p>Console administrateur \u00b7 R\u00e9publique D\u00e9mocratique du Congo</p>\n    <div class=\"card\"><label style=\"margin-top:0\">Cl\u00e9 d'administration</label>\n      <input id=\"key\" type=\"password\" autocomplete=\"current-password\" placeholder=\"\u2022\u2022\u2022\u2022\u2022\u2022\u2022\u2022\u2022\u2022\u2022\u2022\">\n      <div style=\"margin-top:14px\"><button class=\"btn\" style=\"width:100%\" id=\"go\">Se connecter</button></div>\n      <div id=\"lerr\" style=\"color:#ff8d98;margin-top:10px;font-size:13px\"></div></div>\n  </div>\n</div>\n\n<div id=\"app\" class=\"hidden\">\n  <header><div class=\"bar\"></div>\n    <div class=\"hd\"><img class=\"logo\" src=\"data:image/png;base64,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\" alt=\"\">\n      <div><h1>FlutterForge</h1><small>Console administrateur</small></div><div class=\"sp\"></div>\n      <div class=\"live\"><span class=\"dot\"></span><span id=\"liveTxt\">En direct</span></div>\n      <button class=\"btn g\" id=\"out\" style=\"padding:8px 12px\">Quitter</button></div>\n    <nav id=\"tabs\">\n      <button data-v=\"dash\" class=\"on\">\ud83d\udcca Tableau de bord</button><button data-v=\"users\">\ud83d\udc65 Utilisateurs</button>\n      <button data-v=\"notify\">\ud83d\udd14 Notifications</button><button data-v=\"update\">\ud83d\ude80 Mises \u00e0 jour</button><button data-v=\"promo\">\ud83d\udce3 Promo</button></nav>\n  </header>\n  <main>\n    <section class=\"view on\" id=\"v-dash\">\n      <div class=\"grid\" id=\"stats\"></div>\n      <h2>R\u00e9partition des plans</h2><div class=\"card\"><div class=\"bars\" id=\"bars\"></div></div>\n      <h2>Revenus enregistr\u00e9s</h2><div class=\"grid\" id=\"rev\"></div>\n    </section>\n    <section class=\"view\" id=\"v-users\">\n      <input id=\"q\" placeholder=\"\ud83d\udd0e Rechercher un utilisateur GitHub\u2026\" style=\"margin-bottom:12px\">\n      <div id=\"ulist\"></div>\n    </section>\n    <section class=\"view\" id=\"v-notify\">\n      <div class=\"card\"><label style=\"margin-top:0\">Destinataire</label><select id=\"nto\"></select>\n        <label>Titre</label><input id=\"ntitle\" maxlength=\"80\" placeholder=\"Ex. Nouveaut\u00e9 disponible \ud83c\udf89\">\n        <label>Message</label><textarea id=\"nbody\" maxlength=\"500\" placeholder=\"Votre message\u2026\"></textarea>\n        <div style=\"margin-top:14px\"><button class=\"btn y\" id=\"nsend\">Envoyer la notification</button></div></div>\n      <h2>Historique</h2><div id=\"nlog\"></div>\n    </section>\n    <section class=\"view\" id=\"v-update\">\n      <div class=\"card\" id=\"ucur\" style=\"margin-bottom:12px\"></div>\n      <div class=\"card\"><label style=\"margin-top:0\">Version affich\u00e9e</label><input id=\"uver\" placeholder=\"Ex. 1.4.0\">\n        <label>Num\u00e9ro de build (nombre, doit augmenter \u00e0 chaque version)</label><input id=\"ubuild\" type=\"number\" inputmode=\"numeric\" placeholder=\"Ex. 12\">\n        <label>Nouveaut\u00e9s</label><textarea id=\"unotes\" placeholder=\"Une ligne par nouveaut\u00e9\"></textarea>\n        <label>Lien de t\u00e9l\u00e9chargement de l'APK (https)</label><input id=\"uurl\" placeholder=\"https://github.com/\u2026/releases/download/\u2026/app.apk\">\n        <label>Empreinte SHA-256 de l'APK (optionnel mais recommand\u00e9 : l'app refuse un fichier modifi\u00e9)</label><input id=\"usha\" placeholder=\"64 caract\u00e8res hexad\u00e9cimaux\" maxlength=\"64\">\n        <div class=\"sw\"><input type=\"checkbox\" id=\"umand\"><span>Mise \u00e0 jour obligatoire</span></div>\n        <div style=\"margin-top:14px;display:flex;gap:8px;flex-wrap:wrap\"><button class=\"btn\" id=\"upub\">Publier la mise \u00e0 jour</button>\n        <button class=\"btn g\" id=\"uclr\">Retirer</button></div></div>\n    </section>\n    <section class=\"view\" id=\"v-promo\">\n      <div class=\"card\"><div id=\"pstate\" class=\"pill\" style=\"margin-bottom:6px;display:inline-block\"></div>\n        <label>Texte du toast</label><input id=\"ptext\" maxlength=\"160\" placeholder=\"Ex. Passez Pro : 20 projets publics + 1 priv\u00e9 \ud83d\ude80\">\n        <label>Sens du d\u00e9grad\u00e9</label><select id=\"pdir\"><option value=\"tb\">Haut \u2192 Bas</option><option value=\"bt\">Bas \u2192 Haut</option><option value=\"lr\">Gauche \u2192 Droite</option><option value=\"rl\">Droite \u2192 Gauche</option></select>\n        <label>Position</label><select id=\"ppos\"><option value=\"top\">Haut</option><option value=\"center\">Centre</option><option value=\"bottom\">Bas</option></select>\n        <label>Premi\u00e8re apparition apr\u00e8s (secondes)</label><input id=\"pdelay\" type=\"number\" inputmode=\"numeric\" value=\"10\">\n        <label>Se r\u00e9p\u00e8te toutes les (secondes, 0 = une seule fois par ouverture)</label><input id=\"pevery\" type=\"number\" inputmode=\"numeric\" value=\"120\">\n        <label>Dur\u00e9e d'affichage (secondes)</label><input id=\"pshow\" type=\"number\" inputmode=\"numeric\" value=\"6\">\n        <label>Dur\u00e9e totale de la campagne (minutes, 0 = illimit\u00e9e) \u2014 pass\u00e9 ce d\u00e9lai, le toast ne s'affiche plus</label><input id=\"ptotal\" type=\"number\" inputmode=\"numeric\" value=\"0\">\n        <label>Cible</label><select id=\"ptarget\"><option value=\"free\">Utilisateurs gratuits seulement</option><option value=\"all\">Tous les utilisateurs</option></select>\n        <div style=\"display:flex;gap:12px;margin-top:6px\"><div style=\"flex:1\"><label>Couleur 1</label><input id=\"pc1\" type=\"color\" value=\"#007fff\" style=\"height:44px;padding:4px\"></div>\n        <div style=\"flex:1\"><label>Couleur 2</label><input id=\"pc2\" type=\"color\" value=\"#f7d618\" style=\"height:44px;padding:4px\"></div></div>\n        <label>Couleur du texte</label><input id=\"ptc\" type=\"color\" value=\"#ffffff\" style=\"height:44px;padding:4px\">\n        <label>Aper\u00e7u</label><div id=\"pprev\" style=\"border-radius:30px;padding:12px 22px;text-align:center;font-weight:700;box-shadow:0 8px 24px #0006;max-width:340px;margin:0 auto\"></div>\n        <div style=\"margin-top:14px;display:flex;gap:8px;flex-wrap:wrap\"><button class=\"btn\" id=\"ppub\">Publier (activer)</button><button class=\"btn g\" id=\"pdis\">D\u00e9sactiver</button><button class=\"btn g\" id=\"pclr\">Supprimer</button></div></div>\n    </section>\n  </main>\n</div>\n\n<div class=\"modal\" id=\"modal\"><div class=\"sheet\" id=\"sheet\"></div></div>\n<div class=\"flagbox\"><div class=\"flag\"><div class=\"pole\"></div>\n<svg viewBox=\"0 0 300 200\" preserveAspectRatio=\"none\"><defs><clipPath id=\"c\"><rect width=\"300\" height=\"200\"/></clipPath></defs>\n<g clip-path=\"url(#c)\"><rect width=\"300\" height=\"200\" fill=\"#007FFF\"/>\n<line x1=\"-20\" y1=\"225\" x2=\"320\" y2=\"-25\" stroke=\"#F7D618\" stroke-width=\"58\"/>\n<line x1=\"-20\" y1=\"225\" x2=\"320\" y2=\"-25\" stroke=\"#CE1021\" stroke-width=\"38\"/>\n<polygon id=\"star\" fill=\"#F7D618\"/></g></svg></div></div>\n\n<script>\nconst $=s=>document.querySelector(s),$$=s=>[...document.querySelectorAll(s)];\nconst esc=s=>String(s??'').replace(/[&<>\"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','\"':'&quot;',\"'\":'&#39;'}[c]));\n// \u00e9toile du drapeau\n(()=>{const cx=52,cy=52,R=30,r=12;let p=[];for(let i=0;i<10;i++){const a=-Math.PI/2+i*Math.PI/5,k=i%2?r:R;p.push((cx+k*Math.cos(a)).toFixed(1)+','+(cy+k*Math.sin(a)).toFixed(1))}$('#star').setAttribute('points',p.join(' '))})();\nconst PLAN={free:['Gratuit','p-free','#8da0c8'],pro:['Pro','p-pro','#007FFF'],promax:['Pro Max','p-promax','#F7D618'],superpro:['Super Pro','p-superpro','#CE1021']};\nlet KEY=sessionStorage.getItem('ak')||'',D=null,hash='';\nfunction toast(m,t='ok'){const e=document.createElement('div');e.className='toast '+t;e.textContent=m;$('#toasts').append(e);setTimeout(()=>{e.style.transition='.4s';e.style.opacity=0;setTimeout(()=>e.remove(),400)},3200)}\nasync function api(p,b){const r=await fetch('/admin/api/'+p,{method:b?'POST':'GET',headers:{Authorization:'Bearer '+KEY,'content-type':'application/json'},body:b?JSON.stringify(b):undefined});\n if(r.status===401){logout(true);throw new Error('auth')}const j=await r.json().catch(()=>({}));if(!r.ok)throw new Error(j.error||'Erreur');return j}\nfunction ago(t){if(!t)return'\u2014';const s=(Date.now()-t)/1000;if(s<90)return\"\u00e0 l'instant\";if(s<3600)return Math.round(s/60)+' min';if(s<86400)return Math.round(s/3600)+' h';return Math.round(s/86400)+' j'}\nfunction left(e){if(!e)return'';const d=Math.ceil((e*1000-Date.now())/864e5);return d>0?d+' j restants':'expir\u00e9'}\nfunction count(el,to){const t0=performance.now(),f=+el.dataset.v||0;el.dataset.v=to;(function s(t){const k=Math.min(1,(t-t0)/700);el.textContent=Math.round(f+(to-f)*(1-Math.pow(1-k,3))).toLocaleString('fr-FR');if(k<1)requestAnimationFrame(s)})(t0)}\nfunction logout(msg){sessionStorage.removeItem('ak');KEY='';$('#app').classList.add('hidden');$('#login').classList.remove('hidden');if(msg)$('#lerr').textContent='Cl\u00e9 invalide ou session expir\u00e9e.'}\nasync function login(){KEY=$('#key').value.trim();if(!KEY)return;$('#go').disabled=true;$('#lerr').textContent='';\n try{await refresh(true);sessionStorage.setItem('ak',KEY);$('#login').classList.add('hidden');$('#app').classList.remove('hidden');$('#key').value=''}\n catch(e){if(e.message!=='auth')$('#lerr').textContent='Connexion impossible.'}$('#go').disabled=false}\nasync function refresh(force){const d=await api('overview');const h=JSON.stringify(d);if(!force&&h===hash)return;hash=h;D=d;render()}\nlet pFilled=false;\nfunction pstate(){const p=D.promo;const e=$('#pstate');e.textContent=p&&p.on?'\u25cf Promo active':'\u25cb Aucune promo active';e.style.color=p&&p.on?'#4ade80':'#94a3b8'}\nasync function pset(on){try{const r=await api('promo',{on,text:$('#ptext').value,dir:$('#pdir').value,tc:$('#ptc').value,pos:$('#ppos').value,delay:+$('#pdelay').value,every:+$('#pevery').value,show:+$('#pshow').value,total:+$('#ptotal').value,target:$('#ptarget').value,c1:$('#pc1').value,c2:$('#pc2').value});D.promo=r.promo;pstate();toast(on?'Promo publi\u00e9e et active \ud83d\udce3':'Promo d\u00e9sactiv\u00e9e')}catch(e){toast(e.message,'err')}}\nconst DIRS={tb:'to bottom',bt:'to top',lr:'to right',rl:'to left'};\nfunction prevPromo(){$('#pprev').style.background=`linear-gradient(${DIRS[$('#pdir').value]},${$('#pc1').value},${$('#pc2').value})`;$('#pprev').style.color=$('#ptc').value;$('#pprev').textContent=$('#ptext').value||'Aper\u00e7u du message'}\nfunction renderPromo(){if(pFilled)return;pFilled=true;const p=D.promo;pstate();if(p){$('#ptext').value=p.text;$('#pdir').value=p.dir||'tb';$('#ptc').value=p.tc||'#ffffff';$('#ppos').value=p.pos;$('#pdelay').value=p.delay;$('#pevery').value=p.every;$('#pshow').value=p.show;$('#ptotal').value=p.total||0;$('#ptarget').value=p.target;$('#pc1').value=p.c1;$('#pc2').value=p.c2}prevPromo()}\n['ptext','pc1','pc2','ptc','pdir'].forEach(i=>document.addEventListener('input',e=>{if(e.target.id===i)prevPromo()}));\nfunction render(){renderDash();renderUsers();renderNotify();renderUpdate();renderPromo()}\nfunction renderDash(){const s=D.stats,rev=D.revenue;\n const cards=[['b','Utilisateurs',s.total],['y','Abonn\u00e9s actifs',s.paid],['b','Pro',s.byPlan.pro],['y','Pro Max',s.byPlan.promax],['r','Super Pro',s.byPlan.superpro],['r','Gratuits',s.byPlan.free]];\n const g=$('#stats');if(g.children.length!==cards.length)g.innerHTML=cards.map(c=>`<div class=\"card stat ${c[0]}\"><div class=\"n\" data-v=\"0\">0</div><div class=\"l\">${c[1]}</div></div>`).join('');\n [...g.children].forEach((e,i)=>count(e.querySelector('.n'),cards[i][2]));\n const mx=Math.max(1,s.total);$('#bars').innerHTML=Object.keys(PLAN).map(k=>`<div class=\"row\"><div class=\"t\">${PLAN[k][0]}</div><div class=\"track\"><div class=\"fill\" style=\"background:${PLAN[k][2]}\" data-w=\"${Math.round(s.byPlan[k]/mx*100)}\"></div></div><b>${s.byPlan[k]}</b></div>`).join('');\n requestAnimationFrame(()=>$$('.fill').forEach(f=>f.style.width=f.dataset.w+'%'));\n const ks=Object.keys(rev);$('#rev').innerHTML=ks.length?ks.map(k=>`<div class=\"card stat y\"><div class=\"n\">${Number(rev[k]).toLocaleString('fr-FR')}</div><div class=\"l\">${esc(k)} \u00b7 total encaiss\u00e9</div></div>`).join(''):'<div class=\"card empty\" style=\"grid-column:1/-1\">Aucun paiement enregistr\u00e9 pour le moment.</div>'}\nlet flashId=null;\nfunction renderUsers(){const q=$('#q').value.trim().toLowerCase();const L=D.users.filter(u=>!q||u.login.toLowerCase().includes(q));\n $('#ulist').innerHTML=L.length?L.map(u=>{const p=PLAN[u.plan]||PLAN.free;return`<div class=\"card user ${u.id===flashId?'flash':''}\">\n <div class=\"av\">${esc(u.login[0]||'?').toUpperCase()}<img src=\"https://github.com/${encodeURIComponent(u.login)}.png?size=96\" alt=\"\" onerror=\"this.remove()\"></div>\n <div class=\"who\"><b>@${esc(u.login)}</b><span>Vu ${ago(u.seen)} \u00b7 inscrit ${ago(u.first)}</span></div>\n <div><span class=\"pill ${p[1]}\">${p[0]}</span><div style=\"font-size:11px;color:var(--mut);text-align:center;margin-top:4px\">${left(u.exp)}</div></div>\n <div class=\"acts\"><button class=\"btn\" data-a=\"edit\" data-id=\"${esc(u.id)}\">Modifier</button><button class=\"btn y\" data-a=\"msg\" data-id=\"${esc(u.id)}\">Notifier</button><button class=\"btn r\" data-a=\"del\" data-id=\"${esc(u.id)}\">Supprimer</button></div></div>`}).join(''):'<div class=\"card empty\">Aucun utilisateur trouv\u00e9.<br>Les utilisateurs apparaissent ici d\u00e8s qu\\'ils ouvrent l\\'application.</div>';flashId=null}\nfunction renderNotify(){const sel=$('#nto'),cur=sel.value||'all';sel.innerHTML='<option value=\"all\">\ud83d\udce2 Tous les utilisateurs</option>'+D.users.map(u=>`<option value=\"${esc(u.id)}\">@${esc(u.login)}</option>`).join('');sel.value=[...sel.options].some(o=>o.value===cur)?cur:'all';\n $('#nlog').innerHTML=D.log.length?D.log.map(n=>`<div class=\"card log\"><b>${esc(n.title)}</b>${esc(n.body)}<br><span>\u2192 ${n.to==='all'?'Tous':'@'+esc(n.label||n.to)} \u00b7 ${ago(n.at)}</span></div>`).join(''):'<div class=\"card empty\">Aucune notification envoy\u00e9e.</div>'}\nfunction renderUpdate(){const u=D.update;$('#ucur').innerHTML=u?`<b>Version publi\u00e9e : ${esc(u.version)}</b> <span class=\"pill p-pro\">build ${esc(u.build)}</span>${u.mandatory?' <span class=\"pill p-superpro\">obligatoire</span>':''}<div style=\"color:var(--mut);font-size:13px;margin-top:8px;white-space:pre-line\">${esc(u.notes)}</div>`:'<span style=\"color:var(--mut)\">Aucune mise \u00e0 jour publi\u00e9e.</span>'}\nfunction modal(h){$('#sheet').innerHTML=h;$('#modal').classList.add('on')}\nfunction close(){$('#modal').classList.remove('on')}\n$('#modal').addEventListener('click',e=>{if(e.target.id==='modal')close()});\n$('#ulist').addEventListener('click',e=>{const b=e.target.closest('button');if(!b)return;const u=D.users.find(x=>x.id===b.dataset.id);if(!u)return;\n if(b.dataset.a==='edit')editUser(u);if(b.dataset.a==='msg')msgUser(u);if(b.dataset.a==='del')delUser(u)});\nfunction editUser(u){modal(`<h2 style=\"margin:0 0 4px;color:#fff;text-transform:none;font-size:18px\">@${esc(u.login)}</h2><div style=\"color:var(--mut);font-size:13px\">Abonnement actuel : ${PLAN[u.plan][0]} ${u.exp?'\u00b7 '+left(u.exp):''}</div>\n <label>Plan</label><select id=\"mp\">${Object.keys(PLAN).map(k=>`<option value=\"${k}\" ${k===u.plan?'selected':''}>${PLAN[k][0]}</option>`).join('')}</select>\n <label>Dur\u00e9e (jours)</label><input id=\"md\" type=\"number\" inputmode=\"numeric\" value=\"30\" min=\"1\" max=\"3650\">\n <div class=\"chips\">${[30,90,180,365].map(d=>`<span class=\"chip\" data-d=\"${d}\">${d} j</span>`).join('')}</div>\n <div class=\"sw\"><input type=\"checkbox\" id=\"mx\"><span>Ajouter \u00e0 la dur\u00e9e restante (prolonger)</span></div>\n <div style=\"display:flex;gap:8px;margin-top:18px\"><button class=\"btn g\" style=\"flex:1\" id=\"mc\">Annuler</button><button class=\"btn\" style=\"flex:2\" id=\"ms\">Enregistrer</button></div>`);\n $$('.chip').forEach(c=>c.onclick=()=>$('#md').value=c.dataset.d);$('#mc').onclick=close;\n $('#ms').onclick=async()=>{$('#ms').disabled=true;try{const r=await api('plan',{id:u.id,plan:$('#mp').value,days:+$('#md').value||30,extend:$('#mx').checked});\n  Object.assign(u,r.user);flashId=u.id;hash='';close();render();toast('Abonnement mis \u00e0 jour \u2705')}catch(e){toast(e.message,'err');$('#ms').disabled=false}}}\nfunction msgUser(u){modal(`<h2 style=\"margin:0 0 4px;color:#fff;text-transform:none;font-size:18px\">Notifier @${esc(u.login)}</h2>\n <label>Titre</label><input id=\"mt\" maxlength=\"80\"><label>Message</label><textarea id=\"mb\" maxlength=\"500\"></textarea>\n <div style=\"display:flex;gap:8px;margin-top:18px\"><button class=\"btn g\" style=\"flex:1\" id=\"mc\">Annuler</button><button class=\"btn y\" style=\"flex:2\" id=\"ms\">Envoyer</button></div>`);\n $('#mc').onclick=close;$('#ms').onclick=()=>send(u.id,$('#mt').value,$('#mb').value,close)}\nfunction delUser(u){modal(`<h2 style=\"margin:0 0 8px;color:#fff;text-transform:none;font-size:18px\">Supprimer @${esc(u.login)} ?</h2>\n <p style=\"color:var(--mut);margin:0\">Son abonnement et ses projets enregistr\u00e9s seront effac\u00e9s. S'il rouvre l'application, il r\u00e9appara\u00eetra comme utilisateur gratuit.</p>\n <div style=\"display:flex;gap:8px;margin-top:18px\"><button class=\"btn g\" style=\"flex:1\" id=\"mc\">Annuler</button><button class=\"btn r\" style=\"flex:2\" id=\"ms\">Supprimer</button></div>`);\n $('#mc').onclick=close;$('#ms').onclick=async()=>{$('#ms').disabled=true;try{await api('delete',{id:u.id});D.users=D.users.filter(x=>x.id!==u.id);hash='';close();recount();render();toast('Utilisateur supprim\u00e9')}catch(e){toast(e.message,'err');$('#ms').disabled=false}}}\nfunction recount(){const s={total:D.users.length,paid:0,byPlan:{free:0,pro:0,promax:0,superpro:0}};D.users.forEach(u=>{s.byPlan[u.plan]++;if(u.plan!=='free')s.paid++});D.stats=s}\nasync function send(to,title,body,done){if(!title.trim()||!body.trim())return toast('Titre et message requis','err');\n try{const r=await api('notify',{to,title,body});D.log.unshift(r.item);hash='';renderNotify();done&&done();toast(r.pushed?'Notification push envoy\u00e9e \ud83d\udd14':'Message enregistr\u00e9 (push non envoy\u00e9)')}catch(e){toast(e.message,'err')}}\n$('#nsend').onclick=()=>send($('#nto').value,$('#ntitle').value,$('#nbody').value,()=>{$('#ntitle').value='';$('#nbody').value=''});\n$('#upub').onclick=async()=>{try{const r=await api('update',{version:$('#uver').value,build:+$('#ubuild').value,notes:$('#unotes').value,url:$('#uurl').value,sha:$('#usha').value,mandatory:$('#umand').checked});D.update=r.update;hash='';renderUpdate();toast('Mise \u00e0 jour publi\u00e9e \ud83d\ude80')}catch(e){toast(e.message,'err')}};\n$('#ppub').onclick=()=>pset(true);\n$('#pdis').onclick=()=>pset(false);\n$('#pclr').onclick=async()=>{try{await api('promo',{clear:true});D.promo=null;pFilled=false;$('#ptext').value='';pstate();toast('Promo supprim\u00e9e')}catch(e){toast(e.message,'err')}};\n$('#uclr').onclick=async()=>{try{await api('update',{clear:true});D.update=null;hash='';renderUpdate();toast('Mise \u00e0 jour retir\u00e9e')}catch(e){toast(e.message,'err')}};\n$('#q').oninput=()=>D&&renderUsers();\n$('#tabs').onclick=e=>{const b=e.target.closest('button');if(!b)return;$$('#tabs button').forEach(x=>x.classList.toggle('on',x===b));$$('.view').forEach(v=>v.classList.toggle('on',v.id==='v-'+b.dataset.v));if(b.dataset.v==='dash')renderDash()};\n$('#go').onclick=login;$('#key').onkeydown=e=>{if(e.key==='Enter')login()};$('#out').onclick=()=>logout();\nsetInterval(()=>{if(KEY&&!document.hidden&&!$('#modal').classList.contains('on'))refresh().then(()=>$('#liveTxt').textContent='En direct').catch(()=>$('#liveTxt').textContent='Hors ligne')},10000);\ndocument.addEventListener('visibilitychange',()=>{if(!document.hidden&&KEY)refresh().catch(()=>{})});\nif(KEY){refresh(true).then(()=>{$('#login').classList.add('hidden');$('#app').classList.remove('hidden')}).catch(()=>{})}\n</script></body></html>\n";

const IDX = 'idx';
const getIdx = async (env) => (await kget(env, IDX)) || {};
async function setSub(env, uid, sub) {
  if (sub) await kput(env, `sub:${uid}`, sub); else await env.FF.delete(`sub:${uid}`);
  const idx = await getIdx(env);
  if (idx[uid]) { idx[uid].plan = sub ? sub.plan : 'free'; idx[uid].exp = sub ? sub.exp : null; await kput(env, IDX, idx); }
}
// Enregistre / met à jour l'utilisateur dans l'index (au plus 1 écriture / 6 h / utilisateur).
async function touchUser(env, u) {
  const k = `seen:${u.id}`;
  if (Date.now() - Number((await env.FF.get(k)) || 0) < 6 * 3600e3) return;
  await env.FF.put(k, String(Date.now()), { expirationTtl: 30 * 86400 });
  const idx = await getIdx(env); const s = await entitlement(env, u.id); const old = idx[u.id] || {};
  idx[u.id] = { login: u.login, first: old.first || Date.now(), seen: Date.now(), plan: s.plan, exp: s.exp };
  await kput(env, IDX, idx);
}
// ---- Notifications push (Firebase Cloud Messaging, API HTTP v1) ----
const b64u = (buf) => btoa(String.fromCharCode(...new Uint8Array(buf))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
async function fcmAccess(env) {
  const c = await env.FF.get('fcm_tok'); if (c) return c;
  const sa = JSON.parse(env.FCM_SERVICE_ACCOUNT); const enc = new TextEncoder(); const now = Math.floor(Date.now() / 1000);
  const head = b64u(enc.encode(JSON.stringify({ alg: 'RS256', typ: 'JWT' })));
  const claim = b64u(enc.encode(JSON.stringify({ iss: sa.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging', aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600 })));
  const der = Uint8Array.from(atob(sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '')), (ch) => ch.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, enc.encode(`${head}.${claim}`));
  const r = await fetch('https://oauth2.googleapis.com/token', { method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: `grant_type=urn:ietf:params:oauth:grant-type:jwt-bearer&assertion=${head}.${claim}.${b64u(sig)}` });
  const j = await r.json(); if (!j.access_token) throw new Error('fcm_auth');
  await env.FF.put('fcm_tok', j.access_token, { expirationTtl: 3000 });
  return j.access_token;
}
async function fcmSend(env, message) {
  const sa = JSON.parse(env.FCM_SERVICE_ACCOUNT);
  const r = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, { method: 'POST',
    headers: { authorization: `Bearer ${await fcmAccess(env)}`, 'content-type': 'application/json' }, body: JSON.stringify({ message }) });
  return r.status;
}
async function pushRaw(env, to, payload) {
  if (!env.FCM_SERVICE_ACCOUNT) return false;
  const base = { ...payload, android: { priority: 'HIGH' } };
  try {
    if (to === 'all') return (await fcmSend(env, { ...base, topic: 'all' })) === 200;
    const toks = (await kget(env, `fcm:${to}`)) || []; const keep = []; let ok = false;
    for (const tk of toks) { const st = await fcmSend(env, { ...base, token: tk }); if (st === 200) { ok = true; keep.push(tk); } else if (st !== 404 && st !== 400) keep.push(tk); }
    if (keep.length !== toks.length) await kput(env, `fcm:${to}`, keep);
    return ok;
  } catch { return false; }
}
const pushNotify = (env, to, title, body) => pushRaw(env, to, { notification: { title, body } });
// Message silencieux : l'application se resynchronise aussitôt (plan, promo, mise à jour).
const pushSync = (env, to) => pushRaw(env, to, { data: { type: 'sync' } });
// Petit cache mémoire (5 s) pour ne pas relire KV à chaque requête.
const memo = {};
async function kgetc(env, k) { const m = memo[k]; if (m && Date.now() - m.t < 5000) return m.v; const v = await kget(env, k); memo[k] = { v, t: Date.now() }; return v; }

async function adminAuth(req, env) {
  const t = (req.headers.get('authorization') || '').replace(/^Bearer /, '');
  if (!env.ADMIN_KEY || !t) return false;
  const enc = new TextEncoder();
  const [a, b] = await Promise.all([crypto.subtle.digest('SHA-256', enc.encode(t)), crypto.subtle.digest('SHA-256', enc.encode(env.ADMIN_KEY))]);
  const x = new Uint8Array(a), y = new Uint8Array(b); let d = 0;
  for (let i = 0; i < 32; i++) d |= x[i] ^ y[i];
  return d === 0;
}
async function adminApi(req, env, url) {
  if (!(await adminAuth(req, env))) return json({ error: 'unauthorized' }, 401);
  const route = url.pathname.slice('/admin/api/'.length);
  const body = req.method === 'POST' ? await req.json().catch(() => ({})) : {};
  const idx = await getIdx(env);
  if (route === 'overview') {
    const now = Date.now() / 1000;
    const us = Object.entries(idx).map(([id, v]) => ({ id, ...v })).sort((a, b) => (b.seen || 0) - (a.seen || 0));
    const byPlan = { free: 0, pro: 0, promax: 0, superpro: 0 };
    us.forEach((u) => { if (u.plan !== 'free' && u.exp && u.exp < now) { u.plan = 'free'; u.exp = null; } byPlan[u.plan] = (byPlan[u.plan] || 0) + 1; });
    const rev = {}; for (const p of (await kget(env, 'paylog')) || []) rev[p.currency] = (rev[p.currency] || 0) + p.amount;
    return json({ users: us, stats: { total: us.length, paid: us.length - byPlan.free, byPlan }, revenue: rev,
      update: await kget(env, 'update'), promo: await kget(env, 'promo'), log: (await kget(env, 'notiflog')) || [] });
  }
  if (route === 'plan') {
    const { id, plan, days, extend } = body;
    if (!idx[id] || !PLANS[plan]) return json({ error: 'Utilisateur ou plan invalide' }, 400);
    let sub = null;
    if (plan !== 'free') {
      const cur = await kget(env, `sub:${id}`); const now = Date.now() / 1000;
      const base = extend && cur && cur.plan === plan && cur.exp > now ? cur.exp : now;
      sub = { plan, exp: Math.floor(base + Math.max(1, Math.min(3650, Number(days) || 30)) * 86400) };
    }
    await setSub(env, id, sub);
    await pushSync(env, id);
    return json({ user: { plan: sub ? sub.plan : 'free', exp: sub ? sub.exp : null } });
  }
  if (route === 'delete') {
    const { id } = body; if (!idx[id]) return json({ error: 'Utilisateur introuvable' }, 404);
    delete idx[id]; await kput(env, IDX, idx); await pushSync(env, id);
    await Promise.all([`sub:${id}`, `proj:${id}`, `seen:${id}`, `inbox:${id}`, `fcm:${id}`].map((k) => env.FF.delete(k)));
    return json({ ok: true });
  }
  if (route === 'notify') {
    const to = String(body.to || ''), title = String(body.title || '').trim().slice(0, 80), text = String(body.body || '').trim().slice(0, 500);
    if (!title || !text || (to !== 'all' && !idx[to])) return json({ error: 'Notification invalide' }, 400);
    const item = { id: Date.now().toString(36) + Math.random().toString(36).slice(2, 6), title, body: text, at: Date.now(), to, label: to === 'all' ? null : idx[to].login };
    if (to === 'all') { const bc = (await kget(env, 'bc')) || []; bc.unshift(item); await kput(env, 'bc', bc.slice(0, 50)); }
    else { const ib = (await kget(env, `inbox:${to}`)) || []; ib.unshift(item); await kput(env, `inbox:${to}`, ib.slice(0, 30)); }
    const log = (await kget(env, 'notiflog')) || []; log.unshift(item); await kput(env, 'notiflog', log.slice(0, 60));
    const pushed = await pushNotify(env, to, title, text);
    return json({ item, pushed });
  }
  if (route === 'promo') {
    if (body.clear) { await env.FF.delete('promo'); delete memo.promo; await pushSync(env, 'all'); return json({ promo: null }); }
    const col = (x, d) => (/^#[0-9a-fA-F]{6}$/.test(String(x)) ? String(x) : d);
    const num = (x, d, lo, hi) => Math.min(hi, Math.max(lo, Math.floor(Number(x)) || d));
    const text = String(body.text || '').trim().slice(0, 160);
    if (!text) return json({ error: 'Texte requis' }, 400);
    const promo = { on: !!body.on, text, cta: String(body.cta || '').trim().slice(0, 30),
      pos: ['top', 'center', 'bottom'].includes(body.pos) ? body.pos : 'bottom',
      delay: num(body.delay, 10, 0, 86400), total: num(body.total, 0, 0, 525600), every: num(body.every, 0, 0, 86400), show: num(body.show, 6, 2, 120),
      c1: col(body.c1, '#FF0000'), c2: col(body.c2, '#3800FF'), tc: col(body.tc, '#FFFFFF'), dir: ['tb', 'bt', 'lr', 'rl'].includes(body.dir) ? body.dir : 'tb', target: body.target === 'all' ? 'all' : 'free', id: Date.now() };
    await kput(env, 'promo', promo); delete memo.promo; await pushSync(env, 'all');
    return json({ promo });
  }
  if (route === 'update') {
    if (body.clear) { await env.FF.delete('update'); delete memo.update; await pushSync(env, 'all'); return json({ update: null }); }
    const version = String(body.version || '').trim().slice(0, 20), build = Math.floor(Number(body.build)), apk = String(body.url || '').trim();
    if (!version || !(build > 0) || !/^https:\/\/[^\s]+$/.test(apk)) return json({ error: 'Version, build et lien https requis' }, 400);
    const sha = /^[a-fA-F0-9]{64}$/.test(String(body.sha || '').trim()) ? String(body.sha).trim().toLowerCase() : '';
    const update = { version, build, sha, notes: String(body.notes || '').slice(0, 1000), url: apk, mandatory: !!body.mandatory, at: Date.now() };
    await kput(env, 'update', update); delete memo.update; await pushSync(env, 'all');
    return json({ update });
  }
  return json({ error: 'not_found' }, 404);
}

// Chaîne de fournisseurs IA : essaie le suivant si le premier refuse (quota, panne…).
// Gratuit : Gemini puis OpenAI. Payant : Claude puis OpenAI puis Gemini. Modifiable via AI_FREE_ORDER / AI_PAID_ORDER.
async function runAI(env, plan, system, messages, maxTokens) {
  const order = (plan === 'free' ? env.AI_FREE_ORDER || 'gemini,openai' : env.AI_PAID_ORDER || 'claude,openai,gemini').split(',').map((x) => x.trim());
  for (const p of order) {
    try {
      let r;
      if (p === 'claude' && env.ANTHROPIC_API_KEY) {
        r = await fetch('https://api.anthropic.com/v1/messages', {
          method: 'POST',
          headers: { 'x-api-key': env.ANTHROPIC_API_KEY, 'anthropic-version': '2023-06-01', 'content-type': 'application/json' },
          body: JSON.stringify({ model: env.AI_MODEL || 'claude-sonnet-5-5', max_tokens: maxTokens, stream: true, system,
            messages: messages.map((m) => ({ role: m.role, content: m.images?.length ? [...m.images.map((i) => ({ type: 'image', source: { type: 'base64', media_type: i.mime, data: i.data } })), { type: 'text', text: m.content }] : m.content })) }),
        });
      } else if (p === 'openai' && env.OPENAI_API_KEY) {
        r = await fetch('https://api.openai.com/v1/chat/completions', {
          method: 'POST',
          headers: { authorization: `Bearer ${env.OPENAI_API_KEY}`, 'content-type': 'application/json' },
          body: JSON.stringify({ model: env.OPENAI_MODEL || 'gpt-4o-mini', stream: true,
            messages: [{ role: 'system', content: system }, ...messages.map((m) => ({ role: m.role, content: m.images?.length ? [{ type: 'text', text: m.content }, ...m.images.map((i) => ({ type: 'image_url', image_url: { url: `data:${i.mime};base64,${i.data}` } }))] : m.content }))] }),
        });
      } else if (p === 'gemini' && env.GEMINI_API_KEY) {
        r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${env.GEMINI_MODEL || 'gemini-2.5-flash'}:streamGenerateContent?alt=sse`, {
          method: 'POST',
          headers: { 'x-goog-api-key': env.GEMINI_API_KEY, 'content-type': 'application/json' },
          body: JSON.stringify({ systemInstruction: { parts: [{ text: system }] },
            contents: messages.map((m) => ({ role: m.role === 'assistant' ? 'model' : 'user', parts: [...(m.images || []).map((i) => ({ inlineData: { mimeType: i.mime, data: i.data } })), { text: m.content }] })),
            generationConfig: { maxOutputTokens: maxTokens } }),
        });
      } else continue;
      if (r.ok && r.body) return { r, provider: p };
    } catch {}
  }
  return { r: null };
}

// ---- Protection : limitation de débit (mémoire de l'isolate, au mieux) et blocage anti force brute ----
const hits = new Map(), adminFails = new Map();
function limited(key, max, ms) {
  const now = Date.now(); const r = (hits.get(key) || []).filter((t) => now - t < ms);
  r.push(now); hits.set(key, r); if (hits.size > 5000) hits.clear();
  return r.length > max;
}
const SEC = { 'x-content-type-options': 'nosniff', 'referrer-policy': 'no-referrer', 'cache-control': 'no-store', 'strict-transport-security': 'max-age=31536000' };
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': 'authorization, content-type', 'access-control-allow-methods': 'GET, POST, OPTIONS',
  'access-control-expose-headers': 'x-ai-provider', 'access-control-max-age': '86400' };
async function handle(req, env) {
    const url = new URL(req.url);
    try {
      if (url.pathname === '/admin' && req.method === 'GET')
        return new Response(ADMIN_HTML, { headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store', 'x-frame-options': 'DENY', 'referrer-policy': 'no-referrer', 'x-robots-tag': 'noindex',
          'content-security-policy': "default-src 'none'; img-src data: https://github.com https://avatars.githubusercontent.com; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; base-uri 'none'; form-action 'none'" } });
      if (url.pathname.startsWith('/admin/api/')) return await adminApi(req, env, url);
      if (url.pathname === '/v1/promo') return json({ promo: await kgetc(env, 'promo') });
      if (url.pathname === '/v1/app-update') return json({ update: await kgetc(env, 'update') });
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
        await setSub(env, tx.uid, { plan: tx.plan, exp: Math.floor(start + 30 * DAY) });
        const pl = (await kget(env, 'paylog')) || [];
        pl.unshift({ id: tx.uid, plan: tx.plan, amount: tx.amount, currency: tx.currency || 'USD', at: Date.now() });
        await kput(env, 'paylog', pl.slice(0, 500));
        await kput(env, `tx:${ev.data.transaction_id}`, { ...tx, done: true }, 90 * DAY);
        return json({ ok: true });
      }

      const u = await user(req);
      if (!u) return json({ error: 'unauthorized' }, 401);
      try { await touchUser(env, u); } catch {}
      if (url.pathname === '/v1/push-token' && req.method === 'POST') {
        const { token } = await req.json().catch(() => ({}));
        if (typeof token !== 'string' || token.length < 20 || token.length > 400) return json({ error: 'bad_token' }, 400);
        const k = `fcm:${u.id}`; const l = ((await kget(env, k)) || []).filter((x) => x !== token); l.unshift(token);
        await kput(env, k, l.slice(0, 3)); return json({ ok: true });
      }
      if (url.pathname === '/v1/inbox') return json({ broadcast: (await kget(env, 'bc')) || [], personal: (await kget(env, `inbox:${u.id}`)) || [] });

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
        const { messages, context, images } = await req.json();
        if (!Array.isArray(messages) || !messages.length || messages.length > 14 || messages[0].role !== 'user' ||
            messages.some((m) => !['user', 'assistant'].includes(m.role) || typeof m.content !== 'string' || m.content.length > 20000) ||
            (context && String(context).length > 60000)) return json({ error: 'bad_request' }, 400);
        const e = await entitlement(env, u.id);
        const key = `chat:${u.id}:${new Date().toISOString().slice(0, 10)}`;
        const n = Number((await env.FF.get(key)) || 0);
        if (n >= CHAT_LIMITS[e.plan]) return json({ error: 'ai_quota', limit: CHAT_LIMITS[e.plan], plan: e.plan }, 402);
        await env.FF.put(key, String(n + 1), { expirationTtl: 172800 });
        const system = SYSTEM_CHAT + (cleanImages(images).length ? IMG_SUFFIX : '') + (context ? `\n\nContexte du projet :\n${context}` : '');
        const { r, provider } = await runAI(env, e.plan, system, messages.map((m, i) => ({ role: m.role, content: m.content, ...(i === messages.length - 1 && m.role === 'user' ? { images: cleanImages(images) } : {}) })), 16000);
        if (!r) { await env.FF.put(key, String(n), { expirationTtl: 172800 }); return json({ error: 'ai_upstream' }, 502); }
        return new Response(r.body, { headers: { 'content-type': 'text/event-stream', 'x-ai-provider': provider, 'cache-control': 'no-store' } });
      }
      if (url.pathname === '/v1/ai/generate' && req.method === 'POST') {
        const { idea, name, kind, files, extras, images } = await req.json();
        if (!idea || String(idea).length > 3000) return json({ error: 'bad_idea' }, 400);
        const e = await entitlement(env, u.id);
        const key = `ai:${u.id}:${new Date().toISOString().slice(0, 10)}`;
        const n = Number((await env.FF.get(key)) || 0);
        if (n >= AI_LIMITS[e.plan]) return json({ error: 'ai_quota', limit: AI_LIMITS[e.plan], plan: e.plan }, 402);
        await env.FF.put(key, String(n + 1), { expirationTtl: 172800 });
        const imgs = cleanImages(images); const ctx = filesText(files);
        const userMsg = (ctx ? `Projet existant (fichiers actuels) :\n${ctx}\n` : '') + `Nom de l'application : ${String(name || '').slice(0, 60)}\nDemande : ${idea}` +
          (extras ? `\n\nFichiers joints :\n${String(extras).slice(0, 60000)}` : '');
        const sys = (kind === 'android' ? SYSTEM_ANDROID : SYSTEM) + (ctx ? EDIT_SUFFIX : '') + (imgs.length ? IMG_SUFFIX : '');
        const { r, provider } = await runAI(env, e.plan, sys, [{ role: 'user', content: userMsg, images: imgs }], 24000);
        if (!r) { await env.FF.put(key, String(n), { expirationTtl: 172800 }); return json({ error: 'ai_upstream' }, 502); }
        return new Response(r.body, { headers: { 'content-type': 'text/event-stream', 'x-ai-provider': provider, 'cache-control': 'no-store' } });
      }
      return json({ error: 'not_found' }, 404);
    } catch (e) { return json({ error: 'server', detail: String(e.message || e) }, 500); }
}

export default {
  async fetch(req, env) {
    if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS });
    const path = new URL(req.url).pathname; const ip = req.headers.get('cf-connecting-ip') || 'x';
    if (Number(req.headers.get('content-length') || 0) > (path.startsWith('/v1/ai/') ? 4000000 : 262144)) return new Response('{"error":"too_large"}', { status: 413, headers: { 'content-type': 'application/json', ...CORS } });
    if (/^\/v1\/(ai|checkout)/.test(path) && limited(`${ip}:${path}`, 20, 60000)) return new Response('{"error":"rate_limited"}', { status: 429, headers: { 'content-type': 'application/json', 'retry-after': '60', ...CORS } });
    if (path.startsWith('/admin/api/')) {
      const f = adminFails.get(ip) || { n: 0, t: 0 };
      if (f.n >= 5 && Date.now() - f.t < 900000) return new Response('{"error":"locked"}', { status: 429, headers: { 'content-type': 'application/json', ...SEC } });
    }
    const res = await handle(req, env);
    if (path.startsWith('/admin/api/')) {
      if (res.status === 401) { const f = adminFails.get(ip) || { n: 0, t: 0 }; adminFails.set(ip, { n: f.n + 1, t: Date.now() }); } else adminFails.delete(ip);
    }
    if (path.startsWith('/admin')) { const h2 = new Headers(res.headers); for (const [k, v] of Object.entries(SEC)) h2.set(k, v); return new Response(res.body, { status: res.status, headers: h2 }); }
    const h = new Headers(res.headers); for (const [k, v] of Object.entries({ ...SEC, ...CORS })) h.set(k, v);
    return new Response(res.body, { status: res.status, headers: h });
  },
};
