import 'dotenv/config';
import express from 'express';
import dgram from 'node:dgram';
import base32 from 'hi-base32';
import crypto from 'node:crypto';
import { decryptAesGcmB64 } from './crypto.js';
import { db } from './firebase.js';

const app = express();
app.use(express.json({ limit: '64kb' }));
app.use(express.urlencoded({ extended: false }));

// Basic CORS for local admin dev + preflight.
app.use((req, res, next) => {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET,POST,PATCH,OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  if (req.method === 'OPTIONS') return res.sendStatus(204);
  return next();
});

// In-memory alerts store (used for local testing when Firebase is not configured).
const memoryAlerts = [];
const DEFAULT_VERIFY_MESSAGE =
  'Alerto SOS received. Please reply or call back to confirm you are safe.';
const cancelTokens = new Map();
const verificationTimers = new Map();
const victimDecisionTimers = new Map();

app.get('/health', (_, res) => res.json({ ok: true }));

app.post('/api/sos', async (req, res) => {
  try {
    const { n, c, t } = req.body || {};
    if (!n || !c || !t) return res.status(400).json({ error: 'invalid' });

    const json = decryptAesGcmB64({
      keyB64: process.env.ALERTO_AES256_KEY_B64,
      nB64: n,
      cB64: c,
      tB64: t,
    });

    const payload = JSON.parse(json);
    await persistAlert(payload, 'https');
    return res.json({ ok: true });
  } catch (e) {
    return res.status(400).json({ error: 'bad_payload' });
  }
});

app.get('/api/alerts', async (_req, res) => {
  // Always serve from memory for local testing; Firestore-backed admin remains available via Firebase.
  const rows = [...memoryAlerts].sort(
    (a, b) => new Date(b.receivedAt).getTime() - new Date(a.receivedAt).getTime(),
  );
  return res.json({ alerts: rows });
});

app.patch('/api/alerts/:id', async (req, res) => {
  const { id } = req.params;
  const { ack, resolved } = req.body || {};
  const idx = memoryAlerts.findIndex((a) => a.id === id);
  if (idx >= 0) {
    if (typeof ack === 'boolean') memoryAlerts[idx].ack = ack;
    if (typeof resolved === 'boolean') {
      memoryAlerts[idx].resolved = resolved;
      if (resolved) {
        clearVerificationTimer(memoryAlerts[idx].id);
        clearVictimDecisionTimer(memoryAlerts[idx].id);
      }
    }
    return res.json({ ok: true, alert: memoryAlerts[idx] });
  }
  return res.status(404).json({ error: 'not_found' });
});

app.post('/api/alerts/:id/ping-victim', async (req, res) => {
  const { id } = req.params;
  const idx = memoryAlerts.findIndex((a) => a.id === id);
  if (idx < 0) return res.status(404).json({ error: 'not_found' });

  memoryAlerts[idx].victimPingRequestedAt = new Date().toISOString();
  memoryAlerts[idx].victimPingState = 'pending';
  memoryAlerts[idx].victimDecisionDeadlineAt = new Date(
    Date.now() + getVictimDecisionTimeoutMs(),
  ).toISOString();
  startVictimDecisionTimer(memoryAlerts[idx].id);
  return res.json({ ok: true, alert: memoryAlerts[idx] });
});

app.post('/api/alerts/:id/victim-ack', async (req, res) => {
  const { id } = req.params;
  const idx = memoryAlerts.findIndex((a) => a.id === id);
  if (idx < 0) return res.status(404).json({ error: 'not_found' });

  memoryAlerts[idx].victimPingAcknowledgedAt = new Date().toISOString();
  memoryAlerts[idx].victimPingState = 'notified';
  return res.json({ ok: true, alert: memoryAlerts[idx] });
});

