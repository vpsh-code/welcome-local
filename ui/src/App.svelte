<script>
  import { onMount } from 'svelte';
  import { app, nav, go, refresh, startService } from './lib/store.svelte.js';
  import Home from './lib/Home.svelte';
  import Add from './lib/Add.svelte';
  import Camera from './lib/Camera.svelte';
  import Join from './lib/Join.svelte';
  import Approve from './lib/Approve.svelte';

  onMount(refresh);

</script>

<header>
  <button class="brand" onclick={() => go('home')} aria-label="Home">
    <svg width="28" height="28" viewBox="0 0 28 28" aria-hidden="true"><rect width="28" height="28" rx="9" fill="currentColor"/><circle cx="14" cy="14" r="5" fill="var(--bg)"/></svg>
    <span>Welcome</span>
  </button>
  {#if nav.view === 'home' && app.running}
    <button class="add" onclick={() => go('add')} aria-label="Add a camera">
      <svg width="18" height="18" viewBox="0 0 18 18" aria-hidden="true"><path d="M9 2v14M2 9h14" stroke="currentColor" stroke-width="2" stroke-linecap="round"/></svg>
    </button>
  {/if}
</header>

{#if app.booted && !app.needsSession}<Approve />{/if}

<main>
  {#if !app.booted}
    <p class="quiet">Loading…</p>
  {:else if app.needsSession}
    <Join />
  {:else if app.error && !app.running}
    <div class="card narrow">
      <h1>Can’t reach the service</h1>
      <p class="quiet">{app.error}</p>
      <button class="primary" onclick={refresh}>Try again</button>
    </div>
  {:else if !app.running}
    <div class="card narrow">
      <h1>Starting up</h1>
      <p class="quiet">The camera engine is not running yet.</p>
      <button class="primary" onclick={startService} disabled={app.starting}>{app.starting ? 'Starting…' : 'Start'}</button>
    </div>
  {:else if nav.view === 'add'}
    <Add />
  {:else if nav.view === 'camera'}
    <Camera id={nav.id} />
  {:else}
    <Home />
  {/if}
</main>

<style>
  header { display: flex; align-items: center; justify-content: space-between; padding: 18px clamp(16px, 4vw, 40px); }
  .brand { display: flex; align-items: center; gap: 10px; background: none; border: 0; font-weight: 600; font-size: 1.05rem; padding: 4px; border-radius: 10px; }
  .add { width: 40px; height: 40px; border-radius: 50%; border: 0; background: var(--card); box-shadow: var(--shadow); display: grid; place-items: center; }
  main { max-width: 1040px; margin: 0 auto; padding: 8px clamp(16px, 4vw, 40px) 64px; }
  .quiet { color: var(--muted); }
  .card { background: var(--card); border-radius: var(--radius); box-shadow: var(--shadow); padding: 28px; }
  .narrow { max-width: 420px; margin: 8vh auto 0; display: grid; gap: 14px; }
  h1 { margin: 0; font-size: 1.6rem; letter-spacing: -.01em; }
  input { padding: 12px 14px; border-radius: 12px; border: 1px solid var(--line); background: transparent; }
  .primary { background: var(--accent); color: var(--accent-ink); border: 0; border-radius: 999px; padding: 12px 22px; font-weight: 600; }
  .primary:disabled { opacity: .55; cursor: default; }
</style>
