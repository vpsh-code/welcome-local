# HomeKit remote access without an Apple Home hub

Research date: 2026-12-09

Status: Investigated; no working solution demonstrated.

## Objective

Enable native Apple Home camera viewing and accessory
control over WireGuard without requiring an Apple Home hub,
vendor cloud relay or externally hosted TURN service.

Evaluate both an independently configured WireGuard tunnel
and a router vendor's built-in remote-access feature.

## Verified baseline

- Native Apple Home camera streaming works on the trusted LAN.
- Routed IPv4 connectivity between trusted clients and the
  virtual HomeKit accessory works.
- Both VPN implementations provide direct TCP connectivity
  to the virtual HomeKit accessory.
- Native Apple Home did not initiate an observed HAP
  pair-verify transaction during the remote tests.
- Browser HTTP requests provided a positive TCP control.
- An independent Home Assistant HomeKit light accessory
  also failed remote control while working on local WiFi.
- Bonjour browsing discovered physical camera accessories
  on local WiFi but not through the tested VPN connections.

## Experiment results

| Experiment | Result |
|---|---|
| Local HomeKit camera streaming | PASS |
| Local HomeKit light control | PASS |
| Independent WireGuard TCP connectivity | PASS |
| Back-to-Home TCP connectivity | PASS |
| Native Apple Home remote control | FAIL |
| Bonjour browsing through VPN | No services discovered |
| Unsolicited unicast mDNS injection | No service discovered |
| Multicast mDNS injection | No service discovered |
| Conventional unicast DNS-SD | DNS answers verified; no service discovered |

## HAP and media investigation

Temporary diagnostic instrumentation covered:

- HAP request paths and remote endpoints.
- Pair verification and authentication.
- SetupEndpoints negotiation.
- Stream creation and consumer attachment.

The local baseline demonstrated sustained UDP media traffic
from the virtual accessory to the mobile client.

VPN tests demonstrated browser TCP connectivity but did not
demonstrate native Apple Home authentication or remote media
session establishment.

The original production binary was restored and its checksum
and active service state verified.

No production diagnostic instrumentation was retained.

## Unicast mDNS experiment

A temporary Python injector generated synthetic DNS-SD
advertisements containing PTR, SRV, TXT and A records.

Parameters:

- UDP source and destination port: 5353.
- IP TTL: 255.
- DNS record TTL: 10 seconds.
- Advertisement interval: 2 seconds.
- Advertisement count: 15.
- Destination: mobile WireGuard tunnel address.

No synthetic service appeared in the Bonjour browser.

A zero-TTL goodbye advertisement was sent at completion.

## Multicast mDNS experiment

The existing mobile WireGuard profile already included
224.0.0.251/32 in its AllowedIPs.

Temporary router-side changes:

- Added 224.0.0.251/32 to the mobile WireGuard peer.
- Installed an active host route for that destination
  through the WireGuard interface.

A synthetic multicast DNS-SD advertisement included
PTR, SRV, TXT, A and service-type enumeration records.

Parameters:

- Destination: 224.0.0.251:5353.
- Multicast TTL: 255.
- DNS record TTL: 10 seconds.
- Advertisement interval: 2 seconds.
- Advertisement count: 15.

No synthetic service appeared in the Bonjour browser.

The temporary route was removed and the original peer
allowed-address configuration restored and verified.

## Conventional unicast DNS-SD experiment

Both existing Unbound resolvers supported runtime control.

A dedicated temporary DNS zone was created on both resolvers.
Seven records provided:

- Service-type enumeration.
- Service instance PTR.
- SRV endpoint.
- TXT metadata.
- A address.
- Browse-domain enumeration.
- Default browse-domain enumeration.

All five principal record queries returned the expected
answers through both production DNS frontends.

The experimental domain was manually added to the mobile
Bonjour browser. No synthetic service appeared.

The experiment was stopped early because waiting longer
provided no demonstrated benefit.

Both runtime zones and their records were removed.
Subsequent inspection confirmed no residual test records.

No DNS configuration files were modified and no DNS
services were restarted.

## Engineering lessons

- Verify discovery independently of HAP authentication
  and media transport.
- Use an independent non-camera accessory as a control.
- Successful TCP connectivity does not establish that
  Apple Home will initiate an accessory connection.
- An active multicast route does not establish actual
  forwarding of link-local multicast traffic.
- Successful DNS queries from a diagnostic workstation
  do not establish DNS queries from the mobile client.
- Use bounded experiments with explicit rollback.
- Prevent SSH from consuming enclosing shell heredocs
  by using ssh -n when stdin is not required.
- RouterOS SSH commands requiring shared local variables
  must execute within a single valid command scope.
- Do not expose pairing material, VPN keys or credentials
  in diagnostic logs or repository documentation.

## Evidence limitations

The experiments did not independently verify reception
of injected multicast or unicast packets by iOS.

The unicast DNS-SD experiment verified resolver answers,
but did not establish that the mobile Bonjour browser
issued the expected DNS queries.

The unicast mDNS test omitted service-type enumeration,
which limits interpretation of its negative result.

Therefore:

- An iOS restriction has not been conclusively established.
- The multicast forwarding path remains unverified.
- Native Apple Home acceptance of wide-area DNS-SD remains
  unverified.
- These results do not prove hubless remote HomeKit
  operation is technically impossible.

## Restoration

Verified:

- Original production accessory binary restored.
- Temporary diagnostic deployment removed.
- Temporary multicast route removed.
- Original WireGuard peer configuration restored.
- Both DNS runtime test zones removed.
- No residual experimental DNS records.

Separate client-side housekeeping:

- Remove the experimental browse domain.
- Remove the temporary Home Assistant light bridge if it
  was created solely for this investigation.

Client-side housekeeping was not independently verified.

## Decision

Suspend this research branch until new evidence or a
substantially different technical approach becomes available.

Do not repeat the same injection experiments without
instrumentation that resolves the outstanding evidence gaps.

Return engineering effort to automated testbed creation,
wireless latency, HomeKit streaming lifecycle correctness
and fully local camera onboarding.

## References

- RFC 6762: Multicast DNS
  https://www.rfc-editor.org/rfc/rfc6762
- RFC 6763: DNS-Based Service Discovery
  https://www.rfc-editor.org/rfc/rfc6763
- RFC 8766: Discovery Proxy for Multicast DNS-Based
  Service Discovery
  https://www.rfc-editor.org/rfc/rfc8766
- Apple mDNSResponder source
  https://github.com/apple-oss-distributions/mDNSResponder
- Remote-LAN mDNS tunnelling implementation
  https://github.com/Spxg/mdns-tunneller

Remote-LAN tunnelling is a distinct architecture and was
not validated as a direct mobile VPN solution.
