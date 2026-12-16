# Users badge Worker

Serves the public provider-count/status badge and status page from the public
provider registry. Providers disabled in `registry.json` (`enabledByDefault: false`)
are shown as `DISABLED` and excluded from the count and `view=all` badges.

## Mature registry discovery

Set the private/mature registry URL as a Worker secret:

```bash
pnpm dlx wrangler secret put MATURE_REGISTRY_URL --config worker/dango-users-badge/wrangler.jsonc
```

The Worker exposes it at `GET /mature-registry.json` as `{ "url": "..." }`
(404 until the secret is set). dango's off-by-default **Mature** registry entry
uses this endpoint (`MATURE_REGISTRY_DISCOVERY_URL` overrides it). See
`.env.example` for the variable shape.

Deploy from the repository root:

```bash
pnpm dlx wrangler deploy --config worker/dango-users-badge/wrangler.jsonc
```
