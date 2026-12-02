'use strict';
// Build 34 (Awards): a small, dependency-free reader for the winners tables of English Wikipedia award articles
// (wikitext). Used by b34awards.js. Only reads what the table says: year / season, the winner link(s), the flag
// beside each winner and the club link(s). Nothing is guessed: a row it cannot read is skipped.

/** Index of the matching close for an opener at i (`{{`/`}}` or `[[`/`]]`), or -1. */
function matchClose(t, i, open, close) {
  let d = 0;
  for (let k = i; k < t.length - 1; k++) {
    if (t.startsWith(open, k)) { d++; k++; continue; }
    if (t.startsWith(close, k)) { d--; k++; if (d === 0) return k + 1; }
  }
  return -1;
}

/** Splits s on `sep` (one char, or '||' / '!!') outside [[ ]] and {{ }}. */
function splitTop(s, sep) {
  const out = []; let d1 = 0, d2 = 0, cur = '';
  for (let i = 0; i < s.length; i++) {
    const two = s.substr(i, 2);
    if (two === '[[') { d1++; cur += two; i++; continue; }
    if (two === ']]' && d1) { d1--; cur += two; i++; continue; }
    if (two === '{{') { d2++; cur += two; i++; continue; }
    if (two === '}}' && d2) { d2--; cur += two; i++; continue; }
    if (!d1 && !d2 && s.substr(i, sep.length) === sep) { out.push(cur); cur = ''; i += sep.length - 1; continue; }
    cur += s[i];
  }
  out.push(cur);
  return out;
}

function stripNoise(t) {
  t = t.replace(/<!--[\s\S]*?-->/g, '');
  t = t.replace(/<ref[^>]*\/>/gi, '').replace(/<ref[^>]*>[\s\S]*?<\/ref>/gi, '');
  t = t.replace(/<br\s*\/?>/gi, '\n');
  t = t.replace(/<\/?(small|big|b|i|span|div|center|sup|sub|abbr)[^>]*>/gi, '');
  return t;
}

const FLAG = /^(flagicon|flagathlete|fbicon|flag|flagcountry|fb|flagu|flagu?image|fb-rt|fbw|flagdeco|flag icon|flagdeco|nft)$/i;
const CLUBFLAG = /^(fbaicon|fbaicon2)$/i;
const KEEP0 = /^(small|nowrap|nobr|center|big|bold|nobold|resize|font|highlight|smaller|larger|lang|sm|tooltip|abbr|hover title)$/i;

/** Expands the templates the tables use into plain text, links and markers:
 *  \u0001CODE\u0001 = a flag (player / nation), \u0002 … \u0003 = small aside (a club in parentheses). */
function expand(t) {
  let out = '';
  for (let i = 0; i < t.length; i++) {
    if (t.startsWith('{{', i)) {
      const j = matchClose(t, i, '{{', '}}');
      if (j < 0) { out += t.slice(i); break; }
      const inner = expand(t.slice(i + 2, j - 2));
      const args = splitTop(inner, '|').map((x) => x.trim());
      const rawName = (args[0] || '').trim();
      const name = rawName.toLowerCase().replace(/_/g, ' ').trim();
      const pos = args.slice(1).filter((a) => !/^\w[\w -]*=/.test(a));
      const named = Object.fromEntries(args.slice(1).filter((a) => /^\w[\w -]*=/.test(a)).map((a) => [a.split('=')[0].trim(), a.slice(a.indexOf('=') + 1).trim()]));
      let r = '';
      if (FLAG.test(name)) r = pos[0] ? `\u0001${pos[0]}\u0001` : '';
      else if (/^[A-Z]{3}$/.test(rawName)) r = `\u0001${rawName}\u0001`;   // {{ITA}} country-code templates
      else if (CLUBFLAG.test(name)) r = '';
      else if (name === 'sortname') {
        const first = pos[0] || '', last = pos[1] || '';
        const shown = named.dab ? `${first} ${last}` : `${first} ${last}`.trim();
        const target = pos[2] || (named.dab ? `${first} ${last} (${named.dab})` : shown);
        r = named.nolink ? shown : `[[${target}|${shown}]]`;
      } else if (name === 'sort' || name === 'sortkey' || name === 'hs') r = pos[1] != null ? pos[1] : (pos[0] || '');
      else if (name === 'ill' || name === 'interlanguage link') r = pos[0] ? `[[${pos[0]}${named.lt ? '|' + named.lt : ''}]]` : '';
      else if (name === 'small' || name === 'sm') r = pos[0] ? `\u0002${pos[0]}\u0003` : '';
      else if (KEEP0.test(name)) r = pos[0] || '';
      else if (name === 'nts' || name === 'ntsh') r = pos[0] || '';
      else r = '';
      out += r; i = j - 1; continue;
    }
    out += t[i];
  }
  return out;
}

