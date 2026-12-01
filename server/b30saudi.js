'use strict';
// Saudi Pro League media (2026-12-01): SPL teams got 0 team videos. Causes: (1) no league channel for soccer/ksa.1,
// (2) most club uploads are titled in Arabic and fold() strips Arabic, so no title ever "named" an SPL club,
// (3) English recaps use spellings the ESPN index lacks ("AlHilal", "Diriyah Club", "Al Qadisiyah").
// This module only adds data + Arabic matching; b19media.js keeps its embeddable-first ranking.
// Channels: all verified (YouTube badge) and checked by hand 2026-12-01 (name + recent uploads are that club's).
// $0, legal: official YouTube uploads played through the standard embed player only.

const LEAGUE = 'soccer/ksa.1';
const RSL_CH = 'UCqXAWrjSgLb0EPa_icPt-pw';       // "الدوري السعودي للمحترفين - Saudi Pro League" (official, verified; embeds play)
const THMANYAH_CH = 'UCj-2hfXdYPPNcLqcBeW3y8g';  // "رياضة ثمانية" (SPL rights holder, verified; match summaries, embedding often off)

// en = ESPN display name. alt = extra English spellings (text aliases + resolve forms). ar = Arabic names as written in
// titles (normalised by arNorm). ch = the club's own verified channel, when it has one.
const CLUBS = [
  { en: 'Al Hilal', alt: ['alhilal', 'hilal', 'al hilal sfc', 'al hilal saudi', 'al hilal fc'], ar: ['الهلال'], ch: ['UChM_8YeNCava2-OSbgbpe_w', 'AlHilal Saudi Club'] },
  { en: 'Al Nassr', alt: ['alnassr', 'nassr', 'al nassr fc', 'al-nassr'], ar: ['النصر'], ch: ['UCHEQtltsiDd3p8ga-5nC-ow', 'نادي النصر السعودي - AlNassr FC'] },
  { en: 'Al Ittihad', alt: ['al ittihad jeddah', 'ittihad jeddah', 'al ittihad fc', 'al ittihad club', 'alittihad'], ar: ['الاتحاد', 'اتحاد جده'], ch: ['UCivJETAP4VD7rXRgjdpVwNw', 'قناة نادي الاتحاد السعودي'] },
  { en: 'Al Ahli', alt: ['al ahli saudi', 'al ahli jeddah', 'al ahli sfc', 'alahli'], ar: ['الاهلي'], ch: ['UCg4uM3Tqu9y-VDQKev3g-7Q', 'النادي الأهلي السعودي'] },
  { en: 'Al Fateh', alt: ['alfateh', 'al fateh sc', 'al fateh fc'], ar: ['الفتح'], ch: ['UCHtdbuvf7zgaJT89GQpGkYQ', 'نادي الفتح الرياضي'] },
  { en: 'Al Qadsiah', alt: ['alqadsiah', 'qadsiah', 'al qadisiyah', 'al qadisiya', 'al qadsia', 'al qadsiah fc', 'qadisiyah'], ar: ['القادسيه'] },
  { en: 'Neom SC', alt: ['neom', 'neom fc'], ar: ['نيوم'] },
  { en: 'Al Ettifaq', alt: ['alettifaq', 'ettifaq', 'al etifaq', 'al ettifaq fc'], ar: ['الاتفاق'] },
  { en: 'Al Shabab', alt: ['alshabab', 'al shabab fc', 'al shabab riyadh', 'al shabab saudi'], ar: ['الشباب'] },
  { en: 'Al Diriyah', alt: ['aldiriyah', 'diriyah', 'diriyah club', 'al diriyah club', 'al diriyah fc'], ar: ['الدرعيه'] },
  { en: 'Al Khaleej', alt: ['alkhaleej', 'khaleej', 'al khaleej fc', 'al khaleej club'], ar: ['الخليج'] },
  { en: 'Al Kholood', alt: ['alkholood', 'kholood', 'al khulood', 'al kholood club'], ar: ['الخلود'] },
  { en: 'Al Riyadh', alt: ['alriyadh', 'al riyadh sc', 'al riyadh club'], ar: ['الرياض'] },
  { en: 'Al Fayha', alt: ['alfayha', 'fayha', 'al feiha', 'al fayha fc'], ar: ['الفيحاء'] },
  { en: 'Al Faisaly', alt: ['alfaisaly', 'faisaly', 'al faisali', 'al faisaly fc'], ar: ['الفيصلي'] },
  { en: 'Al Hazem', alt: ['alhazem', 'al hazm', 'al hazem fc', 'al hazem club'], ar: ['الحزم'] },
  { en: 'Al Taawoun', alt: ['altaawoun', 'taawoun', 'al taawon', 'al taawoun fc', 'al taawon fc'], ar: ['التعاون'] },
  { en: 'Abha', alt: ['abha club', 'abha fc'], ar: ['ابها'] },
  // recently in the league (ESPN may list them again after promotion)
  { en: 'Al Okhdood', alt: ['alokhdood', 'okhdood', 'al akhdoud', 'al okhdood club'], ar: ['الاخدود'] },
  { en: 'Damac', alt: ['damac fc', 'dhamk'], ar: ['ضمك'] },
  { en: 'Al Wehda', alt: ['alwehda', 'al wehda fc', 'al wahda mecca'], ar: ['الوحده'] },
  { en: 'Al Raed', alt: ['alraed', 'al raed fc', 'al raed club'], ar: ['الرائد'] },
  { en: 'Al Najma', alt: ['alnajma', 'al najma club', 'al najmah'], ar: ['النجمه'] },
];