app.post('/api/alerts/:id/victim-cancel', async (req, res) => {
  const { id } = req.params;
  const idx = memoryAlerts.findIndex((a) => a.id === id);
  if (idx < 0) return res.status(404).json({ error: 'not_found' });

  memoryAlerts[idx].resolved = true;
  memoryAlerts[idx].ack = false;
  memoryAlerts[idx].cancelRequested = true;
  memoryAlerts[idx].verificationStatus = 'cancelled';
  memoryAlerts[idx].victimPingState = 'cancelled_by_victim';
  memoryAlerts[idx].victimCancelledAt = new Date().toISOString();
  clearVerificationTimer(memoryAlerts[idx].id);
  clearVictimDecisionTimer(memoryAlerts[idx].id);
  return res.json({ ok: true, alert: memoryAlerts[idx] });
});

app.get('/api/alerts/cancel/:token', async (req, res) => {
  const { token } = req.params;
  const entry = cancelTokens.get(token);
  if (!entry) {
    return res.status(404).send('Invalid or expired cancel link.');
  }
  if (Date.now() > entry.expiresAt) {
    cancelTokens.delete(token);
    return res.status(410).send('Cancel link expired.');
  }

  const idx = memoryAlerts.findIndex((a) => a.id === entry.alertId);
  if (idx >= 0) {
    memoryAlerts[idx].resolved = true;
    memoryAlerts[idx].ack = false;
    memoryAlerts[idx].cancelRequested = true;
    memoryAlerts[idx].verificationStatus = 'cancelled';
    memoryAlerts[idx].victimPingState = 'cancelled_by_victim';
  }
  clearVerificationTimer(entry.alertId);
  clearVictimDecisionTimer(entry.alertId);
  cancelTokens.delete(token);
  return res.send('SOS cancelled successfully. If this was a real emergency, trigger SOS again.');
});

app.post('/api/whatsapp/reply', async (req, res) => {
  const body = String(req.body?.Body || '').trim().toUpperCase();
  const from = normalizePhone(req.body?.From || '');
  if (!from) return res.status(200).send('OK');
  if (body !== 'CANCEL') return res.status(200).send('OK');

  const idx = memoryAlerts.findIndex((a) => {
    if (a.resolved) return false;
    const phone = normalizePhone(a.phone) || normalizePhone(a.contactPhone) || normalizePhone(a.victimPhone);
    return phone === from;
  });

  if (idx >= 0) {
    memoryAlerts[idx].resolved = true;
    memoryAlerts[idx].ack = false;
    memoryAlerts[idx].cancelRequested = true;
    memoryAlerts[idx].verificationStatus = 'cancelled';
    memoryAlerts[idx].victimPingState = 'cancelled_by_victim';
  }
  clearVerificationTimer(memoryAlerts[idx]?.id);
  clearVictimDecisionTimer(memoryAlerts[idx]?.id);
  return res.status(200).send('OK');
});

// Dev-only helper to inject a plain alert without encryption.
app.post('/api/dev-alert', async (req, res) => {
  try {
    const now = new Date().toISOString();
    const payload = req.body || {};
    const lat = Number(payload?.location?.lat ?? 10.5276);
    const lon = Number(payload?.location?.lon ?? 76.2144);

    await persistAlert(
      {
        userId: payload.userId || 'demo-user',
        deviceId: payload.deviceId || 'demo-device',
        ts: payload.ts || now,
        source: payload.source || 'dev',
        phone: payload.phone || '+911234567890',
        location: {
          lat,
          lon,
          acc: Number(payload?.location?.acc ?? 12),
        },
        scores: {
          motion: Number(payload?.scores?.motion ?? 0.8),
          voice: Number(payload?.scores?.voice ?? 1),
          fusion: Number(payload?.scores?.fusion ?? 0.95),
        },
      },
      'dev',
    );
    return res.json({ ok: true });
  } catch (e) {
    return res.status(400).json({ error: 'bad_dev_payload' });
  }
});

const port = process.env.PORT || 8443;
const host = process.env.HOST || '0.0.0.0';
app.listen(port, host, () => {
  console.log(`HTTP listening on ${host}:${port}`);
});

const enableUdp = process.env.ENABLE_UDP === 'true';
const udpPort = Number(process.env.UDP_PORT || 5353);

