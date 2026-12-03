// Zero-dependency ISO/IEC 18004 QR Code encoder (Byte mode, ECC Level M, Versions 1..14) -> SVG.
// Designed for Verra pairing URLs (typically 120..220 UTF-8 bytes) with full mask evaluation.

const GF_EXP = new Uint8Array(512);
const GF_LOG = new Uint8Array(256);
{
  let x = 1;
  for (let i = 0; i < 255; i++) {
    GF_EXP[i] = x;
    GF_LOG[x] = i;
    x <<= 1;
    if (x & 0x100) x ^= 0x11d;
  }
  for (let i = 255; i < 512; i++) GF_EXP[i] = GF_EXP[i - 255];
}

function gfMul(a, b) {
  if (a === 0 || b === 0) return 0;
  return GF_EXP[GF_LOG[a] + GF_LOG[b]];
}

function rsGeneratorPoly(degree) {
  let poly = [1];
  for (let i = 0; i < degree; i++) {
    const next = new Array(poly.length + 1).fill(0);
    const factor = GF_EXP[i];
    for (let j = 0; j < poly.length; j++) {
      next[j] ^= poly[j];
      next[j + 1] ^= gfMul(poly[j], factor);
    }
    poly = next;
  }
  return poly;
}

function rsRemainder(data, ecCount) {
  const gen = rsGeneratorPoly(ecCount);
  const res = new Uint8Array(ecCount);
  for (const byte of data) {
    const factor = byte ^ res[0];
    res.copyWithin(0, 1);
    res[ecCount - 1] = 0;
    for (let i = 0; i < ecCount; i++) {
      res[i] ^= gfMul(gen[i + 1], factor);
    }
  }
  return res;
}

// Level M table for Versions 1..14:
// [version, totalDataCodewords, ecPerBlock, g1Blocks, g1Data, g2Blocks, g2Data, alignPositions]
const VERSION_TABLE_M = [
  null,
  [1, 16, 10, 1, 16, 0, 0, []],
  [2, 28, 16, 1, 28, 0, 0, [6, 18]],
  [3, 44, 26, 1, 44, 0, 0, [6, 22]],
  [4, 64, 18, 2, 32, 0, 0, [6, 26]],
  [5, 86, 24, 2, 43, 0, 0, [6, 30]],
  [6, 108, 16, 4, 27, 0, 0, [6, 34]],
  [7, 124, 18, 4, 31, 0, 0, [6, 22, 38]],
  [8, 154, 22, 2, 38, 2, 39, [6, 24, 42]],
  [9, 182, 22, 3, 36, 2, 37, [6, 26, 46]],
  [10, 216, 26, 4, 43, 1, 44, [6, 28, 50]],
  [11, 254, 30, 1, 50, 4, 51, [6, 30, 54]],
  [12, 290, 22, 6, 36, 2, 37, [6, 32, 58]],
  [13, 334, 22, 8, 37, 1, 38, [6, 34, 62]],
  [14, 365, 24, 4, 40, 5, 41, [6, 26, 46, 66]],
];

function pickVersion(byteLen) {
  for (let v = 1; v < VERSION_TABLE_M.length; v++) {
    const capBytes = VERSION_TABLE_M[v][1];
    const countBits = v <= 9 ? 8 : 16;
    const neededBits = 4 + countBits + byteLen * 8;
    if (neededBits <= capBytes * 8) return v;
  }
  throw new Error(`QR payload too long (${byteLen} bytes, max supported ~362 bytes)`);
}

function encodeCodewords(bytes, version) {
  const [, totalData, ecPerBlock, g1Count, g1Data, g2Count, g2Data] = VERSION_TABLE_M[version];
  const bits = [];
  const pushBits = (val, len) => {
    for (let i = len - 1; i >= 0; i--) bits.push((val >>> i) & 1);
  };

  // Byte mode indicator (0100)
  pushBits(0b0100, 4);
  pushBits(bytes.length, version <= 9 ? 8 : 16);
  for (const b of bytes) pushBits(b, 8);

  const maxBits = totalData * 8;
  const term = Math.min(4, maxBits - bits.length);
  pushBits(0, term);
  while (bits.length % 8 !== 0) bits.push(0);

  const data = [];
  for (let i = 0; i < bits.length; i += 8) {
    let byte = 0;
    for (let j = 0; j < 8; j++) byte = (byte << 1) | bits[i + j];
    data.push(byte);
  }
  const padBytes = [0xec, 0x11];
  let padIdx = 0;
  while (data.length < totalData) {
    data.push(padBytes[padIdx]);
    padIdx ^= 1;
  }

  const blocks = [];
  let offset = 0;
  for (let i = 0; i < g1Count; i++) {
    const slice = data.slice(offset, offset + g1Data);
    offset += g1Data;
    blocks.push({ data: slice, ec: rsRemainder(slice, ecPerBlock) });
  }
  for (let i = 0; i < g2Count; i++) {
    const slice = data.slice(offset, offset + g2Data);
    offset += g2Data;
    blocks.push({ data: slice, ec: rsRemainder(slice, ecPerBlock) });
  }

  const out = [];
  const maxDataLen = Math.max(g1Data, g2Data);
  for (let i = 0; i < maxDataLen; i++) {
    for (const blk of blocks) {
      if (i < blk.data.length) out.push(blk.data[i]);
    }
  }
  for (let i = 0; i < ecPerBlock; i++) {
    for (const blk of blocks) out.push(blk.ec[i]);
  }
  return out;
}

