//! Rune's normal window path, using its public frame-encoding callback.
use rune::{App, AppSpec, Color, Cx, El, FrameOutcome, Image, ImageCache, TextStyle, Tx, col, el, row, text};
use std::{path::Path, sync::{Arc, OnceLock, atomic::{AtomicBool, Ordering}}, time::Duration};

static CONFIG: OnceLock<(usize, Image)> = OnceLock::new();
static DONE: AtomicBool = AtomicBool::new(false);

struct Mixed { tiles: usize, image: Image, pulse: bool }

fn init() -> Mixed {
    let (tiles, image) = CONFIG.get().expect("scene config");
    Mixed { tiles: *tiles, image: image.clone(), pulse: false }
}

fn poll(s: &mut Mixed, _: f64, tx: &mut Tx) -> bool {
    if DONE.load(Ordering::Relaxed) {
        tx.quit();
        return false;
    }
    tx.wake_after(Duration::from_millis(1));
    s.pulse = !s.pulse;
    true
}

fn view(s: &Mixed, _: &mut Cx<Mixed>) -> El {
    let background = if s.pulse { Color::WHITE.alpha(0.06) } else { Color::WHITE.alpha(0.07) };
    (0..s.tiles.div_ceil(8)).fold(col().size(800.0, 640.0).fill(background), |root, r| {
        root.child((0..(s.tiles - r * 8).min(8)).fold(row().size(800.0, 19.0).clip_rounded(0.0), |line, _| {
            line.child(row().size(100.0, 19.0).fill(Color::WHITE.alpha(0.25))
                .child(el().size(14.0, 14.0).pixels(s.image.pixels()))
                .child(text("Sati 12345").font(TextStyle::new(12.0, 400.0))))
        }))
    })
}

fn main() {
    let args: Vec<_> = std::env::args().collect();
    assert_eq!(args.len(), 6, "usage: sati_rune_window CASE SIZE WARM SAMPLES FIXTURES");
    let n: usize = args[2].parse().unwrap();
    let warm: usize = args[3].parse().unwrap();
    let samples: usize = args[4].parse().unwrap();
    let cache = ImageCache::new(Arc::new(|| {}));
    let image = cache.file(Path::new(&args[5]).join("000.png"), 32.0, 1.0);
    image.wait().expect("fixture");
    CONFIG.set((n, image)).expect("one scene");
    let mut last = None;
    let (mut drawn, mut skipped) = (0, 0);
    let spec = AppSpec { poll: Some(poll), ..AppSpec::new("Sati benchmark — Rune", (800.0, 640.0), init, view) };
    App::new(spec).args(["sati_rune_window".to_owned()])
        .on_frame_drawn(move |rt| {
            assert!(rt.stats.layout_nodes >= 3 * n, "mixed scene lost tiles");
            assert_eq!(rt.stats.glyphs, 9 * n);
        })
        .on_frame_encoded(move |frame| {
            if DONE.load(Ordering::Relaxed) { return; }
            if frame.outcome() != FrameOutcome::Drawn { skipped += 1; return; }
            let previous = last.replace(frame.at());
            if drawn >= warm {
                let gap = frame.at().saturating_duration_since(previous.expect("warm frame")).as_nanos();
                let update = (frame.update_ms().expect("update") * 1e6).round() as u64;
                let encode = (frame.encode_ms().expect("encode") * 1e6).round() as u64;
                println!("sample {} {} {n} 0 0 {} {gap} {update} {encode} {skipped}", drawn - warm, update + encode, n * 9);
            }
            skipped = 0;
            drawn += 1;
            if drawn == warm + samples {
                if let Ok(info) = std::fs::read_to_string("/proc/self/status") {
                    if let Some(line) = info.lines().find_map(|line| line.strip_prefix("VmHWM:")) {
                        println!("memory {}", line.trim());
                    }
                }
                println!("complete");
                DONE.store(true, Ordering::Relaxed);
            }
        })
        .run();
    assert!(DONE.load(Ordering::Relaxed), "window closed before requested frame count");
}
