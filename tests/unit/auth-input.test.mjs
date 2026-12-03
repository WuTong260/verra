import { describe, it } from 'node:test';
import assert from 'node:assert/strict';

import { parseSignInInput } from '../../web/auth-input.js';

describe('parseSignInInput', () => {
  const code = '0123456789abcdef0123456789abcdef';

  it('extracts a one-time pairing link code from a full remote URL', () => {
    assert.deepEqual(
      parseSignInInput(`  https://example.workers.dev/app/#r=HostKey12345&l=${code}  `),
      { kind: 'link', value: code },
    );
  });

  it('extracts a link code from hash or parameter fragments', () => {
    assert.deepEqual(parseSignInInput(`#r=HostKey12345&l=${code.toUpperCase()}`), { kind: 'link', value: code });
    assert.deepEqual(parseSignInInput(`l=${code}`), { kind: 'link', value: code });
  });

  it('extracts a host token from a full token URL or fragment', () => {
    assert.deepEqual(parseSignInInput('https://host.local/#t=abc123token'), { kind: 'token', value: 'abc123token' });
    assert.deepEqual(parseSignInInput('#t=abc123token'), { kind: 'token', value: 'abc123token' });
  });

  it('passes bare tokens and bare 32-hex pairing codes through as token for host fallback', () => {
    assert.deepEqual(parseSignInInput(`  ${code}  `), { kind: 'token', value: code });
    assert.deepEqual(parseSignInInput('my-host-token'), { kind: 'token', value: 'my-host-token' });
  });

  it('returns null for blank input', () => {
    assert.equal(parseSignInInput('   '), null);
    assert.equal(parseSignInInput(''), null);
  });
});
