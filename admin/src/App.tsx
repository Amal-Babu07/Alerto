import React, { useEffect, useRef, useState } from 'react';
import { collection, doc, onSnapshot, orderBy, query, updateDoc } from 'firebase/firestore';
import { getDb } from './firebase';
import maplibregl, { Map } from 'maplibre-gl';

type Alert = {
  id: string;
  userId: string;
  deviceId: string;
  ts: string;
  receivedAt: string;
  phone?: string;
  contactPhone?: string;
  victimPhone?: string;
  transport?: string;
  location?: { lat: number; lon: number; acc?: number };
  scores: { motion: number; voice: number; fusion: number };
  ack?: boolean;
  resolved?: boolean;
  verificationStatus?: 'pending' | 'calling' | 'messaged' | 'confirmed' | 'cancelled' | 'false_alarm' | 'no_response_assumed';
  cancelRequested?: boolean;
  noResponseAssumedAt?: string;
  victimPingState?: 'idle' | 'pending' | 'notified' | 'cancelled_by_victim' | 'timeout_no_cancel';
  victimPingRequestedAt?: string;
  victimDecisionDeadlineAt?: string;
};

const OSM_STYLE = {
  version: 8,
  glyphs: 'https://demotiles.maplibre.org/font/{fontstack}/{range}.pbf',
  sources: {
    osm: {
      type: 'raster',
      tiles: ['https://tile.openstreetmap.org/{z}/{x}/{y}.png'],
      tileSize: 256,
      attribution: 'Map data © OpenStreetMap contributors',
      maxzoom: 19,
    },
  },
  layers: [
    {
      id: 'osm-base',
      type: 'raster',
      source: 'osm',
    },
  ],
} as const;

const THRISSUR_BOUNDS: [[number, number], [number, number]] = [
  [75.95, 10.20],
  [76.55, 10.85],
];

