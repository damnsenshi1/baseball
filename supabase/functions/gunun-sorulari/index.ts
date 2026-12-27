import { createClient } from 'npm:@supabase/supabase-js@2.57.4';
import { countries } from '../match-notify/countries.ts';
import { Match, questionsFor, readMatches } from './sorular.ts';

// Önem sırasıyla: günde en çok 40 soru saklanır, bizim lig hep önce gelir.
const leagues: [string, string][] = [
  ['tur.1', 'Süper Lig'],
  ['uefa.champions', 'Şampiyonlar Ligi'],
  ['uefa.europa', 'Avrupa Ligi'],
  ['uefa.europa.conf', 'Konferans Ligi'],
  ['eng.1', 'Premier Lig'],
  ['esp.1', 'LaLiga'],
  ['ita.1', 'Serie A'],
  ['ger.1', 'Bundesliga'],
  ['fra.1', 'Ligue 1'],
  ['uefa.nations', 'Uluslar Ligi'],
  ['fifa.worldq.uefa', 'Dünya Kupası elemeleri'],
];
const json = (v: unknown, status = 200) => new Response(JSON.stringify(v), { status, headers: { 'content-type': 'application/json; charset=utf-8' } });

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);
  const supabase = createClient(Deno.env.get('SUPABASE_URL') ?? '', Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '', { auth: { persistSession: false, autoRefreshToken: false } });
  const { data: allowed } = await supabase.rpc('check_job_secret', { p_secret: req.headers.get('x-baseball-job-secret') ?? '' });
  if (allowed !== true) return json({ error: 'unauthorized' }, 401);
  const day = (back: number) => new Date(Date.now() - back * 86_400_000).toISOString().slice(0, 10).replaceAll('-', '');
  const groups = await Promise.all(leagues.map(async ([slug, name]): Promise<Match[]> => {
    try {
      const r = await fetch(`https://site.api.espn.com/apis/site/v2/sports/soccer/${slug}/scoreboard?dates=${day(2)}-${day(0)}&limit=100`, { signal: AbortSignal.timeout(12_000) });
      return r.ok ? readMatches(await r.json(), slug, name, countries) : [];
    } catch (_) {
      return [];
    }
  }));
  const rows = questionsFor(groups.flat(), new Date(Date.now() + 4 * 86_400_000).toISOString()).slice(0, 40);
  if (rows.length === 0) return json({ ok: true, matches: groups.flat().length, added: 0 });
  const { data, error } = await supabase.from('quiz_questions').upsert(rows, { onConflict: 'question', ignoreDuplicates: true }).select('id');
  if (error) return json({ error: 'insert_failed', details: error.message }, 500);
  return json({ ok: true, matches: groups.flat().length, added: data?.length ?? 0 });
});
