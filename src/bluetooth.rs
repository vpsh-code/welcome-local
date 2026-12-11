//! Netatmo Bluetooth wire framing, ported from research/bluetooth/wifi-provision.py.
use std::io::{self, Read};

fn invalid(message: &'static str) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, message)
}

pub(crate) fn encode(payload: &[u8]) -> io::Result<Vec<u8>> {
    if !(2..=255).contains(&payload.len()) {
        return Err(invalid("Invalid payload length"));
    }
    let mut frame = Vec::with_capacity(payload.len() + 3);
    frame.extend_from_slice(&[0x55, payload.len() as u8]);
    frame.extend_from_slice(payload);
    let sum = frame[1..].iter().fold(0u8, |sum, &b| sum.wrapping_add(b));
    frame.push(0u8.wrapping_sub(sum));
    Ok(frame)
}

pub(crate) fn receive(reader: &mut impl Read) -> io::Result<Vec<u8>> {
    let mut header = [0u8; 2];
    reader.read_exact(&mut header)?;
    if header[0] != 0x55 {
        return Err(invalid("Unexpected frame marker"));
    }
    let (size, mut sum) = if header[1] == 0 {
        let mut length = [0u8; 2];
        reader.read_exact(&mut length)?;
        (
            usize::from(u16::from_be_bytes(length)),
            length[0].wrapping_add(length[1]),
        )
    } else {
        (usize::from(header[1]), header[1])
    };
    if !(2..=1024).contains(&size) {
        return Err(invalid("Unexpected frame size"));
    }
    let mut payload = vec![0; size];
    reader.read_exact(&mut payload)?;
    let mut checksum = [0u8; 1];
    reader.read_exact(&mut checksum)?;
    for &byte in &payload {
        sum = sum.wrapping_add(byte);
    }
    if sum.wrapping_add(checksum[0]) != 0 {
        return Err(invalid("Invalid checksum"));
    }
    Ok(payload)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn known_frame() {
        assert_eq!(
            encode(&[0, 0x38, 0, 0]).unwrap(),
            [0x55, 4, 0, 0x38, 0, 0, 0xc4]
        );
    }

    #[test]
    fn all_short_lengths() {
        for size in 2..=255 {
            let payload = vec![0xa5; size];
            let frame = encode(&payload).unwrap();
            assert_eq!(receive(&mut frame.as_slice()).unwrap(), payload);
        }
        for size in [0, 1, 256] {
            assert!(encode(&vec![0; size]).is_err());
        }
    }

    #[test]
    fn extended_lengths() {
        for size in [256u16, 1024] {
            let mut frame = vec![0x55, 0];
            frame.extend_from_slice(&size.to_be_bytes());
            frame.resize(4 + usize::from(size), 0);
            let sum = frame[1..].iter().fold(0u8, |sum, &b| sum.wrapping_add(b));
            frame.push(0u8.wrapping_sub(sum));
            assert_eq!(
                receive(&mut frame.as_slice()).unwrap(),
                vec![0; usize::from(size)]
            );
        }
    }

    #[test]
    fn rejects_invalid_and_truncated_frames() {
        let frame = encode(&[0, 0x38, 0, 0]).unwrap();
        for end in 0..frame.len() {
            assert!(receive(&mut &frame[..end]).is_err());
        }
        for index in [0, 2, frame.len() - 1] {
            let mut corrupt = frame.clone();
            corrupt[index] ^= 1;
            assert!(receive(&mut corrupt.as_slice()).is_err());
        }
        for header in [&[0x55, 1][..], &[0x55, 0, 4, 1][..]] {
            assert!(receive(&mut &header[..]).is_err());
        }
    }
}

mod session;