function makeMatrix(size) {
  return {
    size,
    modules: Array.from({ length: size }, () => new Uint8Array(size)),
    isFunc: Array.from({ length: size }, () => new Uint8Array(size)),
  };
}

function setFunc(m, r, c, val) {
  if (r < 0 || c < 0 || r >= m.size || c >= m.size) return;
  m.modules[r][c] = val ? 1 : 0;
  m.isFunc[r][c] = 1;
}

function drawFinder(m, row, col) {
  for (let dr = -1; dr <= 7; dr++) {
    for (let dc = -1; dc <= 7; dc++) {
      const r = row + dr;
      const c = col + dc;
      if (r < 0 || c < 0 || r >= m.size || c >= m.size) continue;
      const inside = dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6;
      const dark =
        inside &&
        (dr === 0 || dr === 6 || dc === 0 || dc === 6 || (dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4));
      setFunc(m, r, c, dark);
    }
  }
}

function drawAlignment(m, row, col) {
  for (let dr = -2; dr <= 2; dr++) {
    for (let dc = -2; dc <= 2; dc++) {
      const dist = Math.max(Math.abs(dr), Math.abs(dc));
      setFunc(m, row + dr, col + dc, dist !== 1);
    }
  }
}

function formatBitsFor(mask) {
  // ECC Level M = 00; BCH(15, 5) generator polynomial 0x537, mask 0x5412.
  const data = (0b00 << 3) | mask;
  let rem = data << 10;
  for (let i = 14; i >= 10; i--) {
    if ((rem >>> i) & 1) rem ^= 0x537 << (i - 10);
  }
  return ((data << 10) | rem) ^ 0x5412;
}

function versionBitsFor(version) {
  // BCH(18, 6) generator polynomial 0x1f25.
  let rem = version << 12;
  for (let i = 17; i >= 12; i--) {
    if ((rem >>> i) & 1) rem ^= 0x1f25 << (i - 12);
  }
  return (version << 12) | rem;
}

function drawFormat(m, mask) {
  const bits = formatBitsFor(mask);
  const s = m.size;
  // ISO/IEC 18004: bit 14 (MSB) starts at (8,0) -> (8,5), (8,7), (8,8), (7,8), (5,8) -> (0,8) (bit 0 LSB).
  for (let i = 0; i <= 5; i++) setFunc(m, 8, i, (bits >>> (14 - i)) & 1);
  setFunc(m, 8, 7, (bits >>> 8) & 1);
  setFunc(m, 8, 8, (bits >>> 7) & 1);
  setFunc(m, 7, 8, (bits >>> 6) & 1);
  for (let i = 0; i <= 5; i++) setFunc(m, 5 - i, 8, (bits >>> (5 - i)) & 1);

  // Second copy: bottom-left (s-1,8)..(s-7,8) = bits 14..8; top-right (8,s-8)..(8,s-1) = bits 7..0.
  for (let i = 0; i < 7; i++) setFunc(m, s - 1 - i, 8, (bits >>> (14 - i)) & 1);
  setFunc(m, s - 8, 8, 1); // fixed dark module
  for (let i = 0; i < 8; i++) setFunc(m, 8, s - 8 + i, (bits >>> (7 - i)) & 1);
}

function drawVersion(m, version) {
  if (version < 7) return;
  const bits = versionBitsFor(version);
  const s = m.size;
  for (let i = 0; i < 18; i++) {
    const bit = (bits >>> i) & 1;
    const a = s - 11 + (i % 3);
    const b = Math.floor(i / 3);
    setFunc(m, b, a, bit);
    setFunc(m, a, b, bit);
  }
}

function maskCond(mask, r, c) {
  switch (mask) {
    case 0: return (r + c) % 2 === 0;
    case 1: return r % 2 === 0;
    case 2: return c % 3 === 0;
    case 3: return (r + c) % 3 === 0;
    case 4: return (Math.floor(r / 2) + Math.floor(c / 3)) % 2 === 0;
    case 5: return ((r * c) % 2) + ((r * c) % 3) === 0;
    case 6: return (((r * c) % 2) + ((r * c) % 3)) % 2 === 0;
    case 7: return (((r + c) % 2) + ((r * c) % 3)) % 2 === 0;
    default: return false;
  }
}

