// Edge Function: sync-push
// Ejecuta sync_push_batch con el JWT del operador/admin y, si Tanque 1 (Agua Cruda)
// entra en nivel de riesgo, envía notificación Push vía FCM HTTP v1 a los ADMIN del local.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

interface FcmServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

function base64UrlEncode(input: Uint8Array | string): string {
  const bytes = typeof input === 'string' ? new TextEncoder().encode(input) : input;
  let binary = '';
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

async function getGoogleAccessToken(sa: FcmServiceAccount): Promise<string | null> {
  try {
    const now = Math.floor(Date.now() / 1000);
    const header = base64UrlEncode(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
    const claimSet = base64UrlEncode(
      JSON.stringify({
        iss: sa.client_email,
        scope: 'https://www.googleapis.com/auth/firebase.messaging',
        aud: 'https://oauth2.googleapis.com/token',
        exp: now + 3600,
        iat: now,
      }),
    );

    const pemBody = sa.private_key
      .replace(/-----BEGIN PRIVATE KEY-----/g, '')
      .replace(/-----END PRIVATE KEY-----/g, '')
      .replace(/\s+/g, '');
    const keyDer = Uint8Array.from(atob(pemBody), (c) => c.charCodeAt(0));
    const cryptoKey = await crypto.subtle.importKey(
      'pkcs8',
      keyDer.buffer,
      { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
      false,
      ['sign'],
    );

    const unsigned = `${header}.${claimSet}`;
    const signature = new Uint8Array(
      await crypto.subtle.sign('RSASSA-PKCS1-v1_5', cryptoKey, new TextEncoder().encode(unsigned)),
    );
    const jwt = `${unsigned}.${base64UrlEncode(signature)}`;

    const tokenResp = await fetch('https://oauth2.googleapis.com/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({
        grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
        assertion: jwt,
      }),
    });
    if (!tokenResp.ok) return null;
    const tokenJson = await tokenResp.json();
    return (tokenJson.access_token as string) ?? null;
  } catch {
    return null;
  }
}

async function notifyStoreAdminsRawTankLow(params: {
  storeId: string;
  storeName: string;
  percent: number;
  liters: number;
  adminTokens: string[];
}): Promise<number> {
  const rawSa = Deno.env.get('FCM_SERVICE_ACCOUNT_JSON');
  if (!rawSa || params.adminTokens.length === 0) return 0;

  let sa: FcmServiceAccount;
  try {
    sa = JSON.parse(rawSa);
  } catch {
    return 0;
  }

  const accessToken = await getGoogleAccessToken(sa);
  if (!accessToken) return 0;

  let sent = 0;
  const endpoint = `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;

  for (const token of params.adminTokens) {
    try {
      const resp = await fetch(endpoint, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${accessToken}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          message: {
            token,
            notification: {
              title: `⚠️ Agua Cruda baja en ${params.storeName} (${params.percent}%)`,
              body: `Quedan ~${Math.round(params.liters)} L en Tanque 1. Evalúa pedir camión cisterna.`,
            },
            data: {
              type: 'RAW_TANK_LOW',
              store_id: params.storeId,
              percent: String(params.percent),
              liters: String(Math.round(params.liters)),
            },
          },
        }),
      });
      if (resp.ok) sent++;
    } catch {
      // No interrumpe la sincronización si un dispositivo falla al recibir push.
    }
  }
  return sent;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  if (req.method !== 'POST') {
    return new Response(JSON.stringify({ error: 'Method not allowed' }), {
      status: 405,
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
    });
  }

  try {
    const authHeader = req.headers.get('Authorization') ?? '';
    const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
    const anonKey = Deno.env.get('SUPABASE_ANON_KEY') ?? '';
    const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';

    const body = await req.json();
    const storeId = body.store_id as string | undefined;
    const clientNow = (body.client_now as string | undefined) ?? new Date().toISOString();
    const events = Array.isArray(body.events) ? body.events : [];

    if (!storeId) {
      return new Response(JSON.stringify({ error: 'store_id requerido' }), {
        status: 400,
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      });
    }

    // Ejecuta RPC con el contexto autenticado del usuario (RLS garantizado)
    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader } },
    });

    const { data, error } = await userClient.rpc('sync_push_batch', {
      p_store_id: storeId,
      p_client_now: clientNow,
      p_events: events,
    });

    if (error) {
      return new Response(JSON.stringify({ error: error.message }), {
        status: 400,
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      });
    }

    let pushSentCount = 0;
    if (data?.trigger_raw_low_alert === true && serviceKey) {
      const adminClient = createClient(supabaseUrl, serviceKey);
      const { data: storeRow } = await adminClient
        .from('stores')
        .select('name')
        .eq('id', storeId)
        .single();

      const { data: admins } = await adminClient
        .from('store_members')
        .select('fcm_token')
        .eq('store_id', storeId)
        .eq('role', 'admin')
        .not('fcm_token', 'is', null);

      const tokens = (admins ?? [])
        .map((a) => a.fcm_token as string)
        .filter((t) => t && t.trim().length > 0);

      pushSentCount = await notifyStoreAdminsRawTankLow({
        storeId,
        storeName: (storeRow?.name as string) ?? 'H2O Live',
        percent: Number(data.raw_tank_percent ?? 0),
        liters: Number(data.raw_tank_liters ?? 0),
        adminTokens: tokens,
      });

      if (pushSentCount > 0) {
        await adminClient
          .from('tanks')
          .update({ low_notified_at: new Date().toISOString() })
          .eq('store_id', storeId)
          .eq('id', 'raw_water');
      }
    }

    return new Response(
      JSON.stringify({ ...data, admin_push_sent: pushSentCount }),
      {
        status: 200,
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      },
    );
  } catch (err) {
    return new Response(JSON.stringify({ error: String(err) }), {
      status: 500,
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
    });
  }
});