/** Visible text: [[A|B]] → B, [[A]] → A, markers and quotes dropped. */
function visible(s) {
  return s.replace(/\[\[([^\]|]*)\|([^\]]*)\]\]/g, '$2').replace(/\[\[([^\]]*)\]\]/g, '$1')
    .replace(/[\u0001][^\u0001]*[\u0001]/g, '').replace(/[\u0002\u0003]/g, '').replace(/'{2,}/g, '').replace(/\s+/g, ' ').trim();
}

const NOTPERSON = /^(file|image|category|wikt|wiktionary|list of|#)/i;
function linksIn(s) {
  const out = [];
  const re = /\[\[([^\]|]+)(?:\|([^\]]*))?\]\]/g; let m;
  while ((m = re.exec(s))) {
    const target = m[1].trim(); if (NOTPERSON.test(target)) continue;
    out.push({ title: target.replace(/_/g, ' ').replace(/#.*$/, ''), text: (m[2] || m[1]).replace(/'{2,}/g, '').trim(), at: m.index });
  }
  return out;
}

/** Winners of one cell: each link with the flag right before it and its club aside, in order. */
function peopleIn(cell) {
  const people = [];
  // asides (clubs in parentheses) are cut out first and remembered by position
  const asides = []; let plain = '';
  for (let i = 0; i < cell.length; i++) {
    if (cell[i] === '\u0002') { const j = cell.indexOf('\u0003', i); const a = cell.slice(i + 1, j < 0 ? cell.length : j); asides.push({ at: plain.length, links: linksIn(a) }); i = j < 0 ? cell.length : j; continue; }
    plain += cell[i];
  }
  const flags = []; const fre = /\u0001([^\u0001]*)\u0001/g; let m;
  while ((m = fre.exec(plain))) flags.push({ at: m.index, code: m[1] });
  const links = linksIn(plain);
  for (const l of links) {
    // a flag only belongs to the link it sits right before (no other link between them)
    const f = flags.filter((x) => x.at < l.at && !links.some((o) => o !== l && o.at > x.at && o.at < l.at)).pop();
    people.push({ title: l.title, text: l.text, nation: f ? f.code : null, at: l.at, clubs: [] });
  }
  for (const a of asides) {
    const owner = people.filter((p) => p.at < a.at).pop();
    if (owner) owner.clubs.push(...a.links.map((x) => ({ title: x.title, text: x.text })));
  }
  return people;
}

/** All top-level tables with the heading path they sit under. */
function tables(t) {
  // `{|` / `|}` count only at the start of a line (`|}}}}` closing templates inside a cell is not a table end).
  t = t.replace(/<!--[\s\S]*?-->/g, '');
  const out = []; const lines = t.split('\n'); let pos = 0; let start = -1; let d = 0; const offs = [];
  for (const ln of lines) { offs.push(pos); pos += ln.length + 1; }
  for (let n = 0; n < lines.length; n++) {
    const ln = lines[n].trimStart();
    if (ln.startsWith('{|')) { if (d === 0) start = offs[n]; d++; }
    else if (/^\|\}(?!\})/.test(ln) && d > 0) {
      d--;
      if (d === 0) {
        const end = offs[n] + lines[n].length;
        const before = t.slice(0, start);
        const heads = [...before.matchAll(/^(=+)\s*(.*?)\s*\1\s*$/gm)].map((x) => ({ lvl: x[1].length, text: visible(expand(x[2])) }));
        const path = []; for (const h of heads) { while (path.length && path[path.length - 1].lvl >= h.lvl) path.pop(); path.push(h); }
        out.push({ at: start, body: t.slice(start, end), section: path.map((p) => p.text).join(' / ') });
      }
    }
  }
  return out;
}

