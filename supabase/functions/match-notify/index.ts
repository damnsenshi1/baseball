import { createClient } from 'npm:@supabase/supabase-js@2.57.4';
import { countries } from './countries.ts';

type FavoriteRow = { user_id: string; team: string };
type PrefRow = {
  user_id: string;
  all_enabled?: boolean;
  matches?: boolean;
  match_starting?: boolean;
  match_started?: boolean;
  goal?: boolean;
  opponent_goal?: boolean;
  halftime?: boolean;
  red_card?: boolean;
  match_end?: boolean;
};
type EventState = {
  event_id: string;
  sport: string;
  league: string;
  home_name: string;
  away_name: string;
  home_score: number;
  away_score: number;
  phase: string;
  status_text: string | null;
  start_at: string | null;
  red_card_keys: string[] | null;
};
type ParsedEvent = {
  eventId: string;
  sport: string;
  league: string;
  homeName: string;
  awayName: string;
  homeScore: number;
  awayScore: number;
  phase: 'pre' | 'in' | 'post';
  statusText: string;
  startAt: string | null;
  clock: string;
  redCards: RedCard[];
  goals: Goal[];
};
type Goal = { side: 'home' | 'away'; name: string };
type RedCard = {
  key: string;
  side: 'home' | 'away' | 'unknown';
  text: string;
  clock: string;
};
type Competition = { sport: string; league: string };

type NotifyType =
  | 'match_starting'
  | 'match_started'
  | 'goal'
  | 'opponent_goal'
  | 'halftime'
  | 'red_card'
  | 'match_end';

const PROJECT_COMPETITIONS: Competition[] = [
  { sport: 'soccer', league: 'tur.1' },
  { sport: 'soccer', league: 'uefa.champions_qual' },
  { sport: 'soccer', league: 'uefa.europa_qual' },
  { sport: 'soccer', league: 'uefa.europa.conf_qual' },
  { sport: 'soccer', league: 'uefa.champions' },
  { sport: 'soccer', league: 'uefa.europa' },
  { sport: 'soccer', league: 'uefa.europa.conf' },
  { sport: 'soccer', league: 'eng.1' },
  { sport: 'soccer', league: 'esp.1' },
  { sport: 'soccer', league: 'ita.1' },
  { sport: 'soccer', league: 'ger.1' },
  { sport: 'soccer', league: 'fra.1' },
  { sport: 'soccer', league: 'ned.1' },
  { sport: 'soccer', league: 'por.1' },
  { sport: 'soccer', league: 'club.friendly' },
  { sport: 'soccer', league: 'fifa.friendly' },
  { sport: 'soccer', league: 'fifa.worldq.uefa' },
  { sport: 'soccer', league: 'uefa.nations' },
  { sport: 'soccer', league: 'tur.cup' },
  { sport: 'soccer', league: 'uefa.super_cup' },
  { sport: 'soccer', league: 'eng.fa' },
  { sport: 'soccer', league: 'eng.league_cup' },
  { sport: 'soccer', league: 'esp.copa_del_rey' },
  { sport: 'soccer', league: 'esp.super_cup' },
  { sport: 'soccer', league: 'ita.coppa_italia' },
  { sport: 'soccer', league: 'ita.super_cup' },
  { sport: 'soccer', league: 'ger.dfb_pokal' },
  { sport: 'soccer', league: 'fra.coupe_de_france' },
  { sport: 'basketball', league: 'nba' },
  { sport: 'baseball', league: 'mlb' },
  { sport: 'football', league: 'nfl' },
  { sport: 'hockey', league: 'nhl' },
];

const aliasMap: Record<string, string> = {
  'bayern munih': 'bayern munich',
  'bayern munchen': 'bayern munich',
  'inter': 'internazionale',
  'ac milan': 'milan',
  'basaksehir': 'istanbul basaksehir',
  'istanbul basaksehir fk': 'istanbul basaksehir',
  'fenerbahce beko': 'fenerbahce',
  'anadolu efes': 'anadolu efes',
  'los angeles lakers': 'la lakers',
  'los angeles dodgers': 'la dodgers',
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8' },
  });

