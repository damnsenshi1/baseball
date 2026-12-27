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
  const problems: Record<string, number> = {};
  const groups = await Promise.all(leagues.flatMap(([slug, name]) => [0, 1, 2].map(async (back): Promise<Match[]> => {
    try {
      const r = await fetch(`https://site.api.espn.com/apis/site/v2/sports/soccer/${slug}/scoreboard?dates=${day(back)}&limit=100`, { signal: AbortSignal.timeout(12_000), headers: { 'user-agent': 'BASEBALL/1.5 gunun-sorulari' } });
      if (r.ok) return readMatches(await r.json(), slug, name, countries);
      problems[`http_${r.status}`] = (problems[`http_${r.status}`] ?? 0) + 1;
    } catch (e) {
      const k = (e as Error).name || 'hata';
      problems[k] = (problems[k] ?? 0) + 1;
    }
    return [];
  })));
  const rows = questionsFor(groups.flat(), new Date(Date.now() + 4 * 86_400_000).toISOString()).slice(0, 40);
  if (rows.length === 0) return json({ ok: true, matches: groups.flat().length, added: 0, problems });
  const { data, error } = await supabase.from('quiz_questions').upsert(rows, { onConflict: 'question', ignoreDuplicates: true }).select('id');
  if (error) return json({ error: 'insert_failed', details: error.message }, 500);
  return json({ ok: true, matches: groups.flat().length, added: data?.length ?? 0, problems });
});
