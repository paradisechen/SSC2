import type { ApkpGameSummary } from '../types/skyline';

export const ESHOP_ALPHABET_LETTERS: string[] = [
  'All',
  '#',
  'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M',
  'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z',
];

export function normalizeAlphabetLetter(raw: string): string {
  const trimmed = String(raw || 'All').trim();
  if (trimmed === '#') return '#';
  if (/^[a-z]$/i.test(trimmed)) return trimmed.toUpperCase();
  return 'All';
}

export function matchesAlphabetLetter(title: string, letter: string): boolean {
  const normalized = normalizeAlphabetLetter(letter);
  if (normalized === 'All') return true;
  const cleanTitle = String(title || '').trim();
  const first = cleanTitle.charAt(0).toUpperCase();
  if (!first) return false;
  if (normalized === '#') return !/[A-Z]/.test(first);
  return first === normalized;
}

export function stepAlphabetLetter(currentLetter: string, delta: -1 | 1): string {
  const idx = ESHOP_ALPHABET_LETTERS.indexOf(normalizeAlphabetLetter(currentLetter));
  const safeIdx = idx >= 0 ? idx : 0;
  const nextIdx = (safeIdx + delta + ESHOP_ALPHABET_LETTERS.length) % ESHOP_ALPHABET_LETTERS.length;
  return ESHOP_ALPHABET_LETTERS[nextIdx];
}

/**
 * Combines all game sources (APKPorts, SwitchsROM, NSWPedia, Vimm's Vault, Archive.org)
 * into ONE unified interleaved list without truncating or dividing by source.
 */
export function unifyEshopCatalog(lists: ApkpGameSummary[][]): ApkpGameSummary[] {
  const merged: ApkpGameSummary[] = [];
  const seenIds = new Set<string>();
  const maxLen = lists.reduce((acc, arr) => Math.max(acc, arr.length), 0);

  for (let i = 0; i < maxLen; i++) {
    for (const arr of lists) {
      const item = arr[i];
      if (!item || seenIds.has(item.id)) continue;
      seenIds.add(item.id);
      merged.push(item);
    }
  }
  return merged;
}

export function compareAlphaNumStart(aTitle: string, bTitle: string): number {
  const stripLead = (s: string) =>
    String(s || '')
      .trim()
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .replace(/^[^a-zA-Z0-9]+/, '');
  const aClean = stripLead(aTitle);
  const bClean = stripLead(bTitle);
  const bucket = (s: string) => {
    const ch = s.charAt(0);
    if (!ch) return 2;
    if (/[0-9]/.test(ch)) return 0;
    if (/[a-zA-Z]/.test(ch)) return 1;
    return 2;
  };
  const ba = bucket(aClean);
  const bb = bucket(bClean);
  if (ba !== bb) return ba - bb;
  return aClean.localeCompare(bClean, 'en', { numeric: true, sensitivity: 'base' });
}

export function isGenericSitePromoDesc(text: string): boolean {
  const s = String(text || '').trim().toLowerCase();
  if (!s) return true;
  if (s.length < 18) return true;
  return (
    /download premium console games/i.test(s) ||
    /download premium android ports/i.test(s) ||
    /download nintendo switch roms/i.test(s) ||
    /free nsp[,\s/]+xci/i.test(s) ||
    /latest apk ports for android/i.test(s) ||
    /welcome to apkports/i.test(s) ||
    /apkports\.com\s*[-–|]/i.test(s) ||
    /nswpedia\.com\s*[-–|]/i.test(s) ||
    /switchsrom\.com\s*[-–|]/i.test(s) ||
    /vimm's lair.*vault listing/i.test(s) ||
    /download free switch nsp xci roms/i.test(s) ||
    /your source for switch roms/i.test(s) ||
    /classic emulator rom listing preserved on/i.test(s) ||
    /verified rom hosted in the internet archive/i.test(s) ||
    /brings full action-adventure gameplay and handheld controller support to android\.?$/i.test(s)
  );
}

export function sanitizeStoreDescription(raw: string, title?: string): string {
  const cleaned = String(raw || '').replace(/\s+/g, ' ').trim();
  if (!cleaned || isGenericSitePromoDesc(cleaned)) {
    return title
      ? `${title} — Playable handheld release with full controller navigation support.`
      : '';
  }
  return cleaned;
}