const fold = (s) => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()
  .replace(/&amp;/g, '&').replace(/[^a-z0-9& ]/g, ' ').replace(/\s+/g, ' ').trim();
/// Arabic for matching: no harakat / tatweel, one alef, ة→ه, ى→ي, hashtag joiners → spaces.
const arNorm = (s) => String(s || '').replace(/&quot;/g, '"').replace(/[\u064B-\u065F\u0670\u0640]/g, '').replace(/[أإآٱ]/g, 'ا')
  .replace(/ة/g, 'ه').replace(/ى/g, 'ي').replace(/[#_]/g, ' ');

const byForm = new Map();   // fold(en | alt) → club
for (const c of CLUBS) for (const f of [c.en, ...c.alt]) byForm.set(fold(f), c);
const byAr = new Map();     // arNorm(ar) → club
for (const c of CLUBS) for (const a of c.ar) byAr.set(arNorm(a), c);

const AR = '\\u0621-\\u064A';
// another country's club of the same name ("الأهلي المصري", "الشباب الإماراتي") is not the Saudi one
const NOT_SAUDI = '(?!\\s+(?:المصري|السكندري|القطري|الاماراتي|الكويتي|البحريني|العماني|الليبي|العراقي|الاردني|السوري|اللبناني|التونسي|الجزائري|المغربي|السوداني|الرباطي|طرابلس|بنغازي|دبي))';
const arRe = new Map();
for (const c of CLUBS) arRe.set(c, c.ar.map((a) => new RegExp(`(^|[^${AR}])(?:و|ب|ف)?${arNorm(a)}(?![${AR}])${NOT_SAUDI}`)));
// Several club names are everyday words (النصر victory, الشباب youth, الاتحاد union, الرياض the city): an Arabic name
// only counts in a title that reads as a match item.
const MATCH_CTX = /ملخص|اهداف|هدف|مباراه|مواجهه|لقاء|ضد|امام|فوز|انتصار|تعادل|خساره|دوري روشن|الدوري السعودي|الجوله|×|(^|[^a-z])(vs|v|x)([^a-z]|$)|\d\s*[-–:]\s*\d/i;
/// Arabic shows / training / pressers that name clubs but are not highlights.
const NOT_HL_AR = /بودكاست|المنصه مع|المحور مع|المؤتمر مع|المؤتمر الصحفي|مؤتمر صحفي|فانتزي|انسايد|حوار|تحضيرات|تدريب|ملخص الجوله|سوالف|نعاود|ماذا يحدث|كيف |لماذا |اسرار|استديو|الاستديو|برنامج|بعد المباراه|قبل المباراه/;

/// The SPL club a name means (English display / alias / Arabic), or null.
function club(name) {
  if (!name) return null;
  return byForm.get(fold(name)) || byAr.get(arNorm(String(name).replace(/^نادي\s+/, '').replace(/\s+السعودي$/, '').trim())) || null;
}
/// Does `text` name this SPL club in Arabic (in a match-like title)?
function mentionsAr(text, name) {
  const c = club(name); if (!c) return false;
  const t = arNorm(text); if (!/[\u0621-\u064A]/.test(t) || !MATCH_CTX.test(t)) return false;
  return arRe.get(c).some((re) => re.test(t));
}
const notHighlightAr = (title) => NOT_HL_AR.test(arNorm(title));
/// English display name for an Arabic / alternate spelling ("الهلال", "AlHilal" → "Al Hilal").
const display = (name) => { const c = club(name); return c ? c.en : null; };
const arName = (name) => { const c = club(name); return c ? c.ar[0] : null; };
/// Verified club channels, to seed b19media's club-channel memory (fold(en) → { id, name }).
const clubChannels = () => CLUBS.filter((c) => c.ch).map((c) => ({ team: c.en, id: c.ch[0], name: c.ch[1] }));
/// Text alias groups for teamalias.js (English only; fold() can't hold Arabic).
const groups = () => CLUBS.map((c) => [fold(c.en), ...c.alt.map(fold)]);
/// Extra feeds read for a league's candidates, counted as a broadcaster (highlight word + club named required).
const broadcastFeeds = (league) => (league === LEAGUE || /^soccer\/(afc\.|ksa\.)/.test(String(league)) ? [THMANYAH_CH] : []);
const isBroadcastCh = (cid) => cid === THMANYAH_CH;
// The RSL channel's English per-game recaps carry neither "highlights" nor both club names ("Samu Costa's strike wins
// it for Al Nassr | Powered by Toyota"): these words mark a game recap.
const RECAP = /\b(wins?|won|beat|beats|draws?|drew|brush(es)? aside|victory|defeat|defeats|edge|edges|thrash|rout|stun|stuns|held|hold|seal|seals|double|brace|hat-?trick|strike|header|comeback|top of the table|losing run|winning run|unbeaten)\b|powered by toyota/i;
const NOT_RECAP = /of the week|nominees|interview|press conference|behind the scenes|training|fantasy|\bpodcast\b/i;
const isRecap = (title) => RECAP.test(title) && !NOT_RECAP.test(title);

module.exports = { LEAGUE, RSL_CH, THMANYAH_CH, CLUBS, arNorm, club, mentionsAr, notHighlightAr, display, arName, clubChannels, groups,
  broadcastFeeds, isBroadcastCh, isRecap };