function penaltyScore(modules, size) {
  let score = 0;
  // Rule 1: runs of 5+ same color
  for (let r = 0; r < size; r++) {
    let runColor = modules[r][0];
    let runLen = 1;
    for (let c = 1; c < size; c++) {
      if (modules[r][c] === runColor) {
        runLen++;
      } else {
        if (runLen >= 5) score += 3 + (runLen - 5);
        runColor = modules[r][c];
        runLen = 1;
      }
    }
    if (runLen >= 5) score += 3 + (runLen - 5);
  }
  for (let c = 0; c < size; c++) {
    let runColor = modules[0][c];
    let runLen = 1;
    for (let r = 1; r < size; r++) {
      if (modules[r][c] === runColor) {
        runLen++;
      } else {
        if (runLen >= 5) score += 3 + (runLen - 5);
        runColor = modules[r][c];
        runLen = 1;
      }
    }
    if (runLen >= 5) score += 3 + (runLen - 5);
  }
  // Rule 2: 2x2 blocks
  for (let r = 0; r < size - 1; r++) {
    for (let c = 0; c < size - 1; c++) {
      const v = modules[r][c];
      if (v === modules[r][c + 1] && v === modules[r + 1][c] && v === modules[r + 1][c + 1]) {
        score += 3;
      }
    }
  }
  // Rule 4: dark ratio balance
  let dark = 0;
  for (let r = 0; r < size; r++) {
    for (let c = 0; c < size; c++) dark += modules[r][c];
  }
  const pct = (dark * 100) / (size * size);
  score += Math.floor(Math.abs(pct - 50) / 5) * 10;
  return score;
}

export function encodeQrMatrix(text) {
  const bytes = Buffer.from(String(text), "utf8");
  const version = pickVersion(bytes.length);
  const size = version * 4 + 17;
  const codewords = encodeCodewords(bytes, version);
  const align = VERSION_TABLE_M[version][7];

  const base = makeMatrix(size);
  drawFinder(base, 0, 0);
  drawFinder(base, 0, size - 7);
  drawFinder(base, size - 7, 0);

  for (let i = 8; i < size - 8; i++) {
    setFunc(base, 6, i, i % 2 === 0);
    setFunc(base, i, 6, i % 2 === 0);
  }

  const lastAlign = align.length ? align[align.length - 1] : -1;
  for (const r of align) {
    for (const c of align) {
      if ((r === 6 && c === 6) || (r === 6 && c === lastAlign) || (r === lastAlign && c === 6)) {
        continue;
      }
      drawAlignment(base, r, c);
    }
  }

  // Reserve format & version areas before placing data
  drawFormat(base, 0);
  drawVersion(base, version);

  // Place data bits in zigzag columns right-to-left
  let bitIndex = 0;
  const totalBits = codewords.length * 8;
  for (let right = size - 1; right >= 1; right -= 2) {
    if (right === 6) right = 5;
    const upward = ((right + 1) & 2) === 0;
    for (let i = 0; i < size; i++) {
      const r = upward ? size - 1 - i : i;
      for (let j = 0; j < 2; j++) {
        const c = right - j;
        if (base.isFunc[r][c]) continue;
        let bit = 0;
        if (bitIndex < totalBits) {
          bit = (codewords[bitIndex >>> 3] >>> (7 - (bitIndex & 7))) & 1;
          bitIndex++;
        }
        base.modules[r][c] = bit;
      }
    }
  }

  // Pick best mask 0..7
  let bestMask = 0;
  let bestScore = Infinity;
  let bestModules = null;
  for (let mask = 0; mask < 8; mask++) {
    const candidate = makeMatrix(size);
    for (let r = 0; r < size; r++) {
      candidate.modules[r].set(base.modules[r]);
      candidate.isFunc[r].set(base.isFunc[r]);
    }
    for (let r = 0; r < size; r++) {
      for (let c = 0; c < size; c++) {
        if (!candidate.isFunc[r][c] && maskCond(mask, r, c)) {
          candidate.modules[r][c] ^= 1;
        }
      }
    }
    drawFormat(candidate, mask);
    drawVersion(candidate, version);
    const sc = penaltyScore(candidate.modules, size);
    if (sc < bestScore) {
      bestScore = sc;
      bestMask = mask;
      bestModules = candidate.modules;
    }
  }
  return { version, size, mask: bestMask, modules: bestModules };
}

export function renderQrSvg(text, { margin = 4 } = {}) {
  const { size, modules } = encodeQrMatrix(text);
  const full = size + margin * 2;
  let path = "";
  for (let r = 0; r < size; r++) {
    for (let c = 0; c < size; c++) {
      if (modules[r][c]) {
        path += `M${c + margin},${r + margin}h1v1h-1z`;
      }
    }
  }
  return (
    `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${full} ${full}" shape-rendering="crispEdges" role="img" aria-label="配对二维码">` +
    `<rect width="${full}" height="${full}" fill="#ffffff"/>` +
    `<path d="${path}" fill="#0f172a"/>` +
    `</svg>`
  );
}
