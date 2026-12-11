<script>
  import { onMount, onDestroy } from 'svelte';
  import { api } from './api.js';
  import { app, go, refresh, loadHost } from './store.svelte.js';
  import Network from './Network.svelte';

  // phase: choose | usb | relink | find | wifi | joining | stale | form | working | failed
  let phase = $state('choose');
  let method = $state('');            // 'wifi' (Bluetooth setup) | 'ethernet'
  let found = $state([]);
  let passes = $state(0);
  let manual = $state(false);         // type the Wi-Fi name instead of picking it
  let helper = $state(null);          // null = unknown, true/false after the first Bluetooth try
  let bt = $state(null);              // camera found over Bluetooth
  let networks = $state([]);
  let netLoading = $state(false);
  let ssid = $state('');
  let wifiPass = $state('');
  let picked = $state(null);
  let label = $state('');
  let pin = $state('');
  let showPin = $state(false);
  let showWifi = $state(false);
  let pairedName = $state('');        // set once pairing succeeded; retries only re-check media
  let error = $state('');
  let confirmRemove = $state(false);
  let steps = $state({ pair: 'todo', connected: 'todo', video: 'todo', audio: 'todo' });
  let joinSteps = $state({ send: 'todo', join: 'todo', find: 'todo' });
  let alive = true;
  let timer;

  const slug = (v) => {
    const s = v.toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_+|_+$/g, '').slice(0, 40);
    return /^[a-z]/.test(s) ? s.replace(/_(local|enhanced)$/, '') : '';
  };
  const validPin = (v) => /^\d{8}$|^\d{3}-\d{2}-\d{3}$/.test(v);
  const sleep = (ms) => new Promise((r) => { timer = setTimeout(r, ms); });

  // A camera that answers and is not paired to anything is ready to set up. If this
  // computer still holds an old entry for it, that entry is stale (the camera was reset).
  function readyCamera(list) {
    const ready = list.filter((c) => c.pairingStatus === 'ready');
    return ready.find((c) => !c.configured) || ready[0] || null;
  }

  // Paired to this computer already (entry moved address, or the entry was removed but backed up).
  const knownCamera = (list) => list.find((c) => c.pairingStatus === 'paired' && (c.backup || (c.configured && c.moved))) || null;

  async function lookNetwork() {
    try {
      const r = await api('/api/discover', {});
      found = r.cameras || [];
    } catch (e) {
      error = e.message;
      return;
    }
    if (phase !== 'find') return;
    const cam = readyCamera(found);
    if (cam) { picked = cam; phase = cam.configured ? 'stale' : 'form'; return; }
    const known = knownCamera(found);
    if (known) { picked = known; phase = 'relink'; }
  }

  async function lookBluetooth() {
    if (method !== 'wifi' || helper === false) return;
    try {
      const r = await api('/api/bluetooth', { op: 'scan' });
      helper = true;
      if (r.cameras?.length && phase === 'find') {
        bt = r.cameras[0];
        phase = 'wifi';
        loadNetworks();
      }
    } catch (e) {
      if (/unavailable/i.test(e.message)) helper = false;
    }
  }

  async function find() {
    while (alive && phase === 'find') {
      await lookNetwork();
      if (!alive || phase !== 'find') break;
      await lookBluetooth();
      passes += 1;
      if (phase === 'find') await sleep(1500);
    }
  }

  onMount(loadHost);

  function pickMethod(m) {
    method = m;
    error = '';
    passes = 0;
    if (m === 'usb') { phase = 'usb'; return; }
    phase = 'find';
    find();
  }
  onDestroy(() => { alive = false; clearTimeout(timer); });

  async function loadNetworks() {
    netLoading = true;
    error = '';
    try {
      networks = (await api('/api/bluetooth', { op: 'wifi-scan' })).networks || [];
    } catch (e) {
      error = e.message;
    }
    netLoading = false;
  }

  const joinProblem = (m) => /visible|2\.4/i.test(m)
    ? 'The camera cannot see this network. Move it closer to the router and try again.'
    : /test network/i.test(m)
      ? m
      : /camera (refused|did not|closed|could not)|channel|Bluetooth/i.test(m)
        ? m
        : 'The camera did not join. Turn it upside down again and retry.';

  async function join(e) {
    e.preventDefault();
    if (!ssid || wifiPass.length < 8) { error = 'Enter the Wi-Fi password.'; return; }
    error = '';
    phase = 'joining';
    joinSteps = { send: 'doing', join: 'todo', find: 'todo' };
    try {
      await api('/api/bluetooth', { op: 'join', address: bt.address, ssid, password: wifiPass, disposable: true });
      wifiPass = '';
      joinSteps = { send: 'done', join: 'done', find: 'doing' };
      for (let i = 0; i < 30 && alive; i++) {
        await lookNetworkAfterJoin();
        if (picked) break;
        await sleep(3000);
      }
      if (!picked) {
        joinSteps.find = 'failed';
        error = 'The camera joined the network, but this computer cannot see it. Put both on the same network, or allow it on your router.';
        phase = 'failed';
        return;
      }
      joinSteps.find = 'done';
      phase = picked.pairingStatus === 'paired' ? 'relink' : picked.configured ? 'stale' : 'form';
    } catch (err) {
      wifiPass = '';
      joinSteps.send = 'failed';
      error = joinProblem(err.message);
      phase = 'failed';
    }
  }

  async function lookNetworkAfterJoin() {
    try { found = (await api('/api/discover', {})).cameras || []; } catch { return; }
    picked = readyCamera(found) || knownCamera(found);
  }

  async function reconnect() {
    error = '';
    phase = 'working';
    steps = { pair: 'doing', connected: 'todo', video: 'todo', audio: 'todo' };
    try {
      const r = await api('/api/relink', { device_id: picked.deviceId, ip: picked.ip, port: picked.port });
      pairedName = r.name;
      steps.pair = 'done';
      await refresh();
      await checkMedia(r.name);
    } catch (e) {
      steps.pair = 'failed';
      error = e.message;
      phase = 'failed';
    }
  }

  async function removeOld() {
    if (!confirmRemove) { confirmRemove = true; return; }
    try {
      await api('/api/remove', { name: picked.configured });
      await refresh();
      confirmRemove = false;
      phase = 'form';
    } catch (e) {
      error = e.message;
    }
  }

  async function checkMedia(name) {
    steps.connected = 'doing'; steps.video = 'todo'; steps.audio = 'todo';
    let result = null;
    for (let attempt = 0; attempt < 2 && alive; attempt++) {
      try { result = await api('/api/verify', { name }); } catch { result = null; }
      if (result?.video && result.video.frames > 0) break;
    }
    const v = result?.video, a = result?.audio;
    steps.connected = v || a ? 'done' : 'failed';
    steps.video = v && v.frames > 0 ? 'done' : 'failed';
    steps.audio = a && a.frames > 0 ? 'done' : 'failed';
    await refresh();
    if (steps.video === 'done') {
      pin = '';
      try { await api('/api/light', { name, enabled: false }); } catch { /* best effort: the camera page shows the real state */ }
      go('camera', name);
      return;
    }
    const prefix = (ip) => (ip || '').split('.').slice(0, 3).join('.');
    if (app.host && picked?.ip && prefix(app.host) !== prefix(picked.ip)) {
      error = 'The camera is paired, but its video cannot reach this computer: they are on different networks. Your router has to let the camera send video to this computer (details below). If you already did that, turn the camera right side up and check again.';
    } else {
      error = 'The camera is paired, but it is not sending video yet. Turn it right side up, wait a few seconds, then check again.';
    }
    phase = 'failed';
  }

  async function recheck() {
    error = '';
    phase = 'working';
    await checkMedia(pairedName);
  }

  async function pair(e) {
    e.preventDefault();
    const name = slug(label);
    if (!name) { error = 'Give the camera a name that starts with a letter.'; return; }
    if (app.cameras.some((c) => c.name === name)) { error = 'You already have a camera with this name. Remove the old one first (Home, hover, minus) or pick another name.'; return; }
    if (!validPin(pin)) { error = 'The PIN on the camera sticker has 8 digits.'; return; }
    error = '';
    phase = 'working';
    steps = { pair: 'doing', connected: 'todo', video: 'todo', audio: 'todo' };
    try {
      await api('/api/pair', {
        name, ip: picked.ip, pin, confirmed: true,
        ...(picked.deviceId ? { device_id: picked.deviceId, port: picked.port, from_discovery: true } : {}),
      });
      pairedName = name;
      pin = '';            // the PIN is no longer needed once paired
      steps.pair = 'done';
      await checkMedia(name);
    } catch (err) {
      // Keep the PIN in memory (never in storage) so a retry does not need retyping.
      steps.pair = 'failed';
      error = err.message;
      phase = 'failed';
    }
  }

  function again() {
    showPin = false; showWifi = false;
    phase = 'choose'; method = ''; picked = null; bt = null; passes = 0; error = ''; confirmRemove = false; pin = ''; pairedName = '';
    steps = { pair: 'todo', connected: 'todo', video: 'todo', audio: 'todo' };
  }
  const rows = [['pair', 'Pairing'], ['connected', 'Connected'], ['video', 'Video'], ['audio', 'Audio']];
  const joinRows = [['send', 'Sending Wi-Fi details'], ['join', 'Camera joining Wi-Fi'], ['find', 'Finding the camera']];
  const bars = (n) => (n >= 75 ? 4 : n >= 55 ? 3 : n >= 35 ? 2 : 1);