if (enableUdp) {
  const udpServer = dgram.createSocket('udp4');
  udpServer.on('error', (err) => console.error('UDP error', err));
  udpServer.on('message', async (msg, rinfo) => {
    try {
      const packed = Buffer.from(base32.decode(msg.toString('utf8'))).toString('utf8');
      const { n, c, t } = JSON.parse(packed);

      const json = decryptAesGcmB64({
        keyB64: process.env.ALERTO_AES256_KEY_B64,
        nB64: n,
        cB64: c,
        tB64: t,
      });
      const payload = JSON.parse(json);
      payload.transport = `udp${udpPort}`;
      payload.sender = rinfo.address;
      await persistAlert(payload, `udp${udpPort}`);
    } catch (e) {
    }
  });
  udpServer.bind(udpPort, () => console.log(`UDP listening on :${udpPort}`));
}

async function persistAlert(payload, transport) {
  const doc = {
    ...payload,
    transport,
    receivedAt: new Date().toISOString(),
    verificationStatus: 'pending',
    victimPingState: 'idle',
  };

  const id = `m-${Date.now()}-${Math.random().toString(16).slice(2)}`;
  const stored = { id, ...doc };
  memoryAlerts.push(stored);
  if (memoryAlerts.length > 500) memoryAlerts.shift();

  try {
    await db.collection('alerts').add(doc);
  } catch (e) {
    console.warn('Firestore write failed, continuing in memory mode');
  }

  await notifyEmergency(stored);
}

function parseJsonList(raw, fallback = []) {
  if (!raw) return fallback;
  try {
    const parsed = JSON.parse(raw);
    if (Array.isArray(parsed)) return parsed;
    return fallback;
  } catch {
    return fallback;
  }
}

function normalizePhone(phone) {
  if (!phone) return null;
  const normalized = String(phone).trim().replace(/[^\d+]/g, '');
  return normalized.length > 6 ? normalized : null;
}

function collectTrustedContacts(alert) {
  const payloadContacts = Array.isArray(alert?.trustedContacts)
    ? alert.trustedContacts
    : [];
  const envContacts = parseJsonList(process.env.ALERTO_CONTACTS_JSON, []);
  const merged = [...payloadContacts, ...envContacts]
    .map((item) => (typeof item === 'string' ? { phone: item } : item))
    .map((item) => ({
      name: item?.name ? String(item.name) : 'Trusted contact',
      phone: normalizePhone(item?.phone),
      method: item?.method ? String(item.method).toLowerCase() : 'sms',
    }))
    .filter((item) => item.phone);

  const unique = [];
  const seen = new Set();
  for (const contact of merged) {
    if (seen.has(contact.phone)) continue;
    seen.add(contact.phone);
    unique.push(contact);
  }
  return unique;
}

async function notifyEmergency(alert) {
  const tasks = [];
  const contacts = collectTrustedContacts(alert);
  const victimPhone =
    normalizePhone(alert.phone) ||
    normalizePhone(alert.contactPhone) ||
    normalizePhone(alert.victimPhone);

  if (contacts.length > 0) {
    const message = buildNotificationMessage(alert, {
      mode: 'contact',
      victimPhone,
    });
    for (const contact of contacts) {
      tasks.push(sendSms(contact.phone, message));
    }
  }

  if (process.env.ALERTO_CONTACTS_WEBHOOK_URL) {
    tasks.push(
      postWebhook(process.env.ALERTO_CONTACTS_WEBHOOK_URL, {
        type: 'trusted_contacts_alert',
        alert,
      }),
    );
  }

  if (process.env.ALERTO_AUTHORITIES_WEBHOOK_URL) {
    tasks.push(
      postWebhook(process.env.ALERTO_AUTHORITIES_WEBHOOK_URL, {
        type: 'authorities_alert',
        alert,
      }),
    );
  }

  if (victimPhone && process.env.ALERTO_SEND_VERIFY_SMS === 'true') {
    tasks.push(sendSms(victimPhone, process.env.ALERTO_VERIFY_SMS_TEXT || DEFAULT_VERIFY_MESSAGE));
  }

  if (victimPhone && process.env.ALERTO_SEND_WHATSAPP === 'true') {
    const token = issueCancelToken(alert.id);
    const base =
      process.env.ALERTO_PUBLIC_BASE_URL ||
      `http://localhost:${process.env.PORT || 8443}`;
    const cancelUrl = `${base}/api/alerts/cancel/${encodeURIComponent(token)}`;
    const message =
      `ALERTO SOS detected.\nUser: ${alert.userId || 'unknown'}\n` +
      `Location: ${alert?.location ? `${Number(alert.location.lat).toFixed(5)}, ${Number(alert.location.lon).toFixed(5)}` : 'unavailable'}\n` +
      `If this is false alarm, reply CANCEL or tap: ${cancelUrl}`;
    tasks.push(sendWhatsApp(victimPhone, message));
    startNoResponseTimer(alert.id);
  }

  if (tasks.length === 0) return;
  await Promise.allSettled(tasks);
}

