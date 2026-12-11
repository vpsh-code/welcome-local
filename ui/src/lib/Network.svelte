<script>
  // Shown only when the computer and the camera are on different networks.
  let { host, camera, srtp = 8443, port = 5001, open = false } = $props();
  const prefix = (ip) => (ip || '').split('.').slice(0, 3).join('.');
</script>

{#if host && camera && prefix(host) !== prefix(camera)}
  <aside class="note" role="note">
    <strong>Different networks</strong>
    <p>This computer is on <b>{prefix(host)}.x</b>. The camera is on <b>{prefix(camera)}.x</b>.</p>
    <p>Easiest fix: connect both to the same network.</p>
    <details {open}>
      <summary>Can't? Allow this in your router's firewall</summary>
      <p class="small">Routers call this a firewall rule, a security setting, or "access control". Many home routers allow it by default and need nothing. If you use separate networks (VLANs, guest, IoT), add these:</p>
      <table>
        <thead><tr><th>From</th><th>To</th><th>Allow</th></tr></thead>
        <tbody>
          <tr><td>This computer</td><td>Camera</td><td>TCP {port}</td></tr>
          <tr><td>Camera</td><td>This computer</td><td>UDP {srtp} (video and sound)</td></tr>
          <tr><td>Both ways</td><td>Both ways</td><td>mDNS, UDP 5353, so the camera can be found</td></tr>
        </tbody>
      </table>
      <p class="small">A guest network or "client isolation" setting blocks all of this. Turn that off, or use the same network.</p>
      <p class="small">Still stuck? Connect both to the same router or Wi-Fi name.</p>
    </details>
  </aside>
{/if}

<style>
  .note { background: var(--card); border-radius: 18px; box-shadow: var(--shadow); padding: 16px 18px; text-align: left; }
  .note p { margin: 6px 0 0; color: var(--muted); }
  summary { cursor: pointer; color: var(--accent); margin-top: 10px; }
  table { width: 100%; border-collapse: collapse; margin-top: 8px; font-size: .92rem; }
  th, td { text-align: left; padding: 6px 4px; border-bottom: 1px solid var(--line); }
  .small { font-size: .85rem; }
</style>
