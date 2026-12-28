import { createClient } from 'npm:@supabase/supabase-js@2.57.4';
import { importPKCS8, SignJWT } from 'npm:jose@6.1.0';

type PushRecord = {
  id: string;
  user_id: string;
  title: string;
  body: string;
  data?: Record<string, unknown> | null;
  sent_at?: string | null;
  created_at?: string | null;
};

type TokenRow = { id: string; token: string };

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8' },
  });

const requiredEnv = (name: string) => Deno.env.get(name) ?? '';

// Telefonda kopyalanırken tire, boşluk, satır sonu ve başlık yazısı değişebiliyor; anahtar gövdesi aynı kalır.
// Gövde her zaman "MII" ile başlar ve kendi uzunluğunu taşır, fazlalık buna göre ayıklanır.
export function pem(raw: string): string {
  let body = raw.replace(/\\[nr]/g, '').replace(/[^A-Za-z0-9+/=]/g, '');
  const start = body.indexOf('MII');
  if (start > 0) body = body.slice(start);
  // Ters bölüleri düşmüş "\n": her 64 karakterde bir fazladan "n".
  if (/^(.{64}n){20}/.test(body)) body = body.replace(/(.{64})n/g, '$1');
  if (body.startsWith('MII')) {
    const head = atob(body.slice(0, 8));
    const bytes = 4 + head.charCodeAt(2) * 256 + head.charCodeAt(3);
    body = body.slice(0, Math.ceil(bytes / 3) * 4);
  }
  return `-----BEGIN PRIVATE KEY-----\n${body.match(/.{1,64}/g)?.join('\n') ?? ''}\n-----END PRIVATE KEY-----`;
}

// Firebase konsolundan indirilen hizmet hesabı dosyasının tamamı tek gizli değerdir.
function serviceAccount(): { projectId: string; email: string; key: string } | null {
  try {
    const a = JSON.parse(requiredEnv('FIREBASE_SERVICE_ACCOUNT'));
    if (!a.project_id || !a.client_email || !a.private_key) return null;
    return { projectId: a.project_id, email: a.client_email, key: pem(String(a.private_key)) };
  } catch {
    return null;
  }
}

async function firebaseAccessToken(
  firebaseClientEmail: string,
  firebasePrivateKey: string,
): Promise<string> {
  const oauthAudience = 'https://oauth2.googleapis.com/token';
  const key = await importPKCS8(firebasePrivateKey, 'RS256');
  const assertion = await new SignJWT({
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
  })
    .setProtectedHeader({ alg: 'RS256', typ: 'JWT' })
    .setIssuer(firebaseClientEmail)
    .setSubject(firebaseClientEmail)
    .setAudience(oauthAudience)
    .setIssuedAt()
    .setExpirationTime('1h')
    .sign(key);

  const tokenResponse = await fetch(oauthAudience, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }),
  });
  const tokenJson = await tokenResponse.json().catch(() => ({}));
  const accessToken = String(tokenJson?.access_token ?? '');
  if (!tokenResponse.ok || !accessToken) {
    throw new Error(`firebase_access_token_failed:${JSON.stringify(tokenJson).slice(0, 500)}`);
  }
  return accessToken;
}

