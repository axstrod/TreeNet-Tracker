use std::{net::TcpListener, path::PathBuf};

use location_core::{Failure, Request, Session, check_pairing};

// Written by location-changer's `pairing.pairing_file`, with a throwaway key.
const PAIRING: &[u8] = include_bytes!("pairing.plist");

fn request(port: u16) -> Request {
    Request {
        pairing_file: PAIRING.to_vec(),
        address: "127.0.0.1".parse().unwrap(),
        ports: vec![port],
        image_folder: PathBuf::from("/nonexistent"),
        cryptex: false,
    }
}

fn failure(port: u16) -> Failure {
    Session::open(request(port))
        .err()
        .expect("there is no phone here")
}

#[test]
fn reads_the_file_the_windows_app_makes() {
    assert_eq!(check_pairing(PAIRING), Ok(()));
}

#[test]
fn refuses_other_files() {
    for bytes in [&b""[..], b"hello", b"<plist><dict/></plist>"] {
        assert!(matches!(check_pairing(bytes), Err(Failure::Pairing(_))));
    }
}

#[test]
fn says_when_nothing_is_listening() {
    let free = TcpListener::bind("127.0.0.1:0").unwrap();
    let port = free.local_addr().unwrap().port();
    drop(free);
    assert!(matches!(failure(port), Failure::Unreachable(_)));
}

#[test]
fn says_when_the_phone_hangs_up() {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let port = listener.local_addr().unwrap().port();
    std::thread::spawn(move || drop(listener.accept()));
    assert!(matches!(failure(port), Failure::Lost(_)));
}
