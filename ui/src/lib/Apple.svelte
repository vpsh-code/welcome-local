<script>
  import { api } from './api.js';
  let { cam } = $props();

  let row = $state(null);
  let running = $state(false);
  let qr = $state(null);
  let busy = $state(false);
  let error = $state('');

  async function load() {
    try {
      const r = await api('/api/apple/state', {});
      row = (r.cameras || []).find((c) => c.name === cam.name) || { enabled: false, paired: false };
      running = !!r.running;
    } catch (e) { error = e.message; }
  }
  load();

  // One step for the person: prepare the camera, open the pairing port, then show the code.
  async function add() {
    busy = true; error = '';
    try {
      await api('/api/apple/prepare', { name: cam.name });
      await load();
      qr = await api('/api/apple/qr', { name: cam.name });
    } catch (e) { error = e.message; await load(); }
    finally { busy = false; }
  }
  async function show() {
    busy = true; error = '';
    try { qr = await api('/api/apple/qr', { name: cam.name }); }
    catch (e) { error = e.message; await load(); }
    finally { busy = false; }
  }

  // One path element draws every dark module; no raster image.
  const path = $derived.by(() => {
    if (!qr) return '';
    let d = '';
    for (let i = 0; i < qr.pixels.length; i++) {
      if (qr.pixels[i]) d += `M${(i % qr.width) + 4} ${Math.floor(i / qr.width) + 4}h1v1h-1z`;
    }
    return d;
  });
</script>

<div class="wrap">
  {#if !cam.enhanced}
    <p class="quiet">Apple Home uses the enhanced stream, which this camera does not have.</p>
  {:else if row === null}
    <p class="quiet">Checking…</p>
  {:else if row.paired}
    <p class="quiet">This camera is already added to a Home. To add it again, remove it in the Home app first, then reset it here.</p>
  {:else if !qr}
    {#if row.enabled && running}
      <p class="quiet">Add this camera to Apple Home on your iPhone, on the same network as this computer.</p>
      <button class="primary" onclick={show} disabled={busy}>Show code</button>
    {:else}
      <p class="quiet">Add this camera to Apple Home on your iPhone. This starts the Apple Home service and opens its pairing port on your network. Only Apple's pairing steps are answered.</p>
      <button class="primary" onclick={add} disabled={busy}>{busy ? 'Starting…' : 'Add to Apple Home'}</button>
    {/if}
  {:else}
    <svg class="qr" viewBox={`0 0 ${qr.width + 8} ${qr.width + 8}`} role="img" aria-label="Apple Home setup code" shape-rendering="crispEdges">
      <rect width={qr.width + 8} height={qr.width + 8} fill="#fff" />
      <path d={path} fill="#000" />
    </svg>
    <p class="quiet">Home app → Add Accessory → scan. Or enter <strong>{qr.pin.replace(/(\d{3})(\d{2})(\d{3})/, '$1-$2-$3')}</strong>. Keep this code private. It stops working once the camera is added.</p>
    <button class="plain" onclick={() => (qr = null)}>Hide code</button>
  {/if}
  {#if error}<p class="err" role="alert">{error}</p>{/if}
</div>

<style>
  .wrap { display: grid; gap: 12px; justify-items: start; margin-top: 12px; }
  .quiet { color: var(--muted); margin: 0; }
  .err { color: var(--bad); margin: 0; }
  .qr { width: 220px; height: 220px; border-radius: 12px; }
  .primary { background: var(--accent); color: var(--accent-ink); border: 0; border-radius: 999px; padding: 10px 20px; font-weight: 600; }
  .primary:disabled { opacity: .55; }
  .plain { background: none; border: 0; color: var(--accent); padding: 4px 0; }
</style>
