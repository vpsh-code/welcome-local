# Netatmo Welcome Bluetooth transport

Verified on physical Welcome hardware on 2026-12-08.

## Discovery

- Bluetooth Classic BR/EDR, RFCOMM.
- Service UUID: 0000cafe-c77f-11e2-8b8b-0800200c9a66.
- RFCOMM channels 4 and 5 observed.
- Resolve the service channel dynamically.
- Do not assume the observed Bluetooth address is unique.

## Framing

- Marker: 0x55.
- Short length: one byte.
- Extended length: zero followed by two big-endian bytes.
- Checksum: negative sum of length and payload bytes modulo 256.
- Extended framing identified statically, not tested on hardware.

## Verified exchange

Camera greeting:
55 04 00 38 00 00 c4

Client greeting acknowledgement:
55 06 00 02 00 00 ff 38 c1

Client session open:
55 07 00 3f 00 00 00 01 01 b8

Camera session acknowledgement:
55 06 00 41 00 00 00 3f 7a

Client Netcom ping:
55 0a 00 43 00 01 00 01 00 00 00 00 b1

Camera transport acknowledgement:
55 06 00 41 00 01 00 43 75

Camera Netcom Pong:
55 0a 00 42 00 01 00 01 01 00 00 00 b1

Client response acknowledgement:
55 06 00 02 00 01 00 42 b5

## Findings

- Transport transaction and session identifiers are big-endian.
- Inner Netcom command and payload length are little-endian.
- Session establishment and Netcom ping verified without Ethernet,
  official application or Netatmo account.
- Failure to acknowledge application data causes retransmissions.
- Incorrect RFCOMM channel causes missing greeting.
- Wi-Fi provisioning and credential security remain unverified.

## Scope

Independent experimental implementation.
Do not distribute extracted APK files, proprietary libraries,
decompiled source or raw credential-bearing captures.
