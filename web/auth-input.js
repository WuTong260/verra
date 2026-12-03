/**
 * Parse a manual sign-in input from the `#auth` overlay.
 *
 * Accepts:
 * - A full pairing/magic URL (`https://...#r=...&l=<32hex>` or `?l=...`) → `{ kind: 'link', value }`
 * - A fragment/query containing `l=<32hex>` or `t=<token>`
 * - A bare pairing code or host access token → `{ kind: 'token', value }`
 *   (the host also redeems bare one-time pairing codes when they don't match the host token).
 */
export function parseSignInInput(raw) {
  const text = String(raw ?? '').trim();
  if (!text) return null;

  const extractFromParams = (params) => {
    const l = params.get('l')?.trim();
    if (l && /^[0-9a-f]{32}$/i.test(l)) return { kind: 'link', value: l.toLowerCase() };
    const t = params.get('t')?.trim();
    if (t) return { kind: 'token', value: t };
    return null;
  };

  if (/^https?:\/\//i.test(text)) {
    try {
      const u = new URL(text);
      const fromHash = extractFromParams(new URLSearchParams(u.hash.replace(/^#/, '')));
      if (fromHash) return fromHash;
      const fromQuery = extractFromParams(u.searchParams);
      if (fromQuery) return fromQuery;
    } catch {
      // Fall through to raw parsing.
    }
  }

  if (text.includes('=') && (text.startsWith('#') || text.startsWith('?') || text.startsWith('l=') || text.startsWith('t=') || text.includes('&'))) {
    const cleaned = text.replace(/^[#?]+/, '');
    const fromParams = extractFromParams(new URLSearchParams(cleaned));
    if (fromParams) return fromParams;
  }

  return { kind: 'token', value: text };
}
