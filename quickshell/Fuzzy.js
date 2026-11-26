.pragma library

// Fuzzy matching for the launcher. score(query, text) is 0 for no match;
// otherwise higher is better, in tiers of 100 so the launcher can rank by
// tier first and by usage within a tier:
//   1000  the whole text          900  a prefix of the text
//    800  a prefix of a word       700  a substring
//    650  the words' initials      300-599  the letters in order, scattered

function words(t) {
    return t.split(/[\s\-_./:()]+/).filter(w => w.length > 0);
}

function subsequence(q, t) {
    let ti = 0, run = 0, best = 0, starts = 0, gaps = 0, last = -1;
    for (let qi = 0; qi < q.length; qi++) {
        const ch = q[qi];
        while (ti < t.length && t[ti] !== ch) ti++;
        if (ti >= t.length) return 0;
        if (last >= 0 && ti === last + 1) run++; else run = 1;
        if (last >= 0 && ti > last + 1) gaps += ti - last - 1;
        if (ti === 0 || /[\s\-_./:()]/.test(t[ti - 1])) starts++;
        best = Math.max(best, run);
        last = ti;
        ti++;
    }
    const s = 300 + best * 25 + starts * 20 - Math.min(gaps, 60) * 2 - (t.length - q.length) * 0.2;
    return Math.max(300, Math.min(599, s));
}

function score(query, text) {
    const q = query.toLowerCase();
    const t = (text || "").toLowerCase();
    if (q.length === 0) return 1;
    if (t.length === 0) return 0;
    if (t === q) return 1000;
    // Shorter texts win within a tier: "Files" over "Files and Folders".
    const fit = 50 * q.length / t.length;
    if (t.startsWith(q)) return 900 + fit;
    const ws = words(t);
    if (ws.some(w => w.startsWith(q))) return 800 + fit;
    const at = t.indexOf(q);
    if (at >= 0) return 700 + fit - Math.min(at, 40);
    if (q.length >= 2 && ws.map(w => w[0]).join("").startsWith(q)) return 650 + fit;
    return subsequence(q, t);
}

// An item's best score for one query word: the title counts in full,
// keywords a little less, the subtitle least.
function fieldScore(word, item) {
    const title = score(word, item.title);
    const name = item.name ? score(word, item.name) : 0;
    const keys = item.keywords ? score(word, item.keywords) * 0.85 : 0;
    const sub = item.subtitle ? score(word, item.subtitle) * 0.6 : 0;
    return Math.max(title, name, keys, sub);
}

// The whole query: every word has to match somewhere. A query of one word
// is scored as is; with several words, the full query against the title
// still wins ("vs code"), otherwise the weakest word decides.
function itemScore(query, item) {
    const q = query.trim();
    if (q.length === 0) return 1;
    const parts = q.split(/\s+/);
    if (parts.length === 1) return fieldScore(q, item);
    const whole = Math.max(score(q, item.title), item.name ? score(q, item.name) : 0);
    let weakest = 1000;
    for (const p of parts) {
        const s = fieldScore(p, item);
        if (s === 0) return whole;
        weakest = Math.min(weakest, s);
    }
    return Math.max(whole, weakest);
}
