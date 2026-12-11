<script>
  import { onMount } from 'svelte';
  import { api } from './api.js';

  let { name } = $props();
  let on = $state(false);
  let busy = $state(true);
  let note = $state('');

  // The camera is always asked; the switch shows what it confirms, never a guess.
  async function ask(enabled) {
    busy = true;
    note = '';
    try {
      const r = await api('/api/light', { name, ...(enabled === undefined ? {} : { enabled }) });
      if (typeof r.enabled !== 'boolean') throw new Error('unavailable');
      on = r.enabled;
      note = '';
    } catch {
      note = 'The camera did not answer. Tap to retry.';
    } finally {
      busy = false;
    }
  }
  onMount(() => ask());
</script>

<label class="light">
  <span>Monitoring light</span>
  <input type="checkbox" role="switch" checked={on} disabled={busy} onchange={(e) => ask(e.currentTarget.checked)} />
  {#if note}<small>{note}</small>{/if}
</label>

<style>
  .light { display: flex; align-items: center; gap: 12px; position: relative; }
  input { appearance: none; width: 48px; height: 28px; border-radius: 999px; background: var(--line); position: relative; cursor: pointer; transition: background .15s; }
  input::after { content: ''; position: absolute; top: 3px; left: 3px; width: 22px; height: 22px; border-radius: 50%; background: #fff; transition: transform .15s; box-shadow: 0 1px 3px rgba(0,0,0,.3); }
  input:checked { background: var(--good); }
  input:checked::after { transform: translateX(20px); }
  input:disabled { opacity: .6; cursor: progress; }
  small { color: var(--muted); position: absolute; top: calc(100% + 6px); right: 0; white-space: nowrap; font-size: .85rem; }
</style>