</script>

<button class="back" onclick={() => go('home')}>← Back</button>

{#if phase === 'choose'}
  <section class="center">
    <h1>Add a camera</h1>
    <p class="quiet">How is the camera connecting?</p>
    <ul class="list">
      <li>
        <button class="row method" onclick={() => pickMethod('wifi')}>
          <svg width="28" height="28" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><path d="M2 9a15 15 0 0 1 20 0M5 12.5a10 10 0 0 1 14 0M8.5 16a5 5 0 0 1 7 0"/><circle cx="12" cy="19.5" r="1" fill="currentColor"/></svg>
          <span class="grow"><strong>Wi-Fi</strong><small>Set it up from here over Bluetooth</small></span>
        </button>
      </li>
      <li>
        <button class="row method" onclick={() => pickMethod('ethernet')}>
          <svg width="28" height="28" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="6" y="3" width="12" height="9" rx="1.5"/><path d="M9 12v3M12 12v3M15 12v3M12 15v6"/></svg>
          <span class="grow"><strong>Network cable</strong><small>Or a camera already on your network</small></span>
        </button>
      </li>
      <li>
        <button class="row method" onclick={() => pickMethod('usb')}>
          <svg width="28" height="28" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3v14M12 17a2 2 0 1 0 0 4 2 2 0 0 0 0-4zM12 8l4-2M12 12l-4-2"/><rect x="15" y="4" width="3" height="3"/><circle cx="7" cy="9" r="1.5"/></svg>
          <span class="grow"><strong>USB</strong><small>Connect it to this computer</small></span>
          <span class="chip">Soon</span>
        </button>
      </li>
    </ul>
  </section>
{:else if phase === 'usb'}
  <section class="center sheet">
    <h1>USB setup</h1>
    <p class="quiet">USB setup is not available in this version.</p>
    <p class="quiet">Use a network cable, or Wi-Fi over Bluetooth.</p>
    <button class="primary" onclick={() => pickMethod('ethernet')}>Use a network cable</button>
    <button class="plain" onclick={() => pickMethod('wifi')}>Use Wi-Fi</button>
    <button class="plain" onclick={() => (phase = 'choose')}>Back</button>
  </section>
{:else if phase === 'find'}
  <section class="center">
    <h1>{method === 'ethernet' ? 'Connect the cable' : 'Looking for your camera'}</h1>
    <div class="pulse" aria-hidden="true"></div>
    {#if method === 'ethernet'}
      <p class="step"><b>Plug the network cable into the camera and your router.</b></p>
      <p class="quiet">Then power it on. It appears here by itself.</p>
    {:else if passes >= 1}
      {#if helper === false}
        <p class="step"><b>Bluetooth is not available on this computer.</b></p>
        <p class="quiet">Use a network cable instead.</p>
        <button class="primary" onclick={() => pickMethod('ethernet')}>Use a network cable</button>
      {:else}
        <p class="step"><b>Turn the camera upside down.</b></p>
        <p class="quiet">Leave it there. This screen continues by itself when the camera is ready.</p>
        <p class="quiet small">The light colour may differ. Nothing after a minute? Unplug the camera, plug it back in, and turn it upside down again.</p>
      {/if}
    {/if}
    {#if method === 'ethernet' && passes >= 3 && !readyCamera(found) && found.some((c) => c.pairingStatus === 'paired' && !c.configured)}
      {@const taken = found.filter((c) => c.pairingStatus === 'paired' && !c.configured)}
      <div class="resetcard">
        <h2>No camera is ready to add</h2>
        <p class="quiet">{taken.length === 1 ? 'This one is' : 'These are'} paired to something else: {taken.map((c) => c.ip).join(', ')}. A camera you just released can take a minute to show up. To use one of these, reset it:</p>
        <ol class="reset">
          <li><i class="led green blink" aria-hidden="true"></i><span><b>Turn it upside down</b><small>The light blinks green.</small></span></li>
          <li><i class="led red" aria-hidden="true"></i><span><b>Take out the memory card</b><small>Wait until the light blinks red.</small></span></li>
          <li><i class="led red blink" aria-hidden="true"></i><span><b>Put the card back</b><small>The light blinks red, quickly, twice.</small></span></li>
          <li><i class="led green" aria-hidden="true"></i><span><b>Wait for green</b><small>Keep it plugged in. This can take 2 minutes.</small></span></li>
          <li><i class="led off" aria-hidden="true"></i><span><b>Turn it right side up</b><small>This screen then continues by itself.</small></span></li>
        </ol>
        <p class="quiet small">This erases everything on the camera, including the card. Whatever uses it now stops working with it.</p>
      </div>
    {/if}
    {#if error}<p class="err" role="alert">{error}</p>{/if}
    <button class="plain" onclick={again}>Change how it connects</button>
  </section>
{:else if phase === 'wifi'}
  <form class="center sheet" onsubmit={join}>
    <h1>Choose Wi-Fi</h1>
    <p class="quiet">Camera found. Pick the network it should join (2.4 GHz).</p>
    {#if netLoading}
      <div class="pulse" aria-hidden="true"></div>
    {:else if networks.length === 0 && manual}
      <!-- typed below -->
    {:else if networks.length === 0}
      {#if error}
        <p class="quiet">The camera could not list Wi-Fi networks.</p>
        <button type="button" class="plain" onclick={loadNetworks}>Try again</button>
      {:else}
        <p class="quiet">No 2.4 GHz networks found.</p>
      {/if}
    {:else}
      <ul class="list">
        {#each (networks.some((x) => x.allowed) ? networks.filter((x) => x.allowed) : networks) as n (n.ssid)}
          <li>
            <button type="button" class="row" class:sel={ssid === n.ssid} disabled={!n.allowed} onclick={() => { ssid = n.ssid; error = ''; }}>
              <span class="grow"><strong>{n.ssid}</strong></span>
              <span class="bars" aria-label="Signal {bars(n.signal)} of 4">{'▂▄▆█'.slice(0, bars(n.signal))}</span>
            </button>
          </li>
        {/each}
      </ul>
      {#if networks.some((n) => !n.allowed)}
        <p class="quiet small">Some networks are hidden by this computer's settings.</p>
      {/if}
    {/if}
    {#if !netLoading}
      {#if manual || networks.length === 0}
        <label>Wi-Fi name
          <span class="field"><input type="text" bind:value={ssid} autocomplete="off" maxlength="32" /></span>
        </label>
      {:else}
        <button type="button" class="plain" onclick={() => { manual = true; ssid = ''; }}>Other network</button>
      {/if}
    {/if}
    {#if ssid}
      <label>Password
        <span class="field">
          <input type={showWifi ? 'text' : 'password'} bind:value={wifiPass} autocomplete="off" maxlength="63" />
          <button type="button" class="eye" aria-label={showWifi ? 'Hide password' : 'Show password'} aria-pressed={showWifi} onclick={() => (showWifi = !showWifi)}>
            <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/>{#if !showWifi}<path d="M4 4l16 16"/>{/if}</svg>
          </button>
        </span>
      </label>
    {/if}
    {#if error}<p class="err" role="alert">{error}</p>{/if}
    <button class="primary" type="submit" disabled={!ssid}>Connect</button>
    <button class="plain" type="button" onclick={loadNetworks}>Refresh</button>
  </form>
{:else if phase === 'joining'}
  <section class="center sheet">
    <h1>Connecting</h1>
    <ul class="steps">
      {#each joinRows as [k, text]}
        <li class={joinSteps[k]}><span class="dot" aria-hidden="true"></span>{text}</li>
      {/each}
    </ul>
    {#if joinSteps.send === 'done'}
      <p class="step"><b>Now turn the camera right side up.</b></p>
    {/if}
    <p class="quiet small">This takes up to a minute. Keep the camera powered.</p>
  </section>
{:else if phase === 'relink'}
  <section class="center sheet">
    <h1>Welcome back</h1>
    <p class="quiet">This camera is already set up on this computer. It just needs to reconnect. No reset and no PIN.</p>
    <Network host={app.host} camera={picked.ip} srtp={app.ports?.srtp} port={picked.port || 5001} />
    {#if error}<p class="err" role="alert">{error}</p>{/if}
    <button class="primary" onclick={reconnect}>Reconnect</button>
    <button class="plain" onclick={again}>Cancel</button>
  </section>
{:else if phase === 'stale'}
  <section class="center sheet">
    <h1>Set up again</h1>
    <p class="quiet">This camera was reset. Its old setup on this computer no longer works.</p>
    <Network host={app.host} camera={picked.ip} srtp={app.ports?.srtp} port={picked.port || 5001} />
    {#if error}<p class="err" role="alert">{error}</p>{/if}
    <button class="primary" onclick={removeOld}>{confirmRemove ? 'Tap again to confirm' : 'Replace old setup'}</button>
    <p class="quiet small">The old pairing is kept in a private backup.</p>
    <button class="plain" onclick={again}>Cancel</button>
  </section>
{:else if phase === 'form'}
  <form class="center sheet" onsubmit={pair}>
    <h1>Add camera</h1>
    <p class="quiet">{picked.ip}</p>
    <Network host={app.host} camera={picked.ip} srtp={app.ports?.srtp} port={picked.port || 5001} />
    <label>Name<input bind:value={label} placeholder="Entrance" autocomplete="off" maxlength="40" /></label>
    <label>PIN on the camera sticker
      <span class="field">
        <input type={showPin ? 'text' : 'password'} inputmode="numeric" bind:value={pin} autocomplete="off" maxlength="10" placeholder="••••••••" />
        <button type="button" class="eye" aria-label={showPin ? 'Hide PIN' : 'Show PIN'} aria-pressed={showPin} onclick={() => (showPin = !showPin)}>
          <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/>{#if !showPin}<path d="M4 4l16 16"/>{/if}</svg>
        </button>
      </span>
    </label>
    {#if error}<p class="err" role="alert">{error}</p>{/if}
    <button class="primary" type="submit">Add</button>
    <button class="plain" type="button" onclick={again}>Cancel</button>
  </form>
{:else}
  <section class="center sheet">
    <h1>{phase === 'failed' ? 'Not finished' : 'Setting up'}</h1>
    {#if phase === 'failed' && joinSteps.send !== 'todo' && steps.pair === 'todo'}
      <ul class="steps">
        {#each joinRows as [k, text]}
          <li class={joinSteps[k]}><span class="dot" aria-hidden="true"></span>{text}</li>
        {/each}
      </ul>
    {:else}
      <ul class="steps">
        {#each rows as [k, text]}
          <li class={steps[k]}><span class="dot" aria-hidden="true"></span>{text}</li>
        {/each}
      </ul>
    {/if}
    {#if phase === 'working' && steps.pair === 'done'}
      <p class="quiet small">Camera upside down? Turn it right side up now.</p>
    {/if}
    {#if error}<p class="err" role="alert">{error}</p>{/if}
    {#if phase === 'failed' && picked?.ip}
      <Network host={app.host} camera={picked.ip} srtp={app.ports?.srtp} port={picked.port || 5001} open={true} />
    {/if}
    {#if phase === 'failed' && pairedName}
      <button class="primary" onclick={recheck}>Check again</button>
      <button class="plain" onclick={() => go('camera', pairedName)}>Open camera</button>
    {:else if phase === 'failed'}
      <button class="primary" onclick={() => { phase = 'form'; }}>Try again</button>
      <button class="plain" onclick={again}>Start over</button>
    {/if}
  </section>
{/if}

<style>
  .back { background: none; border: 0; color: var(--accent); padding: 6px 0; font-size: 1rem; }
  .center { display: grid; gap: 14px; justify-items: center; text-align: center; padding: 6vh 0; }
  .sheet { max-width: 380px; margin: 0 auto; justify-items: stretch; text-align: left; }
  h1 { margin: 0; font-size: 1.8rem; letter-spacing: -.02em; }
  .quiet { color: var(--muted); margin: 0; }
  .small { font-size: .9rem; max-width: 420px; }
  .resetcard { text-align: left; width: 100%; max-width: 420px; background: var(--card); border-radius: var(--radius); box-shadow: var(--shadow); padding: 22px 22px 18px; display: grid; gap: 14px; }
  .resetcard h2 { margin: 0; font-size: 1.25rem; letter-spacing: -.01em; }
  .reset { list-style: none; margin: 4px 0 0; padding: 0; display: grid; gap: 16px; }
  .reset li { display: flex; gap: 14px; align-items: flex-start; }
  .reset span { display: grid; gap: 2px; }
  .reset small { color: var(--muted); font-size: .9rem; }
  .led { flex: none; width: 14px; height: 14px; margin-top: 5px; border-radius: 50%; background: var(--line); }
  .led.green { background: var(--good); }
  .led.red { background: var(--bad); }
  .led.blink { animation: pulse-led 1.1s ease-in-out infinite; }
  @keyframes pulse-led { 50% { opacity: .25; } }
  @media (prefers-reduced-motion: reduce) { .led.blink { animation: none; } }
  .err { color: var(--bad); margin: 0; }
  .pulse { width: 56px; height: 56px; border-radius: 50%; background: var(--accent); opacity: .25; animation: pulse 1.4s ease-in-out infinite; }
  @keyframes pulse { 50% { transform: scale(1.25); opacity: .1; } }
  .list { list-style: none; padding: 0; margin: 0; width: min(440px, 100%); display: grid; gap: 10px; }
  .row { width: 100%; display: flex; align-items: center; gap: 12px; text-align: left; background: var(--card); border: 0; border-radius: 18px; box-shadow: var(--shadow); padding: 16px 18px; }
  .row:disabled { opacity: .45; cursor: default; }
  .method { gap: 16px; }
  .method small { display: block; margin-top: 2px; }
  .row.sel { outline: 2px solid var(--accent); }
  .bars { color: var(--muted); letter-spacing: 1px; }
  .step { margin: 4px 0 0; font-size: 1.2rem; }
  .primary:disabled { opacity: .4; }
  .field { position: relative; display: block; }
  .field input { width: 100%; padding-right: 46px; }
  .eye { position: absolute; right: 6px; top: 50%; transform: translateY(-50%); background: none; border: 0; color: var(--muted); padding: 8px; display: grid; }
  .grow { flex: 1; display: grid; }
  small { color: var(--muted); }
  .chip { font-size: .8rem; padding: 4px 10px; border-radius: 999px; background: var(--bg); }
  .chip.ready { color: var(--good); }
  label { display: grid; gap: 6px; font-size: .9rem; color: var(--muted); }
  input { padding: 13px 14px; border-radius: 12px; border: 1px solid var(--line); background: var(--card); font-size: 1rem; color: var(--ink); }
  .primary { background: var(--accent); color: var(--accent-ink); border: 0; border-radius: 999px; padding: 13px 22px; font-weight: 600; }
  .plain { background: none; border: 0; color: var(--accent); padding: 8px; }
  .steps { list-style: none; padding: 0; margin: 8px 0; display: grid; gap: 12px; }
  .steps li { display: flex; align-items: center; gap: 12px; font-size: 1.05rem; color: var(--muted); }
  .dot { width: 14px; height: 14px; border-radius: 50%; border: 2px solid var(--line); }
  .steps .doing { color: var(--ink); }
  .steps .doing .dot { border-color: var(--accent); animation: pulse 1s ease-in-out infinite; }
  .steps .done { color: var(--ink); }
  .steps .done .dot { background: var(--good); border-color: var(--good); }
  .steps .failed { color: var(--bad); }
  .steps .failed .dot { background: var(--bad); border-color: var(--bad); }
</style>
