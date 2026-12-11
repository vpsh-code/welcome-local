import { api, hasSession } from './api.js';

export const app = $state({
  booted: false,
  needsSession: false,
  running: false,
  starting: false,
  cameras: [],
  ports: null,
  host: null,
  error: '',
});

export const nav = $state({ view: 'home', id: '' });
export const go = (view, id = '') => { nav.view = view; nav.id = id; };

export const friendly = (name) =>
  name.replaceAll('_', ' ').replace(/\b[a-z]/g, (c) => c.toUpperCase());

function apply(state) {
  app.running = !!state.running;
  app.cameras = state.cameras || [];
  app.ports = state.ports || null;
}

export async function refresh() {
  if (!hasSession()) { app.needsSession = true; app.booted = true; return; }
  app.needsSession = false;
  try {
    apply(await api('/api/state'));
    app.error = '';
  } catch (e) {
    app.error = e.message;
  }
  app.booted = true;
}

export async function startService() {
  app.starting = true;
  try { apply(await api('/api/install', {})); app.error = ''; }
  catch (e) { app.error = e.message; }
  finally { app.starting = false; }
}

export async function loadHost() {
  try { app.host = (await api('/api/host', {})).ip; } catch { app.host = null; }
}
