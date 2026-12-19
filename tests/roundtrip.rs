use wink_transfer::{pack, unpack};

#[test]
fn raw_audio_and_video() {
    let voice = vec![42u8; 10000];
    let track = b"opaque-video";
    for (kind, main, side) in [
        (0, &track[..], &[][..]),
        (2, &voice[..], &[]),
        (3, &track[..], &voice),
        (3, &track[..], &[]),
        (2, &[15u8][..], &[]),
    ] {
        let wire = pack(kind, main, side).unwrap();
        assert_eq!(unpack(&wire).unwrap(), (kind, main.to_vec(), side.to_vec()));
        if !side.is_empty() || main.len() == voice.len() {
            assert!(wire.len() < voice.len())
        }
        for n in 0..wire.len() {
            assert!(unpack(&wire[..n]).is_err());
        }
        let mut bad = wire.clone();
        *bad.last_mut().unwrap() ^= 1;
        assert!(unpack(&bad).is_err());
        let mut trailing = wire;
        trailing.push(0);
        assert!(unpack(&trailing).is_err());
    }
}

#[test]
fn invalid_inputs() {
    assert!(pack(4, b"test", &[]).is_err());
    for kind in 0..=3 {
        assert!(pack(kind, &[], &[]).is_err());
    }
    for kind in 0..=2 {
        assert!(pack(kind, b"v", b"a").is_err());
    }
}
