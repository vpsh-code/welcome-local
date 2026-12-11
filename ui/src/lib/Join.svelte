<script>
  import { onMount, onDestroy } from 'svelte';
  import { setSession } from './api.js';
  import { refresh } from './store.svelte.js';

  // New browser: ask to be let in, show a short code, wait for the owner to approve it elsewhere.
  let code = $state('');
  let state = $state('asking');      // asking | waiting | denied | expired | failed
  let key = $state('');
  let pasteKey = $state(false);
  let id = '';
  let timer;
  let alive = true;

  async function post(path, body) {
    const r = await fetch(path, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body || {}), cache: 'no-store', credentials: 'omit' });
    const data = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(data.error || 'Something went wrong.');
    return data;
  }

  async function ask() {
    state = 'asking';
    try {
      const r = await post('/api/join/request');
      id = r.id; code = r.code; state = 'waiting';
      poll();
    } catch { state = 'failed'; }
  }

  async function poll() {
    if (!alive || state !== 'waiting') return;
    try {
      const r = await post('/api/join/status', { id });
      if (r.state === 'approved' && setSession(r.key)) { await refresh(); return; }
      if (r.state === 'denied') { state = 'denied'; return; }
      if (r.state === 'expired') { state = 'expired'; return; }
    } catch { /* keep trying until it expires */ }
    timer = setTimeout(poll, 1500);
  }

  function useKey(e) {
    e.preventDefault();
    if (setSession(key.trim())) refresh();
  }
  onMount(ask);
  onDestroy(() => { alive = false; clearTimeout(timer); });
</script>

<section class="card narrow">
  {#if state === 'waiting'}
    <h1>Approve this browser</h1>
    <p class="code" aria-label="Code {code}">{code}</p>
    <p class="quiet">Open Welcome on a browser you already use and choose <b>Allow</b> when you see this code.</p>
    <div class="pulse" aria-hidden="true"></div>
  {:else if state === 'asking'}
    <h1>Open Welcome</h1>
    <p class="quiet">One moment…</p>
  {:else}
    <h1>{state === 'denied' ? 'Not allowed' : 'Code expired'}</h1>
    <p class="quiet">{state === 'denied' ? 'That request was declined.' : 'Ask again to get a new code.'}</p>
    <button class="primary" onclick={ask}>Ask again</button>
  {/if}
  <button class="plain" onclick={() => (pasteKey = !pasteKey)}>{pasteKey ? 'Hide' : 'Use a key instead'}</button>
  {#if pasteKey}
    <form onsubmit={useKey}>
      <input type="password" bind:value={key} autocomplete="off" spellcheck="false" maxlength="64" aria-label="Key" />
      <button class="primary" type="submit">Open</button>
    </form>
  {/if}
</section>

<style>
  .card { background: var(--card); border-radius: var(--radius); box-shadow: var(--shadow); padding: 28px; display: grid; gap: 14px; justify-items: center; text-align: center; }
  .narrow { max-width: 420px; margin: 8vh auto; }
  h1 { margin: 0; font-size: 1.6rem; letter-spacing: -.02em; }
  .code { margin: 4px 0; font-size: 2.6rem; font-weight: 600; letter-spacing: .12em; font-variant-numeric: tabular-nums; }
  .quiet { color: var(--muted); margin: 0; }
  .primary { background: var(--accent); color: var(--accent-ink); border: 0; border-radius: 999px; padding: 12px 22px; font-weight: 600; }
  .plain { background: none; border: 0; color: var(--accent); padding: 6px; }
  form { display: grid; gap: 10px; width: 100%; }
  input { padding: 13px 14px; border-radius: 12px; border: 1px solid var(--line); background: var(--bg); font-size: 1rem; color: var(--ink); }
  .pulse { width: 22px; height: 22px; border-radius: 50%; background: var(--accent); opacity: .3; animation: pulse 1.4s ease-in-out infinite; }
  @keyframes pulse { 50% { transform: scale(1.4); opacity: .1; } }
</style>
