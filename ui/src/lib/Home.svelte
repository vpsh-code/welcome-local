<script>
  import { app, go, friendly, refresh } from './store.svelte.js';
  import { api } from './api.js';

  let editing = $state(false);      // long-press (touch) or the Edit button shows the minus badges
  let asking = $state('');          // name awaiting confirmation
  let problem = $state('');
  let pressTimer;
  const press = () => { pressTimer = setTimeout(() => { editing = true; }, 600); };
  const release = () => clearTimeout(pressTimer);
  let offerForce = $state(false);   // the camera did not answer: offer to remove it here anyway
  let busy = $state(false);
  async function remove(name, force = false) {
    busy = true; problem = '';
    try { await api('/api/remove', { name, force }); asking = ''; offerForce = false; await refresh(); if (!app.cameras.length) editing = false; }
    catch (e) { if (/did not answer/i.test(e.message)) offerForce = true; else problem = e.message; }
    finally { busy = false; }
  }
  const ask = (name) => { asking = name; offerForce = false; problem = ''; };
</script>

<svelte:window onkeydown={(e) => { if (e.key === 'Escape') asking = ''; }} />

{#if app.cameras.length === 0}
  <section class="empty">
    <svg width="96" height="96" viewBox="0 0 96 96" aria-hidden="true"><rect x="34" y="12" width="28" height="64" rx="14" fill="none" stroke="currentColor" stroke-width="3"/><circle cx="48" cy="30" r="6" fill="currentColor"/></svg>
    <h1>Add your first camera</h1>
    <button class="primary" onclick={() => go('add')}>Add a camera</button>
  </section>
{:else}
  <div class="stage">
  <div class="grid">
    {#each app.cameras as cam (cam.name)}
      <div class="slot" class:editing>
        <button class="tile" onclick={() => (editing ? (editing = false) : go('camera', cam.name))}
          onpointerdown={press} onpointerup={release} onpointerleave={release} onpointercancel={release}>
          <span class="art" aria-hidden="true">
            <svg width="40" height="40" viewBox="0 0 40 40"><rect x="13" y="5" width="14" height="30" rx="7" fill="none" stroke="currentColor" stroke-width="2"/><circle cx="20" cy="14" r="3" fill="currentColor"/></svg>
          </span>
          <span class="name">{friendly(cam.name)}</span>
          <span class="meta">{cam.imported ? 'Imported stream' : 'Local'}{cam.enhanced ? ' · Enhanced audio' : ''}</span>
        </button>
        {#if !cam.imported}
          <button class="minus" aria-label="Release {friendly(cam.name)}" onclick={() => ask(cam.name)}>
            <svg width="12" height="12" viewBox="0 0 14 14" aria-hidden="true"><path d="M2 7h10" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"/></svg>
          </button>
        {/if}
      </div>
    {/each}
  </div>
  {#if asking}
    <div class="scrim" role="presentation" onclick={(e) => { if (e.target === e.currentTarget) asking = ''; }}>
      <div class="sheet" role="alertdialog" aria-modal="true" aria-label="Release {friendly(asking)}?">
        {#if offerForce}
          <strong>{friendly(asking)} did not answer</strong>
          <p>Turn it on and try again. If you reset it yourself, or it is gone, remove it here.</p>
          <div class="row">
            <button class="solid" disabled={busy} onclick={() => remove(asking)}>Try again</button>
            <button class="plain danger-text" disabled={busy} onclick={() => remove(asking, true)}>Remove anyway</button>
            <button class="plain" onclick={() => (asking = '')}>Cancel</button>
          </div>
        {:else}
          <strong>Release {friendly(asking)}?</strong>
          <p>It becomes free to add on another computer or app. No reset needed. The camera must be on.</p>
          <div class="row">
            <button class="solid" disabled={busy} onclick={() => remove(asking)}>{busy ? 'Releasing…' : 'Release'}</button>
            <button class="plain" disabled={busy} onclick={() => (asking = '')}>Cancel</button>
          </div>
        {/if}
        {#if problem}<p class="err">{problem}</p>{/if}
      </div>
    </div>
  {/if}
  {#if editing}<button class="plain done" onclick={() => (editing = false)}>Done</button>{/if}
  </div>
{/if}

<style>
  /* Cameras sit in the middle of the page: one centred, two side by side, more wrap. */
  .stage { min-height: 60vh; display: grid; place-items: center; }
  .grid { display: flex; flex-wrap: wrap; justify-content: center; gap: 20px; }
  .tile { width: min(320px, 100%); text-align: left; background: var(--card); border: 0; border-radius: var(--radius); box-shadow: var(--shadow); padding: 22px; display: grid; gap: 6px; transition: transform .15s; }
  .tile:hover { transform: translateY(-2px); }
  .art { color: var(--muted); }
  .name { font-weight: 600; font-size: 1.1rem; }
  .meta { color: var(--muted); font-size: .9rem; }
  .empty { min-height: 60vh; display: grid; align-content: center; justify-items: center; gap: 18px; color: var(--muted); }
  .empty h1 { color: var(--ink); margin: 0; }
  .primary { background: var(--accent); color: var(--accent-ink); border: 0; border-radius: 999px; padding: 12px 24px; font-weight: 600; }
  .slot { position: relative; width: min(320px, 100%); display: grid; }
  .slot .tile { width: 100%; }
  .minus { position: absolute; top: -7px; left: -7px; width: 24px; height: 24px; border-radius: 50%; border: 1px solid var(--line); background: var(--card); color: var(--muted); display: grid; place-items: center; opacity: 0; transform: scale(.7); transition: opacity .15s, transform .15s; box-shadow: var(--shadow); }
  .slot:hover .minus, .slot:focus-within .minus, .slot.editing .minus { opacity: 1; transform: scale(1); }
  .slot.editing .tile { animation: wiggle .28s ease-in-out infinite alternate; }
  @keyframes wiggle { from { transform: rotate(-.7deg); } to { transform: rotate(.7deg); } }
  .scrim { position: fixed; inset: 0; z-index: 10; display: grid; place-items: center; padding: 20px; background: rgba(0,0,0,.4); }
  .sheet { width: min(340px, 100%); box-sizing: border-box; display: grid; gap: 10px; text-align: left; padding: 24px; background: var(--card); border-radius: var(--radius); box-shadow: 0 12px 40px rgba(0,0,0,.35); }
  .sheet strong { font-size: 1.15rem; letter-spacing: -.01em; }
  .sheet p { margin: 0; color: var(--muted); line-height: 1.4; }
  .sheet .row { display: flex; flex-wrap: wrap; align-items: center; gap: 6px 14px; margin-top: 8px; }
  .solid { background: var(--ink); color: var(--bg); border: 0; border-radius: 999px; padding: 10px 20px; font-size: 1rem; font-weight: 600; }
  .solid:disabled { opacity: .6; }
  .danger-text { color: var(--bad); }
  .plain { background: none; border: 0; color: var(--accent); padding: 8px; }
  .done { justify-self: center; margin-top: 10px; }
  .err { color: var(--bad); }
</style>
