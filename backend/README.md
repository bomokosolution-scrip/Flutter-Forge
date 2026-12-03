# Backend abonnements (Cloudflare Worker)
1. `cd backend && npx wrangler kv namespace create FF` → copier l'id dans wrangler.toml
2. `npx wrangler secret put AFFRISEND_PUBLIC_KEY` et `npx wrangler secret put AFFRISEND_SECRET_KEY`
3. `npx wrangler deploy` → URL du Worker = BILLING_URL
4. Build app : `--dart-define=BILLING_URL=https://flutterforge-billing.XXX.workers.dev`
5. Tester en sandbox, puis passer AFFRISEND_BASE en production + clés live.
