// Maç sonuçlarından soru üretir. Ağ yoktur; tek başına denenebilir.
export type Goal = { side: 'home' | 'away'; name: string };
export type Match = { league: string; leagueName: string; home: string; away: string; homeScore: number; awayScore: number; day: string; goals: Goal[] };
export type Question = { kind: 'gundem'; question: string; answer: string; wrong: string[]; expires_at: string };

const months = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];
const label = (d: string) => `${Number(d.slice(8, 10))} ${months[Number(d.slice(5, 7)) - 1]}`;

// Aynı maçtan her çalışmada aynı soru çıksın diye rastgelelik maçın kendisinden gelir.
function seeded(text: string) {
  let h = 2166136261;
  for (const c of text) h = Math.imul(h ^ c.codePointAt(0)!, 16777619);
  return () => {
    h = Math.imul(h ^ (h >>> 15), 2246822507);
    h = Math.imul(h ^ (h >>> 13), 3266489909);
    return ((h ^= h >>> 16) >>> 0) / 4294967296;
  };
}

function pick<T>(list: T[], n: number, rnd: () => number): T[] {
  const a = [...list];
  for (let i = a.length - 1; i > 0; i--) {
    const j = Math.floor(rnd() * (i + 1));
    [a[i], a[j]] = [a[j], a[i]];
  }
  return a.slice(0, n);
}

export function questionsFor(matches: Match[], expires: string): Question[] {
  const out: Question[] = [];
  const add = (question: string, answer: string, wrong: string[]) => {
    const w = [...new Set(wrong)].filter((x) => x && x !== answer);
    if (answer && w.length >= 3 && question.length <= 220) out.push({ kind: 'gundem', question, answer, wrong: w.slice(0, 3), expires_at: expires });
  };
  for (const m of matches) {
    const rnd = seeded(`${m.day}${m.home}${m.away}`);
    const when = label(m.day);
    const score = `${m.homeScore}-${m.awayScore}`;
    const near = [[1, 0], [0, 1], [-1, 0], [0, -1], [1, 1], [2, 0], [0, 2], [1, -1], [-1, 1]]
      .map(([a, b]) => [m.homeScore + a, m.awayScore + b])
      .filter(([a, b]) => a >= 0 && b >= 0)
      .map(([a, b]) => `${a}-${b}`);
    add(`${when} günü oynanan ${m.home} – ${m.away} maçı kaç kaç bitti?`, score, pick(near, 3, rnd));
    const names = [...new Set(m.goals.map((g) => g.name).filter(Boolean))];
    const others = [...new Set(matches.flatMap((x) => (x === m ? [] : x.goals.map((g) => g.name))).filter((x) => x && !names.includes(x)))];
    if (m.goals[0]?.name && m.goals.length === m.homeScore + m.awayScore) {
      add(`${when} günü oynanan ${m.home} – ${m.away} maçında ilk golü kim attı?`, m.goals[0].name, [...pick(names.slice(1), 2, rnd), ...pick(others, 3, rnd)]);
    }
  }
  // Farklı galibiyet: aynı günün kazananları arasından.
  const byDay = new Map<string, Match[]>();
  for (const m of matches) byDay.set(`${m.leagueName}|${m.day}`, [...(byDay.get(`${m.leagueName}|${m.day}`) ?? []), m]);
  for (const [key, list] of byDay) {
    const wins = list.filter((m) => m.homeScore !== m.awayScore).map((m) => ({ team: m.homeScore > m.awayScore ? m.home : m.away, by: Math.abs(m.homeScore - m.awayScore) })).sort((a, b) => b.by - a.by);
    if (wins.length < 2 || wins[0].by === wins[1].by || wins[0].by < 2) continue;
    const [league, day] = key.split('|');
    const rest = list.flatMap((m) => [m.home, m.away]).filter((t) => t !== wins[0].team);
    add(`${label(day)} günü ${league} maçlarında en farklı galibiyeti hangi takım aldı?`, wins[0].team, pick(rest, 3, seeded(key)));
  }
  return out;
}

const _r = (v: unknown) => (typeof v === 'object' && v !== null ? v : {}) as Record<string, any>;

export function readMatches(body: unknown, league: string, leagueName: string, names: Record<string, string> = {}): Match[] {
  const out: Match[] = [];
  for (const e of (_r(body).events ?? []) as Record<string, any>[]) {
    const c = _r(e.competitions?.[0]);
    if (_r(_r(_r(e.status).type)).completed !== true) continue;
    const text = `${_r(_r(e.status).type).description ?? ''}`.toLowerCase();
    if (/postpon|cancel|abandon/.test(text)) continue;
    const side = (s: string) => _r((c.competitors ?? []).find((x: Record<string, any>) => x.homeAway === s));
    const h = side('home'), a = side('away');
    const name = (x: Record<string, any>) => { const n = String(_r(x.team).displayName ?? '').trim(); return names[n] ?? n; };
    const hs = Number.parseInt(h.score, 10), as = Number.parseInt(a.score, 10);
    if (!name(h) || !name(a) || !Number.isFinite(hs) || !Number.isFinite(as)) continue;
    const goals: Goal[] = [];
    for (const d of (c.details ?? []) as Record<string, any>[]) {
      if (d.scoringPlay !== true || d.shootout === true) continue;
      goals.push({ side: String(_r(d.team).id) === String(_r(h.team).id) ? 'home' : 'away', name: d.ownGoal === true ? '' : String(d.athletesInvolved?.[0]?.displayName ?? '').trim() });
    }
    // Gün Türkiye saatine göredir.
    const at = new Date(String(e.date));
    if (Number.isNaN(at.getTime())) continue;
    out.push({ league, leagueName, home: name(h), away: name(a), homeScore: hs, awayScore: as, day: new Date(at.getTime() + 3 * 3600_000).toISOString().slice(0, 10), goals });
  }
  return out;
}
