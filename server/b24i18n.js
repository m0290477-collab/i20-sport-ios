// Build 24: push texts in the app's five new languages (tr, fr, es, de, pt) besides en / ar.
// LANG(x) keeps a device's language code when we have texts for it, else English.
const LANGS = ['en', 'ar', 'tr', 'fr', 'es', 'de', 'pt'];
const LANG = (x) => { const c = String(x || '').toLowerCase().slice(0, 2); return LANGS.includes(c) ? c : 'en'; };
const TITLE_EXTRA = {
  tr: { goal: 'GOL', red: 'KIRMIZI KART', var: 'VAR', kickoff: 'BAŞLAMA', halftime: 'DEVRE ARASI', secondhalf: 'İKİNCİ YARI', fulltime: 'MAÇ SONU', start: 'BAŞLADI', lead: 'LİDERLİK DEĞİŞTİ',
    close: 'ÇEKİŞMELİ MAÇ', final: 'BİTTİ', td: 'TOUCHDOWN', fg: 'FIELD GOAL', turnover: 'TOP KAYBI', hr: 'HOME RUN', set: 'SET KAZANILDI', match: 'MAÇ KAZANILDI', finish: 'BİTİŞ', result: 'SONUÇ', wicket: 'WICKET', milestone: 'SKOR EŞİĞİ', try: 'TRY', behind: 'BEHIND' },
  fr: { goal: 'BUT', red: 'CARTON ROUGE', var: 'VAR', kickoff: "COUP D'ENVOI", halftime: 'MI-TEMPS', secondhalf: 'SECONDE PÉRIODE', fulltime: 'FIN DU MATCH', start: "C'EST PARTI", lead: 'CHANGEMENT EN TÊTE',
    close: 'MATCH SERRÉ', final: 'TERMINÉ', td: 'TOUCHDOWN', fg: 'FIELD GOAL', turnover: 'PERTE DE BALLE', hr: 'HOME RUN', set: 'SET GAGNÉ', match: 'MATCH GAGNÉ', finish: 'ARRIVÉE', result: 'RÉSULTAT', wicket: 'WICKET', milestone: 'PALIER DE POINTS', try: 'ESSAI', behind: 'BEHIND' },
  es: { goal: 'GOL', red: 'TARJETA ROJA', var: 'VAR', kickoff: 'INICIO', halftime: 'DESCANSO', secondhalf: 'SEGUNDO TIEMPO', fulltime: 'FINAL', start: 'EN JUEGO', lead: 'CAMBIO DE LÍDER',
    close: 'PARTIDO IGUALADO', final: 'FINAL', td: 'TOUCHDOWN', fg: 'FIELD GOAL', turnover: 'PÉRDIDA', hr: 'JONRÓN', set: 'SET GANADO', match: 'PARTIDO GANADO', finish: 'LLEGADA', result: 'RESULTADO', wicket: 'WICKET', milestone: 'HITO DE PUNTOS', try: 'ENSAYO', behind: 'BEHIND' },
  de: { goal: 'TOR', red: 'ROTE KARTE', var: 'VAR', kickoff: 'ANPFIFF', halftime: 'HALBZEIT', secondhalf: 'ZWEITE HALBZEIT', fulltime: 'ABPFIFF', start: 'LÄUFT', lead: 'FÜHRUNGSWECHSEL',
    close: 'ENGES SPIEL', final: 'ENDE', td: 'TOUCHDOWN', fg: 'FIELD GOAL', turnover: 'BALLVERLUST', hr: 'HOME RUN', set: 'SATZ GEWONNEN', match: 'MATCH GEWONNEN', finish: 'ZIEL', result: 'ERGEBNIS', wicket: 'WICKET', milestone: 'PUNKTEMARKE', try: 'VERSUCH', behind: 'BEHIND' },
  pt: { goal: 'GOL', red: 'CARTÃO VERMELHO', var: 'VAR', kickoff: 'INÍCIO', halftime: 'INTERVALO', secondhalf: 'SEGUNDO TEMPO', fulltime: 'FIM DE JOGO', start: 'COMEÇOU', lead: 'VIRADA NA LIDERANÇA',
    close: 'JOGO APERTADO', final: 'FIM', td: 'TOUCHDOWN', fg: 'FIELD GOAL', turnover: 'PERDA DE POSSE', hr: 'HOME RUN', set: 'SET VENCIDO', match: 'PARTIDA VENCIDA', finish: 'CHEGADA', result: 'RESULTADO', wicket: 'WICKET', milestone: 'MARCO DE PONTOS', try: 'TRY', behind: 'BEHIND' },
};
const T = {
  testTitle: { en: 'Test alert · i24 Sports', ar: 'تنبيه تجريبي · i24 Sports', tr: 'Test bildirimi · i24 Sports', fr: 'Alerte test · i24 Sports', es: 'Alerta de prueba · i24 Sports', de: 'Test-Mitteilung · i24 Sports', pt: 'Alerta de teste · i24 Sports' },
  testBody: { en: 'Alerts work on this phone.', ar: 'التنبيهات تعمل على هذا الهاتف.', tr: 'Bildirimler bu telefonda çalışıyor.', fr: 'Les alertes fonctionnent sur ce téléphone.', es: 'Las alertas funcionan en este teléfono.', de: 'Mitteilungen funktionieren auf diesem Telefon.', pt: 'Os alertas funcionam neste celular.' },
  goal: { en: 'GOAL · {n}', ar: 'هدف · {n}', tr: 'GOL · {n}', fr: 'BUT · {n}', es: 'GOL · {n}', de: 'TOR · {n}', pt: 'GOL · {n}' },
  card: { en: 'RED CARD · {n}', ar: 'بطاقة حمراء · {n}', tr: 'KIRMIZI KART · {n}', fr: 'CARTON ROUGE · {n}', es: 'TARJETA ROJA · {n}', de: 'ROTE KARTE · {n}', pt: 'CARTÃO VERMELHO · {n}' },
  rated: { en: '{n} rated {r}', ar: 'تقييم {n}: {r}', tr: '{n} puanı: {r}', fr: '{n} noté {r}', es: '{n}: nota {r}', de: '{n}: Note {r}', pt: '{n}: nota {r}' },
  matchDay: { en: 'Match Day', ar: 'يوم المباراة', tr: 'Maç Günü', fr: 'Jour de match', es: 'Día de partido', de: 'Spieltag', pt: 'Dia de jogo' },
  inHour: { en: '{w} in about an hour', ar: '{w} بعد ساعة تقريباً', tr: '{w} yaklaşık bir saat sonra', fr: '{w} dans environ une heure', es: '{w} en una hora aprox.', de: '{w} in etwa einer Stunde', pt: '{w} em cerca de uma hora' },
  lineups: { en: 'Line-ups are out', ar: 'التشكيلات صدرت', tr: 'Kadrolar açıklandı', fr: 'Les compositions sont tombées', es: 'Ya están las alineaciones', de: 'Aufstellungen sind da', pt: 'Escalações divulgadas' },
  koIn: { en: '{w} · kick-off in {m} min', ar: '{w} · تبدأ بعد {m} دقيقة', tr: '{w} · başlamaya {m} dk', fr: "{w} · coup d'envoi dans {m} min", es: '{w} · empieza en {m} min', de: '{w} · Anpfiff in {m} Min.', pt: '{w} · começa em {m} min' },
  more: { en: ' · +{k} more', ar: ' · +{k} أخرى', tr: ' · +{k} daha', fr: ' · +{k} de plus', es: ' · +{k} más', de: ' · +{k} weitere', pt: ' · +{k} mais' },
};
function t(key, lang, vars = {}) {
  const s = (T[key] && (T[key][LANG(lang)] || T[key].en)) || key;
  return s.replace(/\{(\w)\}/g, (_, k) => (vars[k] != null ? String(vars[k]) : ''));
}
module.exports = { LANG, LANGS, TITLE_EXTRA, t };