export default function App() {
  const [alerts, setAlerts] = useState<Alert[]>([]);
  const [uiError, setUiError] = useState('');
  const [mapReady, setMapReady] = useState(false);
  const [mapFallback, setMapFallback] = useState(false);
  const [zoneFilter, setZoneFilter] = useState<'all' | 'north' | 'central' | 'south' | 'east' | 'west'>('all');
  const [verification, setVerification] = useState<
    Record<string, 'pending' | 'calling' | 'messaged' | 'confirmed' | 'cancelled' | 'false_alarm' | 'no_response_assumed'>
  >({});
  const mapRef = useRef<Map | null>(null);
  const mapDiv = useRef<HTMLDivElement | null>(null);
  const markersRef = useRef<maplibregl.Marker[]>([]);
  const focusedAlertIdRef = useRef<string | null>(null);

  const envApiBase = (import.meta.env.VITE_ALERTS_API_BASE as string | undefined)?.trim() ?? '';
  const useFirestoreOnly = (import.meta.env.VITE_USE_FIRESTORE as string | undefined) === 'true';
  const apiBase = useFirestoreOnly ? '' : (envApiBase || `http://${window.location.hostname}:8443`);
  const filteredAlerts = alerts.filter((a) => {
    if (zoneFilter === 'all') return true;
    return getZone(a) === zoneFilter;
  });

  useEffect(() => {
    if (apiBase) {
      let stopped = false;
      const tick = async () => {
        try {
          const res = await fetch(`${apiBase}/api/alerts`);
          const json = await res.json();
          const rows = (json?.alerts ?? []) as Alert[];
          if (!stopped) setAlerts(rows);
          if (!stopped) setUiError('');
        } catch (e: any) {
          setUiError(`Alerts API fetch failed: ${e?.message ?? 'unknown'}`);
        }
      };
      tick();
      const id = window.setInterval(tick, 2000);
      return () => {
        stopped = true;
        window.clearInterval(id);
      };
    }

    const db = getDb();
    const q = query(collection(db, 'alerts'), orderBy('receivedAt', 'desc'));
    const unsub = onSnapshot(q, (snap) => {
      const rows: Alert[] = [];
      snap.forEach((d) => rows.push({ id: d.id, ...(d.data() as any) }));
      setAlerts(rows);
      setUiError('');
    });
    return () => unsub();
  }, []);

  useEffect(() => {
    if (!mapDiv.current || mapRef.current) return;

    const map = new maplibregl.Map({
      container: mapDiv.current,
      style: OSM_STYLE as any,
      center: [76.2144, 10.5276],
      zoom: 10,
      minZoom: 9,
      maxZoom: 16,
      maxBounds: THRISSUR_BOUNDS,
      renderWorldCopies: false,
    });

    mapRef.current = map;
    map.on('load', () => {
      setMapReady(true);
      setMapFallback(false);
      map.fitBounds(THRISSUR_BOUNDS, { padding: 16, duration: 0 });
    });
    map.on('error', (event) => {
      const msg = event?.error?.message ?? 'unknown map error';
      setUiError(`Map error: ${msg}`);
      setMapFallback(true);
    });
    const timeoutId = window.setTimeout(() => {
      const m = mapRef.current;
      if (!m || !m.loaded()) setMapFallback(true);
    }, 6000);

    return () => {
      window.clearTimeout(timeoutId);
      map.remove();
      mapRef.current = null;
    };
  }, []);

  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;

    for (const marker of markersRef.current) marker.remove();
    markersRef.current = [];

    for (const a of filteredAlerts) {
      if (!a.location) continue;
      const el = document.createElement('div');
      el.className = 'alerto-marker';
      if (a.resolved) el.classList.add('is-resolved');
      else if (a.ack) el.classList.add('is-ack');

      const popup = new maplibregl.Popup({
        closeButton: false,
        closeOnClick: false,
        className: 'focus-popup-shell',
      }).setHTML(
        `<div class="focus-popup">
          <strong>${escapeHtml(a.userId || 'Victim')}</strong>
          <span>${escapeHtml(a.deviceId || a.id)}</span>
          <span>${a.location.lat.toFixed(5)}, ${a.location.lon.toFixed(5)}</span>
        </div>`,
      );

      const marker = new maplibregl.Marker({ element: el })
        .setLngLat([a.location.lon, a.location.lat])
        .setPopup(popup)
        .addTo(map);
      markersRef.current.push(marker);
    }

    const newestWithLocation = filteredAlerts.find((a) => a.location && !a.resolved);
    if (newestWithLocation && newestWithLocation.location && focusedAlertIdRef.current !== newestWithLocation.id) {
      focusedAlertIdRef.current = newestWithLocation.id;
      focusAlertOnMap(newestWithLocation);
    }
  }, [filteredAlerts]);

  function escapeHtml(value: string) {
    return value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');
  }

  function focusAlertOnMap(a: Alert) {
    const map = mapRef.current;
    if (!map || !a.location) return;

    map.easeTo({
      center: [a.location.lon, a.location.lat],
      zoom: Math.max(map.getZoom(), 13),
      duration: 700,
    });

    const marker = markersRef.current.find((m) => {
      const ll = m.getLngLat();
      return Math.abs(ll.lng - a.location!.lon) < 1e-7 && Math.abs(ll.lat - a.location!.lat) < 1e-7;
    });
    marker?.togglePopup();
  }

  function getPhone(a: Alert) {
    const raw = a.phone ?? a.contactPhone ?? a.victimPhone;
    if (!raw) return null;
    const cleaned = raw.trim();
    return cleaned.length ? cleaned : null;
  }

  function getZone(a: Alert): 'north' | 'central' | 'south' | 'east' | 'west' | 'unknown' {
    if (!a.location) return 'unknown';
    const { lat, lon } = a.location;
    if (lat >= 10.62) return 'north';
    if (lat <= 10.38) return 'south';
    if (lon <= 76.12) return 'west';
    if (lon >= 76.34) return 'east';
    return 'central';
  }

  function setVerify(id: string, state: 'pending' | 'calling' | 'messaged' | 'confirmed' | 'cancelled' | 'false_alarm' | 'no_response_assumed') {
    setVerification((prev) => ({ ...prev, [id]: state }));
  }

  async function markConfirmed(a: Alert) {
    setVerify(a.id, 'confirmed');
    await mark(a.id, 'ack', true);
  }

  async function markFalseAlarm(a: Alert) {
    setVerify(a.id, 'false_alarm');
    await mark(a.id, 'resolved', true);
  }

  function sendVerifySms(a: Alert, phone: string) {
    setVerify(a.id, 'messaged');
    window.location.href = `sms:${phone}?body=${encodeURIComponent('SOS alert received. Please confirm if you are safe.')}`;
  }

  async function pingVictim(a: Alert) {
    if (!apiBase) return;
    try {
      await fetch(`${apiBase}/api/alerts/${encodeURIComponent(a.id)}/ping-victim`, {
        method: 'POST',
      });
      setVerify(a.id, 'messaged');
    } catch (e: any) {
      setUiError(`Victim ping failed: ${e?.message ?? 'unknown'}`);
    }
  }

  async function mark(id: string, field: 'ack' | 'resolved', value: boolean) {
    if (apiBase) {
      await fetch(`${apiBase}/api/alerts/${encodeURIComponent(id)}`, {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ [field]: value }),
      });
      return;
    }

    const db = getDb();
    await updateDoc(doc(db, 'alerts', id), { [field]: value });
  }

  async function createDemoAlert() {
    if (!apiBase) return;
    try {
      const lat = 10.35 + Math.random() * (10.75 - 10.35);
      const lon = 76.02 + Math.random() * (76.46 - 76.02);
      await fetch(`${apiBase}/api/dev-alert`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          userId: 'demo-victim',
          deviceId: `demo-${Math.floor(Math.random() * 9999)}`,
          source: 'demo',
          phone: '+911234567890',
          location: { lat, lon, acc: 10 },
          scores: { motion: 0.92, voice: 1.0, fusion: 0.97 },
        }),
      });
    } catch (e: any) {
      setUiError(`Demo alert failed: ${e?.message ?? 'unknown'}`);
    }
  }

  const openCount = filteredAlerts.filter((a) => !a.resolved).length;
  const ackCount = filteredAlerts.filter((a) => a.ack && !a.resolved).length;
  const resolvedCount = filteredAlerts.filter((a) => a.resolved).length;
  const timelineRows = filteredAlerts.slice(0, 8);

  return (
    <div className="layout">
      <aside className="sidebar">
        <div className="sidebar-head">
          <h1>Alerto Command</h1>
          <p>{apiBase ? 'API mode' : 'Firestore mode'}</p>
          {uiError ? <p style={{ color: '#ff9bab', marginTop: 8 }}>{uiError}</p> : null}
        </div>

        <div className="kpi-grid">
          <div className="kpi"><span>Open</span><strong>{openCount}</strong></div>
          <div className="kpi"><span>Acknowledged</span><strong>{ackCount}</strong></div>
          <div className="kpi"><span>Resolved</span><strong>{resolvedCount}</strong></div>
        </div>

        <div className="timeline">
          <div className="timeline-head">Live Timeline</div>
          {timelineRows.map((a) => (
            <div className="timeline-row" key={`tl-${a.id}`}>
              <span className={`timeline-dot ${a.resolved ? 'is-resolved' : a.ack ? 'is-ack' : ''}`} />
              <div>
                <strong>{a.userId}</strong>
                <div className="meta">{new Date(a.receivedAt || a.ts).toLocaleTimeString()} {getZone(a)}</div>
              </div>
            </div>
          ))}
        </div>

        <div className="alert-list">
          {filteredAlerts.length === 0 ? (
            <article className="alert-card">
              <div className="row"><strong>No alerts yet</strong></div>
              <div className="meta">Trigger SOS from mobile or use Create Demo SOS button.</div>
            </article>
          ) : null}
          {filteredAlerts.map((a) => {
            const phone = getPhone(a);
            const verifyState = verification[a.id] ?? a.verificationStatus ?? 'pending';
            return (
            <article className="alert-card" key={a.id}>
              <div className="row">
                <strong>{a.userId}</strong>
                <span className={`verify-badge ${verifyState}`}>{verifyState.replace('_', ' ')}</span>
              </div>
              <div className="meta">{a.deviceId}</div>
              <div className="meta">{a.ts} to {a.receivedAt}</div>
              <div className="meta">via {a.transport ?? 'https'}</div>
              <div className="meta">zone {getZone(a)}</div>
              <div className="meta">contact {phone ?? 'not available'}</div>
              <div className="meta">victim notify: {a.victimPingState ?? 'idle'}</div>
              {a.victimDecisionDeadlineAt ? (
                <div className="meta">cancel window until: {new Date(a.victimDecisionDeadlineAt).toLocaleTimeString()}</div>
              ) : null}
              <div className="meta">
                {a.location
                  ? `${a.location.lat.toFixed(5)}, ${a.location.lon.toFixed(5)} +/-${a.location.acc ?? '?'}m`
                  : 'Location unavailable'}
              </div>
              <div className="actions">
                <button
                  className="btn ghost"
                  disabled={!a.location}
                  onClick={() => focusAlertOnMap(a)}
                >
                  Show on map
                </button>
                {phone ? (
                  <>
                    <button className="btn ghost" onClick={() => pingVictim(a)}>Notify victim</button>
                    <button
                      className="btn ghost"
                      onClick={() => sendVerifySms(a, phone)}
                    >
                      Send SMS
                    </button>
                  </>
                ) : null}
                <button className="btn ghost" onClick={() => markConfirmed(a)}>Confirm genuine</button>
                <button className="btn ghost" onClick={() => markFalseAlarm(a)}>Mark false alarm</button>
                <button
                  className={a.ack ? 'btn ghost' : 'btn'}
                  onClick={() => mark(a.id, 'ack', !(a.ack ?? false))}
                >
                  {a.ack ? 'Unack' : 'Acknowledge'}
                </button>
                <button
                  className={a.resolved ? 'btn ghost' : 'btn'}
                  onClick={() => mark(a.id, 'resolved', !(a.resolved ?? false))}
                >
                  {a.resolved ? 'Reopen' : 'Resolve'}
                </button>
              </div>
            </article>
          )})}
        </div>
      </aside>

      <main className="map-wrap">
        <div className="map-header">
          <h2>Thrissur OSM Map</h2>
          <p>
            {mapReady ? 'Real OSM map restricted to Thrissur only' : 'Loading map...'}
          </p>
          <div className="map-tools">
            <select
              className="zone-filter"
              value={zoneFilter}
              onChange={(e) => setZoneFilter(e.target.value as any)}
            >
              <option value="all">All zones</option>
              <option value="north">North</option>
              <option value="central">Central</option>
              <option value="south">South</option>
              <option value="east">East</option>
              <option value="west">West</option>
            </select>
            <button
              className="btn ghost"
              onClick={() => mapRef.current?.fitBounds(THRISSUR_BOUNDS, { padding: 16, duration: 600 })}
            >
              Reset Thrissur
            </button>
            <button
              className="btn ghost"
              onClick={createDemoAlert}
              disabled={!apiBase}
            >
              Create Demo SOS
            </button>
          </div>
        </div>
        <div ref={mapDiv} className="map-view" />
        {mapFallback ? (
          <div className="map-fallback">
            <strong>Live map failed to render on this device</strong>
            <p>Using fallback OSM embed for visibility.</p>
            <iframe
              title="Thrissur OSM Fallback"
              src="https://www.openstreetmap.org/export/embed.html?bbox=75.95%2C10.20%2C76.55%2C10.85&amp;layer=mapnik"
            />
          </div>
        ) : null}
      </main>
    </div>
  );
}
