// Session key arrives in the URL fragment of the private launcher link.
let session = '';
try {
  const fragment = location.hash.slice(1);
  if (/^[0-9a-f]{64}$/.test(fragment)) {
    session = fragment;
    localStorage.setItem('welcome-session', session);
    history.replaceState(null, '', '/');
  } else {
    session = localStorage.getItem('welcome-session') || '';
  }
} catch {
  session = '';
}

export const hasSession = () => /^[0-9a-f]{64}$/.test(session);
export function setSession(value) {
  if (!/^[0-9a-f]{64}$/.test(value)) return false;
  session = value;
  try { localStorage.setItem('welcome-session', value); } catch {}
  return true;
}

export async function api(path, body) {
  if (!hasSession()) throw new Error('Open the private link from the launcher.');
  const headers = { 'X-Netatmo-Session': session };
  const options = { headers, cache: 'no-store', credentials: 'omit', redirect: 'error' };
  if (body !== undefined) {
    options.method = 'POST';
    headers['Content-Type'] = 'application/json';
    options.body = JSON.stringify(body);
  }
  const response = await fetch(path, options);
  let data = {};
  try { data = await response.json(); } catch {}
  if (!response.ok) throw new Error(data.error || 'Something went wrong.');
  return data;
}