function normalize(value: string): string {
  let x = String(value ?? '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/ı/g, 'i')
    .replace(/[^a-z0-9]+/g, ' ')
    .replace(/\b(fc|fk|sk|cf|afc|sc|club|kulubu|kulubu|spor)\b/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  if (aliasMap[x]) x = aliasMap[x];
  return x;
}

function teamMatches(favorite: string, actual: string): boolean {
  const a = normalize(favorite);
  const b = normalize(actual);
  if (!a || !b) return false;
  if (a === b) return true;
  if (aliasMap[a] === b || aliasMap[b] === a) return true;
  // Uzun isimlerde güvenli substring toleransı: "Istanbul Basaksehir" / "Basaksehir".
  return a.length >= 7 && b.length >= 7 && (a.includes(b) || b.includes(a));
}

function numberScore(value: unknown): number {
  const n = Number.parseInt(String(value ?? '').trim(), 10);
  return Number.isFinite(n) ? n : 0;
}

function firstMap(value: unknown): Record<string, unknown> {
  if (!Array.isArray(value) || value.length === 0 || typeof value[0] !== 'object' || value[0] === null) return {};
  return value[0] as Record<string, unknown>;
}

function sideOf(competitors: Record<string, unknown>[], side: 'home' | 'away'): Record<string, unknown> {
  const exact = competitors.find((c) => String(c.homeAway ?? '') === side);
  if (exact) return exact;
  if (competitors.length === 0) return {};
  return competitors[side === 'home' ? 0 : Math.min(1, competitors.length - 1)] ?? {};
}

function teamName(c: Record<string, unknown>): string {
  const team = (typeof c.team === 'object' && c.team !== null ? c.team : {}) as Record<string, unknown>;
  const name = String(team.displayName ?? team.shortDisplayName ?? team.name ?? '').trim();
  return countries[name] ?? name;
}

function teamId(c: Record<string, unknown>): string {
  const team = (typeof c.team === 'object' && c.team !== null ? c.team : {}) as Record<string, unknown>;
  return String(team.id ?? c.id ?? '').trim();
}

function parseRedCards(
  competition: Record<string, unknown>,
  homeId: string,
  awayId: string,
): RedCard[] {
  const details = Array.isArray(competition.details) ? competition.details : [];
  const out: RedCard[] = [];
  for (const raw of details) {
    if (typeof raw !== 'object' || raw === null) continue;
    const d = raw as Record<string, unknown>;
    const typeObj = (typeof d.type === 'object' && d.type !== null ? d.type : {}) as Record<string, unknown>;
    const typeText = `${String(typeObj.text ?? '')} ${String(typeObj.description ?? '')} ${String(d.text ?? '')}`.toLowerCase();
    if (!(typeText.includes('red card') || typeText.includes('redcard'))) continue;
    const clockObj = (typeof d.clock === 'object' && d.clock !== null ? d.clock : {}) as Record<string, unknown>;
    const clock = String(clockObj.displayValue ?? d.clock ?? '').trim();
    const teamObj = (typeof d.team === 'object' && d.team !== null ? d.team : {}) as Record<string, unknown>;
    const tid = String(teamObj.id ?? '').trim();
    const athleteObj = (typeof d.athlete === 'object' && d.athlete !== null ? d.athlete : {}) as Record<string, unknown>;
    const athlete = String(athleteObj.displayName ?? athleteObj.shortName ?? '').trim();
    const key = String(d.id ?? `${tid}|${clock}|${athlete}|${typeText}`).trim();
    out.push({
      key,
      side: tid && tid === homeId ? 'home' : tid && tid === awayId ? 'away' : 'unknown',
      text: athlete || 'Kırmızı kart',
      clock,
    });
  }
  return out;
}

// Golü atanlar. Kendi kalesine atılan golde ad yazılmaz.
function parseGoals(competition: Record<string, unknown>, homeId: string, awayId: string): Goal[] {
  const out: Goal[] = [];
  for (const d of (Array.isArray(competition.details) ? competition.details : []) as Record<string, any>[]) {
    if (d?.scoringPlay !== true) continue;
    const tid = String(d.team?.id ?? '');
    if (tid !== homeId && tid !== awayId) continue;
    out.push({ side: tid === homeId ? 'home' : 'away', name: d.ownGoal === true ? '' : String(d.athletesInvolved?.[0]?.displayName ?? '').trim() });
  }
  return out;
}

// "57'" → "57. dakika", "90'+3'" → "90+3. dakika". Başka biçimler yazılmaz.
function minute(clock: string): string {
  const m = clock.match(/^(\d{1,3})'(?:\s*\+\s*(\d{1,2})'?)?$/);
  return m ? `, ${m[1]}${m[2] ? `+${m[2]}` : ''}. dakika` : '';
}

function parseEvent(raw: Record<string, unknown>, sport: string, league: string): ParsedEvent | null {
  const eventId = String(raw.id ?? '').trim();
  if (!eventId) return null;
  const competition = firstMap(raw.competitions);
  const competitors = (Array.isArray(competition.competitors) ? competition.competitors : [])
    .filter((x) => typeof x === 'object' && x !== null)
    .map((x) => x as Record<string, unknown>);
  if (competitors.length < 2) return null;
  const home = sideOf(competitors, 'home');
  const away = sideOf(competitors, 'away');
  const status = (typeof raw.status === 'object' && raw.status !== null ? raw.status : {}) as Record<string, unknown>;
  const statusType = (typeof status.type === 'object' && status.type !== null ? status.type : {}) as Record<string, unknown>;
  const rawState = String(statusType.state ?? '').toLowerCase();
  const completed = statusType.completed === true || rawState === 'post';
  const phase: 'pre' | 'in' | 'post' = completed ? 'post' : rawState === 'in' ? 'in' : 'pre';
  const statusText = `${String(statusType.description ?? '')} ${String(statusType.shortDetail ?? '')} ${String(statusType.detail ?? '')}`.trim();
  const clock = String(status.displayClock ?? statusType.shortDetail ?? '').trim();
  const homeId = teamId(home);
  const awayId = teamId(away);
  return {
    eventId,
    sport,
    league,
    homeName: teamName(home),
    awayName: teamName(away),
    homeScore: numberScore(home.score),
    awayScore: numberScore(away.score),
    phase,
    statusText,
    startAt: String(raw.date ?? '').trim() || null,
    clock,
    redCards: parseRedCards(competition, homeId, awayId),
    goals: parseGoals(competition, homeId, awayId),
  };
}

function isHalftime(e: ParsedEvent): boolean {
  const x = `${e.statusText} ${e.clock}`.toLowerCase();
  return x.includes('half time') || x.includes('halftime') || /(^|\s)ht($|\s)/.test(x) || x.includes('devre arasi');
}

function prefAllows(pref: PrefRow | undefined, type: NotifyType): boolean {
  if (!pref) return true;
  if (pref.all_enabled === false || pref.matches === false) return false;
  if (type === 'match_starting') return pref.match_starting !== false;
  if (type === 'match_started') return pref.match_started !== false;
  if (type === 'goal') return pref.goal !== false;
  if (type === 'opponent_goal') return pref.opponent_goal !== false;
  if (type === 'halftime') return pref.halftime !== false;
  if (type === 'red_card') return pref.red_card !== false;
  if (type === 'match_end') return pref.match_end !== false;
  return true;
}

function scoreText(e: ParsedEvent): string {
  return `${e.homeName} ${e.homeScore}–${e.awayScore} ${e.awayName}`;
}

function favoriteSide(team: string, e: ParsedEvent): 'home' | 'away' | null {
  if (teamMatches(team, e.homeName)) return 'home';
  if (teamMatches(team, e.awayName)) return 'away';
  return null;
}

// Kaynak golü skordan sonra yazabiliyor; ad yalnızca sayılar tutuyorsa eklenir.
function scorer(e: ParsedEvent, side: 'home' | 'away'): string {
  const list = e.goals.filter((g) => g.side === side);
  const last = list[list.length - 1];
  return last?.name && list.length === (side === 'home' ? e.homeScore : e.awayScore) ? `. ${last.name}` : '';
}

async function fetchScoreboard(c: Competition): Promise<ParsedEvent[]> {
  const url = `https://site.api.espn.com/apis/site/v2/sports/${c.sport}/${c.league}/scoreboard?limit=100`;
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 9000);
  try {
    const r = await fetch(url, { signal: controller.signal, headers: { 'user-agent': 'BASEBALL/1.2 match-notify' } });
    if (!r.ok) return [];
    const body = await r.json().catch(() => ({}));
    const events = Array.isArray(body?.events) ? body.events : [];
    return events
      .filter((x: unknown) => typeof x === 'object' && x !== null)
      .map((x: unknown) => parseEvent(x as Record<string, unknown>, c.sport, c.league))
      .filter((x: ParsedEvent | null): x is ParsedEvent => x !== null);
  } catch (_) {
    return [];
  } finally {
    clearTimeout(timer);
  }
}