function attrsOf(a) {
  const n = (k) => { const m = new RegExp(`${k}\\s*=\\s*"?(\\d+)`, 'i').exec(a); return m ? Math.max(1, parseInt(m[1], 10)) : 1; };
  return { rowspan: n('rowspan'), colspan: n('colspan') };
}
const ATTR = /^\s*((?:[\w-]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s|]+)\s*)+)$/;
function parseCell(raw, head) {
  let attrs = '', content = raw;
  const parts = splitTop(raw, '|');
  if (parts.length > 1 && ATTR.test(parts[0])) { attrs = parts[0]; content = parts.slice(1).join('|'); }
  else {
    const m = /^\s*((?:(?:rowspan|colspan|style|align|scope|class|width|bgcolor|valign|data-sort-value|data-sort-type)\s*=\s*(?:"[^"]*"|'[^']*'|[^\s|{]+)\s*)+)(\{\{[\s\S]*)$/i.exec(raw);
    if (m) { attrs = m[1]; content = m[2]; }
  }
  return { head, ...attrsOf(attrs), raw: content };
}

/** Rows of a table as arrays of cells; header rows flagged. */
function rowsOf(body) {
  const lines = stripNoise(body).split('\n');
  const rows = []; let cur = null; let last = null;
  const flush = () => { if (cur && cur.length) rows.push(cur); cur = []; last = null; };
  cur = [];
  for (let ln of lines.slice(1)) {
    if (/^\s*\|\}(?!\})/.test(ln)) break;
    if (/^\s*\|-/.test(ln)) { flush(); continue; }
    if (/^\s*\|\+/.test(ln)) continue;
    const m = /^\s*([|!])(.*)$/.exec(ln);
    if (m) {
      const head = m[1] === '!';
      const pieces = head ? splitTop(m[2], '!!').flatMap((p) => splitTop(p, '||')) : splitTop(m[2], '||');
      for (const p of pieces) { last = parseCell(p, head); cur.push(last); }
    } else if (last) last.raw += '\n' + ln;
  }
  flush();
  return rows;
}

/** Grid with row/col spans resolved; returns { labels:[col → text], data:[[cell text per col]] }. */
function grid(body) {
  const rows = rowsOf(body);
  const labels = []; const data = [];
  let pend = []; let inHead = true;
  const place = (row) => {
    const out = []; let c = 0;
    const take = () => { while (pend[c] && pend[c].left > 0) { out[c] = pend[c].cell; pend[c].left--; c++; } };
    take();
    for (const cell of row) {
      take();
      for (let s = 0; s < cell.colspan; s++) {
        out[c] = cell;
        if (cell.rowspan > 1) pend[c] = { cell, left: cell.rowspan - 1 }; else pend[c] = null;
        c++;
      }
    }
    take();
    return out;
  };
  for (const row of rows) {
    const isHead = row.every((c) => c.head) && inHead;
    if (isHead && row.length === 1 && labels.length > 1 && row[0].colspan >= labels.length - 1) continue;   // a caption row
    if (isHead) {
      const g = place(row);
      g.forEach((cell, i) => { const v = visible(expand(cell.raw)); if (v && !(labels[i] || '').includes(v)) labels[i] = ((labels[i] || '') + ' ' + v).trim(); });
      continue;
    }
    if (inHead) {
      inHead = false; pend = [];
      // tables whose header row is plain cells in bold ('''Season''')
      if (!labels.length && row.length > 1 && row.every((c) => /^\s*'''[^']+'''\s*$/.test(c.raw))) {
        row.forEach((c, i) => { labels[i] = visible(expand(c.raw)); });
        continue;
      }
    }
    const g = place(row);
    // separator rows (one wide cell) carry no data
    if (row.length === 1 && row[0].colspan >= Math.max(2, labels.length - 1)) continue;
    data.push(g.map((cell) => (cell ? expand(cell.raw) : '')));
  }
  return { labels, data };
}

function yearOf(s) {
  const v = visible(s);
  let m = /(\d{4})\s*[–\-\/]\s*(\d{2,4})\b/.exec(v);
  if (m) {
    const a = parseInt(m[1], 10); let b = m[2].length === 2 ? Math.floor(a / 100) * 100 + parseInt(m[2], 10) : parseInt(m[2], 10);
    if (b < a) b += 100;
    if (b - a === 1) return { year: b, season: `${a}–${String(b).slice(2)}` };
    return { year: a, season: null };
  }
  m = /\b(18[6-9]\d|19\d\d|20[0-3]\d)\b/.exec(v);
  return m ? { year: parseInt(m[1], 10), season: null } : null;
}

module.exports = { expand, visible, linksIn, peopleIn, tables, grid, yearOf, stripNoise, splitTop };