function issueCancelToken(alertId) {
  const token = crypto.randomBytes(18).toString('base64url');
  cancelTokens.set(token, {
    alertId,
    expiresAt: Date.now() + 30 * 60 * 1000,
  });
  return token;
}

function clearVerificationTimer(alertId) {
  if (!alertId) return;
  const handle = verificationTimers.get(alertId);
  if (!handle) return;
  clearTimeout(handle);
  verificationTimers.delete(alertId);
}

function clearVictimDecisionTimer(alertId) {
  if (!alertId) return;
  const handle = victimDecisionTimers.get(alertId);
  if (!handle) return;
  clearTimeout(handle);
  victimDecisionTimers.delete(alertId);
}

function getVictimDecisionTimeoutMs() {
  const sec = Number(process.env.ALERTO_VICTIM_CANCEL_TIMEOUT_SEC || 120);
  return Number.isFinite(sec) && sec > 0 ? sec * 1000 : 120000;
}

function startVictimDecisionTimer(alertId) {
  clearVictimDecisionTimer(alertId);
  const timeoutMs = getVictimDecisionTimeoutMs();
  const handle = setTimeout(async () => {
    victimDecisionTimers.delete(alertId);
    const idx = memoryAlerts.findIndex((a) => a.id === alertId);
    if (idx < 0) return;
    if (memoryAlerts[idx].resolved || memoryAlerts[idx].cancelRequested) return;

    memoryAlerts[idx].victimPingState = 'timeout_no_cancel';
    memoryAlerts[idx].victimDecisionTimedOutAt = new Date().toISOString();
    memoryAlerts[idx].verificationStatus = 'no_response_assumed';
    if (process.env.ALERTO_ASSUME_EMERGENCY_ON_NO_RESPONSE !== 'false') {
      await escalateNoResponse(memoryAlerts[idx]);
    }
  }, timeoutMs);
  victimDecisionTimers.set(alertId, handle);
}

function startNoResponseTimer(alertId) {
  clearVerificationTimer(alertId);
  const sec = Number(process.env.ALERTO_VERIFY_TIMEOUT_SEC || 120);
  const timeoutMs = Number.isFinite(sec) && sec > 0 ? sec * 1000 : 120000;
  const handle = setTimeout(async () => {
    verificationTimers.delete(alertId);
    const idx = memoryAlerts.findIndex((a) => a.id === alertId);
    if (idx < 0) return;

    // If cancelled/resolved already, do not escalate.
    if (memoryAlerts[idx].resolved || memoryAlerts[idx].cancelRequested) return;

    memoryAlerts[idx].verificationStatus = 'no_response_assumed';
    memoryAlerts[idx].noResponseAssumedAt = new Date().toISOString();
    if (process.env.ALERTO_ASSUME_EMERGENCY_ON_NO_RESPONSE !== 'false') {
      await escalateNoResponse(memoryAlerts[idx]);
    }
  }, timeoutMs);
  verificationTimers.set(alertId, handle);
}

