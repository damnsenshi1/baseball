import { serve } from "https://deno.land/std@0.224.0/http/server.ts";

const allowedHosts = new Set([
  "www.trtspor.com.tr", "trtspor.com.tr",
  "www.aspor.com.tr", "aspor.com.tr",
  "www.ntvspor.net", "ntvspor.net",
  "www.fanatik.com.tr", "fanatik.com.tr",
  "www.fotomac.com.tr", "fotomac.com.tr",
  "tr.motorsport.com", "www.motorsport.com", "motorsport.com",
  "tesfed.org.tr", "www.tesfed.org.tr",
]);

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors() });
  try {
    const { url, mode } = await req.json();
    const target = new URL(String(url ?? ""));
    if (target.protocol !== "https:" || !allowedHosts.has(target.hostname)) {
      return json({ error: "source_not_allowed" }, 400);
    }
    const upstream = await fetch(target, {
      headers: {
        "user-agent": "Mozilla/5.0 BASEBALL/1.2",
        "accept": "application/rss+xml, application/xml, text/xml, text/html;q=0.9,*/*;q=0.8",
      },
      redirect: "follow",
    });
    if (!upstream.ok) return json({ error: `upstream_${upstream.status}` }, 502);
    const text = await upstream.text();
    if (String(mode ?? "") === "article_meta") {
      const meta = extractArticleMeta(text);
      return json(meta, 200, { "cache-control": "public, max-age=300" });
    }
    return json({ text }, 200, { "cache-control": "public, max-age=120" });
  } catch (e) {
    return json({ error: String(e) }, 500);
  }
});

function cors() {
  return {
    "access-control-allow-origin": "*",
    "access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
  };
}
function json(value: unknown, status = 200, extra: Record<string,string> = {}) {
  return new Response(JSON.stringify(value), {
    status,
    headers: { ...cors(), "content-type": "application/json; charset=utf-8", ...extra },
  });
}

function decodeHtml(s: string) {
  return s.replace(/&amp;/g,"&").replace(/&quot;/g,'"').replace(/&#39;|&apos;/g,"'").replace(/&nbsp;/g," ").replace(/&lt;/g,"<").replace(/&gt;/g,">").replace(/\s+/g," ").trim();
}
function firstMeta(html: string, patterns: RegExp[]) {
  for (const re of patterns) { const m = re.exec(html); if (m?.[1]) return decodeHtml(m[1]); }
  return "";
}
function extractArticleMeta(html: string) {
  const title = firstMeta(html,[/<meta[^>]+property=["']og:title["'][^>]+content=["']([^"']+)["']/i,/<title[^>]*>([^<]+)<\/title>/i]);
  let description = firstMeta(html,[
    /<meta[^>]+property=["']og:description["'][^>]+content=["']([^"']+)["']/i,
    /<meta[^>]+name=["']description["'][^>]+content=["']([^"']+)["']/i,
    /<meta[^>]+name=["']twitter:description["'][^>]+content=["']([^"']+)["']/i,
  ]);
  const image = firstMeta(html,[/<meta[^>]+property=["']og:image["'][^>]+content=["']([^"']+)["']/i]);
  // JSON-LD description bazen RSS özetinden daha ayrıntılıdır; yalnız açıklama alanı okunur, tam articleBody kopyalanmaz.
  try {
    for (const m of html.matchAll(/<script[^>]+type=["']application\/ld\+json["'][^>]*>([\s\S]*?)<\/script>/gi)) {
      const raw=m[1].trim(); if(!raw) continue; const parsed=JSON.parse(raw); const nodes=Array.isArray(parsed)?parsed:[parsed];
      for(const n of nodes){ if(n && typeof n==='object' && typeof n.description==='string' && n.description.trim().length>description.length) description=decodeHtml(n.description); }
    }
  } catch (_) {}
  if(description.length>1200) description=description.slice(0,1200).trim()+"…";
  return { title, description, image };
}