type ExtraRow = {
  id: string; home: string; away: string; starts_at: string; phase: string; phase_at: string;
  home_score: number; away_score: number;
};

// Kaynaklarda bulunmayan, yönetimden girilen maçlar (ör. Süper Kupa).
function extraEvent(m: ExtraRow): ParsedEvent {
  const passed = Math.max(0, Math.floor((Date.now() - Date.parse(m.phase_at)) / 60_000)) + 1;
  const part = m.phase === 'h1' ? [0, 45] : m.phase === 'h2' ? [45, 90] : m.phase === 'et' ? [90, 120] : null;
  const at = part ? part[0] + passed : 0;
  const clock = !part ? '' : at > part[1] ? `${part[1]}'+${at - part[1]}'` : `${at}'`;
  return {
    eventId: `bb-${m.id}`,
    sport: 'soccer',
    league: 'bb',
    homeName: m.home,
    awayName: m.away,
    homeScore: m.home_score,
    awayScore: m.away_score,
    phase: m.phase === 'pre' ? 'pre' : m.phase === 'post' ? 'post' : 'in',
    statusText: m.phase === 'ht' ? 'Halftime' : clock,
    startAt: m.starts_at,
    clock,
    redCards: [],
    goals: [],
  };
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);
  const given = req.headers.get('x-baseball-job-secret') ?? '';
  const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
  const serviceRole = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
  if (!supabaseUrl || !serviceRole) return json({ error: 'missing_supabase_env' }, 500);
  const supabase = createClient(supabaseUrl, serviceRole, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: allowed } = await supabase.rpc('check_job_secret', { p_secret: given });
  if (allowed !== true) return json({ error: 'unauthorized' }, 401);
  const startedAt = new Date();
  // Dakikalık iş bütün ligleri, yirmi saniyelik iş yalnızca oynanan maçların liglerini tarar.
  const payload = await req.json().catch(() => ({}));
  let competitions = PROJECT_COMPETITIONS;
  const { data: extraRows } = await supabase
    .from('extra_matches')
    .select('id,home,away,starts_at,phase,phase_at,home_score,away_score')
    .neq('phase', 'off')
    .gte('starts_at', new Date(Date.now() - 6 * 3600_000).toISOString())
    .lte('starts_at', new Date(Date.now() + 3600_000).toISOString());
  const extras = ((extraRows ?? []) as ExtraRow[]).map(extraEvent);
  if (payload?.live === true) {
    const { data: playing } = await supabase
      .from('match_notification_state')
      .select('sport,league')
      .or(`phase.eq.in,and(phase.eq.pre,start_at.lte.${startedAt.toISOString()})`)
      .gt('checked_at', new Date(Date.now() - 5 * 60_000).toISOString());
    const now = new Set((playing ?? []).map((x) => `${x.sport}/${x.league}`));
    competitions = PROJECT_COMPETITIONS.filter((c) => now.has(`${c.sport}/${c.league}`));
    if (competitions.length === 0 && extras.length === 0) return json({ ok: true, live: 0 });
  }

  const runInsert = payload?.live === true ? { data: null } : await supabase
    .from('match_notification_runs')
    .insert({ started_at: startedAt.toISOString(), status: 'running' })
    .select('id')
    .maybeSingle();
  const runId = String((runInsert.data as { id?: string } | null)?.id ?? '');

  try {
    const [{ data: favorites, error: favError }, { data: prefs, error: prefError }] = await Promise.all([
      supabase.from('user_favorite_teams').select('user_id,team'),
      supabase
        .from('push_notification_preferences')
        .select('user_id,all_enabled,matches,match_starting,match_started,goal,opponent_goal,halftime,red_card,match_end'),
    ]);
    if (favError) throw new Error(`favorite_query:${favError.message}`);
    if (prefError) throw new Error(`preference_query:${prefError.message}`);

    const favoriteRows = (favorites ?? []) as FavoriteRow[];
    const prefMap = new Map<string, PrefRow>();
    for (const p of (prefs ?? []) as PrefRow[]) prefMap.set(p.user_id, p);

    // Kimse favori takım seçmediyse spor API'lerini boşuna çağırma; yine push batch fallback'i çalıştır.
    const groups = favoriteRows.length === 0
      ? []
      : await Promise.all(competitions.map((c) => fetchScoreboard(c)));
    const events = [...groups.flat(), ...extras];

    const stateIds = events.map((e) => e.eventId);
    const oldStateMap = new Map<string, EventState>();
    if (stateIds.length > 0) {
      const { data: states, error: stateError } = await supabase
        .from('match_notification_state')
        .select('event_id,sport,league,home_name,away_name,home_score,away_score,phase,status_text,start_at,red_card_keys')
        .in('event_id', stateIds);
      if (stateError) throw new Error(`state_query:${stateError.message}`);
      for (const s of (states ?? []) as EventState[]) oldStateMap.set(s.event_id, s);
    }

    let notificationCount = 0;
    let matchedEvents = 0;

    const notify = async (
      userId: string,
      event: ParsedEvent,
      type: NotifyType,
      dedupeKey: string,
      message: string,
    ) => {
      if (!prefAllows(prefMap.get(userId), type)) return;
      const { data: claimed, error: claimError } = await supabase
        .from('match_notification_deliveries')
        .insert({ user_id: userId, event_id: event.eventId, notification_type: type, dedupe_key: dedupeKey })
        .select('id')
        .maybeSingle();
      if (claimError) {
        // unique violation = daha önce gönderilmiş. Başka hata varsa run loguna taşınır.
        if (String(claimError.code ?? '') === '23505') return;
        throw new Error(`delivery_claim:${claimError.message}`);
      }
      if (!claimed) return;
      const { error } = await supabase.from('notifications').insert({
        user_id: userId,
        actor_id: null,
        type,
        message,
        is_read: false,
      });
      if (error) {
        await supabase.from('match_notification_deliveries').delete().eq('id', claimed.id);
        throw new Error(`notification_insert:${error.message}`);
      }
      notificationCount += 1;
    };

    for (const event of events) {
      const interested = favoriteRows
        .map((f) => ({ ...f, side: favoriteSide(f.team, event) }))
        .filter((x) => x.side !== null) as Array<FavoriteRow & { side: 'home' | 'away' }>;
      if (interested.length === 0) continue;
      matchedEvents += 1;

      const prev = oldStateMap.get(event.eventId);
      const now = Date.now();
      const startMs = event.startAt ? Date.parse(event.startAt) : Number.NaN;
      const startsSoon = event.phase === 'pre' && Number.isFinite(startMs) && startMs >= now - 60_000 && startMs <= now + 15 * 60_000;

      for (const fav of interested) {
        if (startsSoon) {
          const minutes = Math.max(0, Math.round((startMs - now) / 60_000));
          await notify(
            fav.user_id,
            event,
            'match_starting',
            'starting-soon',
            `${event.homeName} – ${event.awayName} ${minutes <= 1 ? 'birazdan' : `${minutes} dakika içinde`} başlıyor`,
          );
        }

        if (prev && prev.phase === 'pre' && event.phase === 'in') {
          await notify(fav.user_id, event, 'match_started', 'started', `Maç başladı: ${event.homeName} – ${event.awayName}`);
        }

        if (prev) {
          // Basketbolda her sayıda bildirim gitmesin; gol yalnızca futbol ve hokeyde.
          const goals = event.sport === 'soccer' || event.sport === 'hockey';
          if (goals && event.homeScore > prev.home_score) {
            const type: NotifyType = fav.side === 'home' ? 'goal' : 'opponent_goal';
            const prefix = type === 'goal' ? `${fav.team} gol attı:` : 'Rakip gol attı:';
            await notify(fav.user_id, event, type, `home-goal:${event.homeScore}`, `${prefix} ${scoreText(event)}${minute(event.clock)}${scorer(event, 'home')}`);
          }
          if (goals && event.awayScore > prev.away_score) {
            const type: NotifyType = fav.side === 'away' ? 'goal' : 'opponent_goal';
            const prefix = type === 'goal' ? `${fav.team} gol attı:` : 'Rakip gol attı:';
            await notify(fav.user_id, event, type, `away-goal:${event.awayScore}`, `${prefix} ${scoreText(event)}${minute(event.clock)}${scorer(event, 'away')}`);
          }

          const prevHalf = `${prev.status_text ?? ''}`.toLowerCase();
          const prevWasHalftime = prevHalf.includes('half time') || prevHalf.includes('halftime') || /(^|\s)ht($|\s)/.test(prevHalf) || prevHalf.includes('devre arasi');
          if (!prevWasHalftime && isHalftime(event)) {
            await notify(fav.user_id, event, 'halftime', 'halftime', `Devre arası: ${scoreText(event)}`);
          }

          if (prev.phase !== 'post' && event.phase === 'post') {
            await notify(fav.user_id, event, 'match_end', 'finished', `Maç bitti: ${scoreText(event)}`);
          }

          const oldRed = new Set(prev.red_card_keys ?? []);
          for (const card of event.redCards) {
            if (oldRed.has(card.key)) continue;
            const team = card.side === 'home' ? event.homeName : card.side === 'away' ? event.awayName : 'Maçta';
            await notify(
              fav.user_id,
              event,
              'red_card',
              `red:${card.key}`,
              `${team} kırmızı kart gördü${card.text && card.text !== 'Kırmızı kart' ? `: ${card.text}` : ''}${minute(card.clock)}`,
            );
          }
        }
      }

      const redKeys = event.redCards.map((x) => x.key);
      const { error: upsertError } = await supabase.from('match_notification_state').upsert({
        event_id: event.eventId,
        sport: event.sport,
        league: event.league,
        home_name: event.homeName,
        away_name: event.awayName,
        home_score: event.homeScore,
        away_score: event.awayScore,
        phase: event.phase,
        status_text: event.statusText,
        start_at: event.startAt,
        red_card_keys: redKeys,
        checked_at: new Date().toISOString(),
      }, { onConflict: 'event_id' });
      if (upsertError) throw new Error(`state_upsert:${upsertError.message}`);
    }

    // Webhook kurulmamışsa bile sosyal/DM/maç outbox'ları en geç sonraki cron turunda gönderilsin.
    let pushBatch: unknown = null;
    const { count: pending } = await supabase
      .from('push_outbox')
      .select('id', { count: 'exact', head: true })
      .is('sent_at', null)
      .gt('created_at', new Date(Date.now() - 45 * 60_000).toISOString());
    if (pending) {
      const response = await fetch(`${supabaseUrl}/functions/v1/fcm-push`, {
        method: 'POST',
        headers: {
          'content-type': 'application/json',
          'x-baseball-push-secret': given,
        },
        body: JSON.stringify({ batch: true }),
      }).catch(() => null);
      if (response) pushBatch = await response.json().catch(() => ({ status: response.status }));
    }

    if (runId) {
      await supabase.from('match_notification_runs').update({
        finished_at: new Date().toISOString(),
        status: 'ok',
        competitions_checked: competitions.length,
        events_seen: events.length,
        favorite_matches_seen: matchedEvents,
        notifications_created: notificationCount,
        details: { favorites: favoriteRows.length, push_batch: pushBatch },
      }).eq('id', runId);
    }

    return json({
      ok: true,
      competitions: competitions.length,
      events: events.length,
      favorites: favoriteRows.length,
      matched_events: matchedEvents,
      notifications_created: notificationCount,
      push_batch: pushBatch,
    });
  } catch (error) {
    const message = String(error);
    if (runId) {
      await supabase.from('match_notification_runs').update({
        finished_at: new Date().toISOString(),
        status: 'error',
        error: message.slice(0, 2000),
      }).eq('id', runId);
    }
    return json({ error: 'match_notify_failed', details: message }, 500);
  }
});