async function escalateNoResponse(alert) {
  const tasks = [];
  if (process.env.ALERTO_AUTHORITIES_WEBHOOK_URL) {
    tasks.push(
      postWebhook(process.env.ALERTO_AUTHORITIES_WEBHOOK_URL, {
        type: 'no_response_assumed_emergency',
        alert,
      }),
    );
  }

  const contacts = collectTrustedContacts(alert);
  if (contacts.length > 0) {
    const msg =
      `ALERTO escalation: no cancel response from victim.\n` +
      `User: ${alert.userId || 'unknown'}\n` +
      `Location: ${alert?.location ? `${Number(alert.location.lat).toFixed(5)}, ${Number(alert.location.lon).toFixed(5)}` : 'unavailable'}\n` +
      `Treat as potential emergency.`;
    for (const c of contacts) {
      tasks.push(sendSms(c.phone, msg));
      if (process.env.ALERTO_SEND_WHATSAPP === 'true') {
        tasks.push(sendWhatsApp(c.phone, msg));
      }
    }
  }
  if (tasks.length === 0) return;
  await Promise.allSettled(tasks);
}

function buildNotificationMessage(alert, { mode, victimPhone }) {
  const coords = alert?.location
    ? `${Number(alert.location.lat).toFixed(5)}, ${Number(alert.location.lon).toFixed(5)}`
    : 'unavailable';
  const source = alert?.source || 'unknown';
  const id = alert?.id || 'unknown';
  const victim = alert?.userId || 'unknown';
  const verifySuffix =
    mode === 'contact' && victimPhone ? ` Victim: ${victimPhone}.` : '';
  return `ALERTO SOS: user=${victim}, source=${source}, location=${coords}, alertId=${id}.${verifySuffix}`;
}

async function postWebhook(url, payload) {
  try {
    const res = await fetch(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(payload),
    });
    if (!res.ok) {
      console.warn(`Webhook failed: ${url} (${res.status})`);
    }
  } catch (e) {
    console.warn(`Webhook error: ${url}`);
  }
}

async function sendSms(to, body) {
  const sid = process.env.TWILIO_ACCOUNT_SID;
  const token = process.env.TWILIO_AUTH_TOKEN;
  const from = process.env.TWILIO_FROM_NUMBER;
  if (!sid || !token || !from) return;

  const endpoint = `https://api.twilio.com/2010-04-01/Accounts/${sid}/Messages.json`;
  const auth = Buffer.from(`${sid}:${token}`).toString('base64');
  const form = new URLSearchParams({
    To: to,
    From: from,
    Body: body,
  });

  try {
    const res = await fetch(endpoint, {
      method: 'POST',
      headers: {
        Authorization: `Basic ${auth}`,
        'Content-Type': 'application/x-www-form-urlencoded',
      },
      body: form.toString(),
    });
    if (!res.ok) {
      console.warn(`Twilio SMS failed for ${to}: ${res.status}`);
    }
  } catch (e) {
    console.warn(`Twilio SMS error for ${to}`);
  }
}

async function sendWhatsApp(to, body) {
  const sid = process.env.TWILIO_ACCOUNT_SID;
  const token = process.env.TWILIO_AUTH_TOKEN;
  const fromRaw = process.env.TWILIO_WHATSAPP_FROM || process.env.TWILIO_FROM_NUMBER;
  if (!sid || !token || !fromRaw) return;

  const endpoint = `https://api.twilio.com/2010-04-01/Accounts/${sid}/Messages.json`;
  const auth = Buffer.from(`${sid}:${token}`).toString('base64');
  const from = fromRaw.startsWith('whatsapp:') ? fromRaw : `whatsapp:${fromRaw}`;
  const toWa = to.startsWith('whatsapp:') ? to : `whatsapp:${to}`;
  const form = new URLSearchParams({
    To: toWa,
    From: from,
    Body: body,
  });

  try {
    const res = await fetch(endpoint, {
      method: 'POST',
      headers: {
        Authorization: `Basic ${auth}`,
        'Content-Type': 'application/x-www-form-urlencoded',
      },
      body: form.toString(),
    });
    if (!res.ok) {
      console.warn(`Twilio WhatsApp failed for ${toWa}: ${res.status}`);
    }
  } catch (e) {
    console.warn(`Twilio WhatsApp error for ${toWa}`);
  }
}