async function sendOne(
  supabase: ReturnType<typeof createClient>,
  firebaseProjectId: string,
  accessToken: string,
  outbox: PushRecord,
): Promise<{ ok: boolean; sent: number; failed: number; reason?: string }> {
  if (outbox.sent_at) return { ok: true, sent: 0, failed: 0, reason: 'already_sent' };
  // Anlık çağrı ile dakikalık iş aynı kaydı iki kez göndermesin.
  const { data: claimed } = await supabase
    .from('push_outbox')
    .update({ sent_at: new Date().toISOString() })
    .eq('id', outbox.id)
    .is('sent_at', null)
    .select('id');
  if (!claimed?.length) return { ok: true, sent: 0, failed: 0, reason: 'already_sent' };

  const { data: tokenRows, error: tokenError } = await supabase
    .from('push_device_tokens')
    .select('id,token')
    .eq('user_id', outbox.user_id)
    .eq('is_active', true);

  if (tokenError) {
    await supabase.from('push_outbox').update({ sent_at: null, error: tokenError.message }).eq('id', outbox.id);
    return { ok: false, sent: 0, failed: 1, reason: 'token_query_failed' };
  }

  const tokens = (tokenRows ?? []) as TokenRow[];
  if (tokens.length === 0) {
    await supabase.from('push_outbox').update({ error: 'no_active_tokens' }).eq('id', outbox.id);
    return { ok: true, sent: 0, failed: 0, reason: 'no_active_tokens' };
  }

  const dataPayload: Record<string, string> = {};
  for (const [key, value] of Object.entries(outbox.data ?? {})) {
    if (value === null || value === undefined) continue;
    dataPayload[key] = typeof value === 'string' ? value : JSON.stringify(value);
  }
  dataPayload.outbox_id = outbox.id;

  // Gol ayrı kanaldan, spikerin gol sesiyle gelir. Kanalı olmayan eski sürümlerde Android genel kanalı kullanır.
  const goal = dataPayload.type === 'goal';
  let sent = 0;
  const failures: string[] = [];
  const invalidTokenIds: string[] = [];

  for (const row of tokens) {
    const response = await fetch(
      `https://fcm.googleapis.com/v1/projects/${firebaseProjectId}/messages:send`,
      {
        method: 'POST',
        headers: {
          authorization: `Bearer ${accessToken}`,
          'content-type': 'application/json',
        },
        body: JSON.stringify({
          message: {
            token: row.token,
            notification: {
              title: outbox.title,
              body: outbox.body,
            },
            data: dataPayload,
            android: {
              priority: 'HIGH',
              notification: {
                channel_id: goal ? 'baseball_goal_2' : 'baseball_general',
                icon: 'ic_stat_baseball',
                color: '#00264C',
                sound: goal ? 'gooool' : 'default',
                ...(dataPayload.type === 'dm' ? { tag: `dm-${dataPayload.peer_id}` } : {}),
              },
            },
          },
        }),
      },
    );

    const text = await response.text();
    if (response.ok) {
      sent += 1;
      continue;
    }

    failures.push(`${response.status}:${text.slice(0, 240)}`);
    const upper = text.toUpperCase();
    if (
      response.status === 404 ||
      upper.includes('UNREGISTERED') ||
      upper.includes('REGISTRATION_TOKEN_NOT_REGISTERED') ||
      upper.includes('NOT A VALID FCM REGISTRATION TOKEN')
    ) {
      invalidTokenIds.push(row.id);
    }
  }

  if (invalidTokenIds.length > 0) {
    await supabase
      .from('push_device_tokens')
      .update({ is_active: false, updated_at: new Date().toISOString() })
      .in('id', invalidTokenIds);
  }

  const errorText = failures.length > 0 ? failures.join(' | ').slice(0, 2000) : null;
  // Geçici hatada kayıt yeniden kuyruğa döner; geçersiz cihazlar zaten kapatıldı.
  const retry = sent === 0 && failures.length > invalidTokenIds.length;
  await supabase.from('push_outbox').update({ error: errorText, ...(retry ? { sent_at: null } : {}) }).eq('id', outbox.id);

  return { ok: sent > 0 || failures.length === 0, sent, failed: failures.length };
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);

  const supabaseUrl = requiredEnv('SUPABASE_URL');
  const serviceRole = requiredEnv('SUPABASE_SERVICE_ROLE_KEY');
  if (!supabaseUrl || !serviceRole) return json({ error: 'missing_server_env' }, 500);
  const supabase = createClient(supabaseUrl, serviceRole, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: allowed } = await supabase.rpc('check_job_secret', { p_secret: req.headers.get('x-baseball-push-secret') ?? '' });
  if (allowed !== true) return json({ error: 'unauthorized' }, 401);

  const account = serviceAccount();
  if (!account) return json({ error: 'missing_firebase_service_account' }, 503);
  const firebaseProjectId = account.projectId;

  const payload = await req.json().catch(() => ({}));
  let accessToken = '';
  try {
    accessToken = await firebaseAccessToken(account.email, account.key);
  } catch (error) {
    // Anahtarın kendisi değil, yalnızca biçimi yazılır.
    return json({ error: String(error), key_length: account.key.length, starts_ok: account.key.includes('-----\nMII') }, 500);
  }

  // R16.5: webhook bozuk/kurulmamış olsa bile dakikalık match-notify worker'ı
  // pending outbox kayıtlarını batch modunda FCM'e yollar. 15 saniye gecikme,
  // çalışan Database Webhook ile yarışıp çift push üretme ihtimalini azaltır.
  if (payload?.batch === true) {
    const olderThan = new Date(Date.now() - 15_000).toISOString();
    const { data: rows, error } = await supabase
      .from('push_outbox')
      .select('id,user_id,title,body,data,sent_at,created_at')
      .is('sent_at', null)
      .lt('created_at', olderThan)
      .gt('created_at', new Date(Date.now() - 45 * 60_000).toISOString())
      .order('created_at', { ascending: true })
      .limit(60);
    if (error) return json({ error: 'batch_query_failed', details: error.message }, 500);

    let sent = 0;
    let failed = 0;
    const details: Array<Record<string, unknown>> = [];
    for (const row of (rows ?? []) as PushRecord[]) {
      const result = await sendOne(supabase, firebaseProjectId, accessToken, row);
      sent += result.sent;
      failed += result.failed;
      details.push({ id: row.id, ...result });
    }
    return json({ ok: failed === 0, processed: rows?.length ?? 0, sent, failed, details });
  }

  const candidate = (payload?.record ?? payload) as Partial<PushRecord>;
  const outboxId = String(candidate?.id ?? payload?.outbox_id ?? '');
  if (!outboxId) return json({ error: 'missing_outbox_id' }, 400);

  const { data: outbox, error: outboxError } = await supabase
    .from('push_outbox')
    .select('id,user_id,title,body,data,sent_at,created_at')
    .eq('id', outboxId)
    .maybeSingle();

  if (outboxError || !outbox) {
    return json({ error: 'outbox_not_found', details: outboxError?.message }, 404);
  }

  const result = await sendOne(
    supabase,
    firebaseProjectId,
    accessToken,
    outbox as PushRecord,
  );
  return json(result, result.ok ? 200 : 500);
});
