// Kullanıcı adı + şifre ile giriş. E-posta hiçbir durumda dışarı verilmez.
import { createClient } from 'npm:@supabase/supabase-js@2.57.4';

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'access-control-allow-origin': '*',
      'access-control-allow-headers': 'authorization, x-client-info, apikey, content-type',
    },
  });
const WINDOW_MIN = 15, MAX_USER = 8, MAX_IP = 30;

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return json({});
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);
  const body = await req.json().catch(() => null);
  const username = String(body?.username ?? '').trim().replace(/^@/, '').toLowerCase();
  const password = String(body?.password ?? '');
  if (!/^[a-z0-9_.]{2,40}$/.test(username) || !password || password.length > 200) return json({ error: 'invalid_credentials' }, 401);

  const url = Deno.env.get('SUPABASE_URL')!;
  const options = { auth: { persistSession: false, autoRefreshToken: false } };
  const admin = createClient(url, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, options);
  const ip = (req.headers.get('x-forwarded-for') ?? '').split(',')[0].trim() || 'bilinmiyor';
  const since = new Date(Date.now() - WINDOW_MIN * 60000).toISOString();
  const count = async (column: string, value: string) => {
    const { count, error } = await admin.from('login_attempts').select('id', { count: 'exact', head: true }).eq(column, value).gte('at', since);
    if (error) throw error;
    return count ?? 0;
  };
  try {
    if (await count('username', username) >= MAX_USER || await count('ip', ip) >= MAX_IP) return json({ error: 'too_many_attempts' }, 429);
    const { data: email, error } = await admin.rpc('resolve_login_email', { p_username: username });
    if (error) throw error;
    // Ad yoksa da aynı yol izlenir; cevap ve süre adın var olup olmadığını belli etmesin.
    const client = createClient(url, Deno.env.get('SUPABASE_ANON_KEY')!, options);
    const login = await client.auth.signInWithPassword({ email: String(email || 'yok@example.invalid'), password });
    if (login.error || !login.data.session) {
      if (login.error && login.error.status !== 400) throw login.error;
      await admin.from('login_attempts').insert({ username, ip });
      return json({ error: 'invalid_credentials' }, 401);
    }
    await admin.from('login_attempts').delete().eq('username', username);
    return json({ refresh_token: login.data.session.refresh_token });
  } catch (e) {
    console.error('giris', e);
    return json({ error: 'server_error' }, 500);
  }
});