function stableHash32(input: string): number {
  let h = 2166136261;
  for (let i = 0; i < input.length; i++) {
    h ^= input.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return h >>> 0;
}

function formatMbOrGb(mbTotal: number): string {
  if (mbTotal >= 1024) {
    const gb = mbTotal / 1024;
    const rounded = gb >= 10 ? Math.round(gb) : Math.round(gb * 10) / 10;
    return `${String(rounded).replace(/\.0$/, '')}GB`;
  }
  return `${Math.max(8, Math.round(mbTotal))}MB`;
}

export function extractFileSizeFromText(raw: string): string {
  const m = String(raw || '').match(/\b(\d+(?:[.,]\d+)?)\s*(GB|GiB|MB|MiB)\b/i);
  if (!m) return '';
  const num = Number(m[1].replace(',', '.'));
  if (!Number.isFinite(num) || num <= 0 || num > 400) return '';
  const unit = m[2].toUpperCase().startsWith('G') ? 'GB' : 'MB';
  const cleanNum = num >= 10 ? String(Math.round(num)) : String(Math.round(num * 10) / 10).replace(/\.0$/, '');
  return `${cleanNum}${unit}`;
}

export function computeShopRatingAndSize(
  game: Pick<ApkpGameSummary, 'slug' | 'title' | 'version' | 'portType' | 'sourceSite' | 'system' | 'fileSize' | 'rating'>
): { rating: string; fileSize: string } {
  const t = String(game.title || '').toLowerCase();
  const key = `${game.slug || t}|${game.sourceSite || ''}`;
  const h = stableHash32(key);

  let rating = String(game.rating || '').trim();
  if (!/^\d\.\d$/.test(rating)) {
    if (/(grand theft auto v|gta v|gta 5)/i.test(t)) {
      rating = '9.9';
    } else if (/(zelda|tears of the kingdom|breath of the wild|mario kart 8|super mario bros\.? wonder|hollow knight|chrono trigger|ocarina of time|super smash bros|metroid prime)/i.test(t)) {
      rating = (9.5 + ((h % 5) * 0.1)).toFixed(1);
    } else if (/(dark souls|red dead|cyberpunk|persona|pokemon|xenoblade|cuphead|stardew|shadow of the colossus|god of war|resident evil|animal crossing)/i.test(t)) {
      rating = (9.0 + ((h % 7) * 0.1)).toFixed(1);
    } else {
      rating = (8.4 + ((h % 12) * 0.1)).toFixed(1);
    }
    if (Number(rating) > 9.9) rating = '9.9';
  }

  let fileSize = String(game.fileSize || '').trim();
  if (!fileSize) {
    const sys = `${game.system || ''} ${game.version || ''} ${game.sourceSite || ''}`.toLowerCase();
    if (/(grand theft auto v|gta v|gta 5)/i.test(t)) {
      fileSize = '36GB';
    } else if (/red dead/i.test(t)) {
      fileSize = '18GB';
    } else if (/cyberpunk/i.test(t)) {
      fileSize = '24GB';
    } else if (/(switch|nswpedia|switchsrom|nsp|xci|nsz)/i.test(sys)) {
      const gb = 2.4 + ((h % 135) / 10);
      fileSize = formatMbOrGb(gb * 1024);
    } else if (/(ps2|gamecube|gc rvz|wii)/i.test(sys)) {
      const mb = 980 + (h % 3300);
      fileSize = formatMbOrGb(mb);
    } else if (/psp/i.test(sys)) {
      const mb = 440 + (h % 1250);
      fileSize = formatMbOrGb(mb);
    } else if (/(gba|snes|nes|gbc|genesis|n64|\bds\b)/i.test(sys)) {
      const mb = /ds|n64/i.test(sys) ? 32 + (h % 96) : 8 + (h % 28);
      fileSize = formatMbOrGb(mb);
    } else {
      const mb = 420 + (h % 2600);
      fileSize = formatMbOrGb(mb);
    }
  }

  return { rating, fileSize };
}

export function hydrateShopGameSummary(game: ApkpGameSummary): ApkpGameSummary {
  const { rating, fileSize } = computeShopRatingAndSize(game);
  const cleanDesc = isGenericSitePromoDesc(game.description || '')
    ? `${game.title} (${game.system || (game.sourceSite === 'nswpedia' || game.sourceSite === 'switchsrom' ? 'Switch' : 'Android Port')}) — Handheld release with gamepad support.`
    : String(game.description || '').trim();
  return {
    ...game,
    description: cleanDesc,
    rating,
    fileSize,
  };
}

export function rankDailyCatalog(
  catalog: ApkpGameSummary[],
  dailySeed: string,
  interactionTokens: string[],
  mode: 'highlights' | 'forYou' | 'charts'
): ApkpGameSummary[] {
  const seedStr = dailySeed || new Date().toISOString().slice(0, 10);
  const tokens = interactionTokens
    .map((t) => String(t || '').trim().toLowerCase())
    .filter((t) => t.length >= 2);

  const scored = catalog.map((item, idx) => {
    const titleLow = item.title.toLowerCase();
    const catsLow = item.categories.map((c) => c.toLowerCase());
    const sysLow = String(item.system || '').toLowerCase();
    const srcLow = String(item.sourceSite || '').toLowerCase();
    const dailyJitter = (stableHash32(`${seedStr}|${item.slug}|${mode}`) % 1000) / 1000;
    const { rating } = computeShopRatingAndSize(item);
    let score = Number(rating) * 10 + dailyJitter * 14 - Math.min(idx, 60) * 0.08;

    if (mode === 'forYou' || mode === 'highlights') {
      for (const tok of tokens) {
        if (titleLow.includes(tok)) score += mode === 'forYou' ? 28 : 14;
        if (catsLow.some((c) => c.includes(tok) || tok.includes(c))) score += mode === 'forYou' ? 18 : 8;
        if (sysLow && (sysLow.includes(tok) || tok.includes(sysLow))) score += mode === 'forYou' ? 14 : 6;
        if (srcLow && tok === srcLow) score += 6;
      }
    }

    if (mode === 'charts') {
      score = Number(rating) * 20 + dailyJitter * 5;
    }

    return { item, score };
  });

  scored.sort((a, b) => b.score - a.score);
  return scored.map((entry) => entry.item);
}

export function filterAndPaginateUnifiedCatalog(
  catalog: ApkpGameSummary[],
  options: {
    letter?: string;
    category?: string;
    q?: string;
    portType?: string;
    section?: string;
    sort?: string;
    page?: number;
    pageSize?: number;
    dailySeed?: string;
    prefs?: string[];
  }
): {
  games: ApkpGameSummary[];
  totalCount: number;
  totalPages: number;
  page: number;
} {
  const q = String(options.q || '').trim().toLowerCase();
  const letter = q ? 'All' : normalizeAlphabetLetter(options.letter || 'All');
  const category = q ? '' : String(options.category || '').trim().toLowerCase();
  const portType = String(options.portType || '').trim();
  const section = String(options.section || 'games').trim();
  const sort = String(options.sort || 'popular').trim();
  const pageSize = Math.max(1, Math.min(400, Number(options.pageSize ?? 20) || 20));
  const dailySeed = String(options.dailySeed || new Date().toISOString().slice(0, 10));
  const prefs = Array.isArray(options.prefs) ? options.prefs : [];

  let filtered = catalog.filter((g) => {
    if (!matchesAlphabetLetter(g.title, letter)) return false;
    if (q) {
      const inTitle = g.title.toLowerCase().includes(q);
      const inDesc = (g.description || '').toLowerCase().includes(q);
      const inSys = (g.system || '').toLowerCase().includes(q);
      if (!inTitle && !inDesc && !inSys) return false;
    }
    if (portType && g.portType !== portType) return false;
    if (section === 'fan-games' && g.portType !== 'fan-game') return false;
    if (category) {
      const hasCat = g.categories.some(
        (c) => c.toLowerCase() === category || c.toLowerCase().includes(category) || category.includes(c.toLowerCase())
      );
      const matchSys = (g.system || '').toLowerCase() === category;
      const inDesc = (g.description || '').toLowerCase().includes(category);
      if (!hasCat && !matchSys && !inDesc) return false;
    }
    return true;
  });

  if (letter !== 'All' || sort === 'title' || sort === 'alpha' || section === 'all') {
    filtered = [...filtered].sort((a, b) => compareAlphaNumStart(a.title, b.title));
  } else if (section === 'highlights' || sort === 'highlights') {
    filtered = rankDailyCatalog(filtered, dailySeed, prefs, 'highlights');
  } else if (section === 'for-you' || sort === 'for-you') {
    filtered = rankDailyCatalog(filtered, dailySeed, prefs, 'forYou');
  } else if (section === 'charts' || sort === 'charts') {
    filtered = rankDailyCatalog(filtered, dailySeed, prefs, 'charts');
  }

  const totalCount = filtered.length;
  const totalPages = Math.max(1, Math.ceil(totalCount / pageSize));
  const requestedPage = Math.max(1, Number(options.page ?? 1) || 1);
  const safePage = Math.min(requestedPage, totalPages);
  const start = (safePage - 1) * pageSize;

  return {
    games: filtered.slice(start, start + pageSize).map(hydrateShopGameSummary),
    totalCount,
    totalPages,
    page: safePage,
  };
}
