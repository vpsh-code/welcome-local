//! Netatmo application session and transaction protocol.

use super::{encode, invalid, receive};
use std::io::{self, Read, Write};

fn send(stream: &mut impl Write, payload: &[u8]) -> io::Result<()> {
    stream.write_all(&encode(payload)?)
}

pub(super) fn open(stream: &mut (impl Read + Write)) -> io::Result<()> {
    let greeting = receive(stream)?;

    if greeting.len() != 4 || greeting[..2] != [0, 0x38] {
        return Err(invalid("Invalid camera greeting"));
    }

    send(stream, &[0, 2, greeting[2], greeting[3], 0xff, 0x38])?;

    std::thread::sleep(std::time::Duration::from_millis(100));

    send(stream, &[0, 0x3f, 0, 0, 0, 1, 1])?;

    for _ in 0..4 {
        let response = receive(stream)?;

        if response.len() == 6 && response[..4] == [0, 0x41, 0, 0] && response[5] == 0x3f {
            return if response[4] == 0 {
                Ok(())
            } else {
                Err(invalid("Application session rejected"))
            };
        }
    }

    Err(invalid("Application session response limit reached"))
}

fn request(command: u16, data: &[u8]) -> io::Result<Vec<u8>> {
    let length = u16::try_from(data.len()).map_err(|_| invalid("Application payload too large"))?;

    let mut payload = Vec::with_capacity(data.len() + 4);
    payload.extend_from_slice(&command.to_le_bytes());
    payload.extend_from_slice(&length.to_le_bytes());
    payload.extend_from_slice(data);
    Ok(payload)
}

fn transaction(
    stream: &mut (impl Read + Write),
    id: u16,
    command: u16,
    data: &[u8],
) -> io::Result<()> {
    let id = id.to_be_bytes();
    let mut payload = vec![0, 0x43, id[0], id[1], 0, 1];
    payload.extend_from_slice(&request(command, data)?);
    send(stream, &payload)
}

fn validate_status(data: &[u8]) -> io::Result<()> {
    if data != [0x3f, 0, 4, 0, 0, 0, 0, 0] {
        return Err(invalid("Invalid or rejected application status"));
    }
    Ok(())
}

fn wait_status(
    stream: &mut (impl Read + Write),
    id: u16,
    limit: usize,
    allow_init_response: bool,
) -> io::Result<()> {
    let id = id.to_be_bytes();

    for _ in 0..limit {
        let response = receive(stream)?;

        if response.starts_with(&[0, 0x41]) {
            if response != [0, 0x41, id[0], id[1], 0, 0x43] {
                return Err(invalid("Transport rejected transaction"));
            }
            continue;
        }

        if response.len() < 10
            || response[0] != 0
            || !(response[1] == 0x42 || (allow_init_response && response[1] == 0x43))
            || response[4..6] != [0, 1]
        {
            return Err(invalid("Unexpected application response"));
        }

        send(stream, &[0, 2, response[2], response[3], 0, response[1]])?;

        return validate_status(&response[6..]);
    }

    Err(invalid("Transaction response limit reached"))
}

pub(super) fn initialize(stream: &mut (impl Read + Write)) -> io::Result<()> {
    transaction(stream, 1, 0x0030, &[])?;
    wait_status(stream, 1, 4, true)
}

pub(super) fn complete_network(stream: &mut (impl Read + Write)) -> io::Result<()> {
    transaction(stream, 4, 0x0034, &30000u32.to_le_bytes())?;
    wait_status(stream, 4, 32, false)?;

    transaction(stream, 5, 0x003a, &0u32.to_le_bytes())?;
    wait_status(stream, 5, 32, false)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    #[derive(Default)]
    struct Transport {
        input: Cursor<Vec<u8>>,
        output: Vec<u8>,
    }

    impl Transport {
        fn new(frames: &[&[u8]]) -> Self {
            let input = frames
                .iter()
                .flat_map(|frame| encode(frame).unwrap())
                .collect();

            Self {
                input: Cursor::new(input),
                output: Vec::new(),
            }
        }
    }

    impl Read for Transport {
        fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
            self.input.read(buf)
        }
    }

    impl Write for Transport {
        fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
            self.output.write(buf)
        }

        fn flush(&mut self) -> io::Result<()> {
            Ok(())
        }
    }

    #[test]
    fn opens_session() {
        let mut stream = Transport::new(&[&[0, 0x38, 0, 7], &[0, 0x41, 0, 0, 0, 0x3f]]);

        open(&mut stream).unwrap();

        let mut output = stream.output.as_slice();
        assert_eq!(receive(&mut output).unwrap(), [0, 2, 0, 7, 0xff, 0x38]);
        assert_eq!(receive(&mut output).unwrap(), [0, 0x3f, 0, 0, 0, 1, 1]);
        assert!(output.is_empty());
    }

    #[test]
    fn rejects_session() {
        let mut stream = Transport::new(&[&[0, 0x38, 0, 7], &[0, 0x41, 0, 0, 1, 0x3f]]);

        assert!(open(&mut stream).is_err());
    }

    #[test]
    fn initializes_wifi() {
        let mut stream = Transport::new(&[
            &[0, 0x41, 0, 1, 0, 0x43],
            &[0, 0x42, 0, 8, 0, 1, 0x3f, 0, 4, 0, 0, 0, 0, 0],
        ]);

        initialize(&mut stream).unwrap();

        let mut output = stream.output.as_slice();
        assert_eq!(
            receive(&mut output).unwrap(),
            [0, 0x43, 0, 1, 0, 1, 0x30, 0, 0, 0]
        );
        assert_eq!(receive(&mut output).unwrap(), [0, 2, 0, 8, 0, 0x42]);
        assert!(output.is_empty());
    }

    #[test]
    fn rejects_wrong_transaction() {
        let mut stream = Transport::new(&[&[0, 0x41, 0, 2, 0, 0x43]]);

        assert!(initialize(&mut stream).is_err());
    }

    #[test]
    fn completes_dhcp_and_network_check() {
        let mut stream = Transport::new(&[
            &[0, 0x41, 0, 4, 0, 0x43],
            &[0, 0x42, 0, 8, 0, 1, 0x3f, 0, 4, 0, 0, 0, 0, 0],
            &[0, 0x41, 0, 5, 0, 0x43],
            &[0, 0x42, 0, 9, 0, 1, 0x3f, 0, 4, 0, 0, 0, 0, 0],
        ]);

        complete_network(&mut stream).unwrap();

        let mut output = stream.output.as_slice();

        assert_eq!(
            receive(&mut output).unwrap(),
            [0, 0x43, 0, 4, 0, 1, 0x34, 0, 4, 0, 0x30, 0x75, 0, 0]
        );
        assert_eq!(receive(&mut output).unwrap(), [0, 2, 0, 8, 0, 0x42]);
        assert_eq!(
            receive(&mut output).unwrap(),
            [0, 0x43, 0, 5, 0, 1, 0x3a, 0, 4, 0, 0, 0, 0, 0]
        );
        assert_eq!(receive(&mut output).unwrap(), [0, 2, 0, 9, 0, 0x42]);
        assert!(output.is_empty());
    }

    #[test]
    fn rejects_invalid_status() {
        assert!(validate_status(&[0x3f, 0, 4, 0, 1, 0, 0, 0]).is_err());
        assert!(validate_status(&[0x3f, 0, 4, 0]).is_err());
    }
}
