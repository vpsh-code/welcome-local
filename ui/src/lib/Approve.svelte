<script>
  import { onMount, onDestroy } from 'svelte';
  import { api } from './api.js';

  // Trusted browser: when another browser asks to join, show its code and let the owner decide.
  let pending = $state(null);
  let timer;
  let alive = true;
  async function look() {
    try { pending = (await api('/api/join/pending', {})).request; } catch { pending = null; }
    if (alive) timer = setTimeout(look, 3000);
  }
  async function decide(allow) {
    const code = pending.code;
    pending = null;
    try { await api('/api/join/decide', { code, allow }); } catch { /* it expired */ }
  }
  onMount(look);
  onDestroy(() => { alive = false; clearTimeout(timer); });
</script>

{#if pending}
  <div class="scrim" role="alertdialog" aria-label="Allow a new browser?">
    <div class="sheet">
      <h2>Allow a new browser?</h2>
      <p class="code">{pending.code}</p>
      <p class="quiet">Only allow it if this code is showing in the browser you just opened.</p>
      <div class="row">
        <button class="primary" onclick={() => decide(true)}>Allow</button>
        <button class="plain" onclick={() => decide(false)}>Deny</button>
      </div>
    </div>
  </div>
{/if}

<style>
  .scrim { position: fixed; inset: 0; background: rgba(0,0,0,.35); display: grid; place-items: center; z-index: 10; padding: 16px; }
  .sheet { background: var(--card); border-radius: var(--radius); box-shadow: var(--shadow); padding: 26px; max-width: 380px; width: 100%; display: grid; gap: 10px; justify-items: center; text-align: center; }
  h2 { margin: 0; }
  .code { margin: 2px 0; font-size: 2.4rem; font-weight: 600; letter-spacing: .12em; font-variant-numeric: tabular-nums; }
  .quiet { color: var(--muted); margin: 0; }
  .row { display: flex; gap: 12px; align-items: center; }
  .primary { background: var(--accent); color: var(--accent-ink); border: 0; border-radius: 999px; padding: 12px 24px; font-weight: 600; }
  .plain { background: none; border: 0; color: var(--accent); padding: 8px; }
</style>
