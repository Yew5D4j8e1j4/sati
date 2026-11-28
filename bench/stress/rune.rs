//! Standalone workloads staged as a Rune example. Uses only Rune's public API.
use rune::{col, el, row, text, Color, Cx, El, Env, GrowthSpec, ImageCache, Key, KeyEvent, Runtime, ScrollSpec, TextStyle};
use std::{cell::Cell, fs, ops::Range, path::Path, sync::Arc, time::Instant};

const SIZE: (f32, f32) = (800.0, 640.0);
const DT: f64 = 1.0 / 144.0;
const ROW_HEIGHT: f32 = 24.0;

fn emit(i: usize, start: Instant, built: usize, layout_nodes: usize, commits: u64, glyphs: usize) {
    let ns = start.elapsed().as_nanos();
    println!("sample {i} {ns} {built} {layout_nodes} {commits} {glyphs}");
}

fn key<S: 'static>(rt: &mut Runtime<S>, key: Key) {
    rt.key(KeyEvent { key, mods: Default::default() });
}

struct Targets {
    names: Vec<String>,
    pressed: Option<usize>,
}

fn target_view(s: &Targets, _: &mut Cx<Targets>) -> El {
    s.names.chunks(100).enumerate().fold(col().size(SIZE.0, SIZE.1), |root, (r, keys)| {
        let line = keys.iter().enumerate().fold(row().h(6.0), |line, (c, name)| {
            line.child(el().key(name.clone()).size(8.0, 6.0).focusable(true)
                .on_press(move |s: &mut Targets| s.pressed = Some(100 * r + c)))
        });
        root.child(line)
    })
}

fn targets(n: usize, warm: usize, samples: usize) {
    let names = (0..n).map(|i| format!("target-{i}")).collect();
    let mut rt = Runtime::new(Targets { names, pressed: None }, target_view, SIZE, Env::new(true, 1.0));
    rt.frame(DT);
    let penultimate = rt.state.names[n - 2].clone();
    let last = rt.state.names[n - 1].clone();
    let (x, y) = rt.find(&last).expect("last target not laid out");
    for i in 0..warm + samples {
        rt.state.pressed = None;
        // Prime focus outside the sample; each frame below forces a commit.
        rt.update(|_, tx| tx.focus(&penultimate, false));
        rt.frame(DT);
        let old_commits = rt.stats.commits;
        let start = Instant::now();
        if i % 2 == 0 {
            rt.pointer_down(x, y);
            rt.pointer_up(x, y);
        } else {
            key(&mut rt, Key::Tab);
        }
        rt.invalidate();
        rt.frame(DT);
        let end = start.elapsed();
        if i % 2 == 0 {
            assert_eq!(rt.state.pressed, Some(n - 1), "last target did not receive the click at {x},{y}");
        } else {
            rt.update_if(|_, tx| {
                let focused = tx.focused().and_then(|path| path.rsplit('/').next());
                assert_eq!(focused, Some(last.as_str()), "last target did not receive Tab focus");
                false
            });
        }
        assert!(rt.stats.layout_nodes >= n, "target layout lost elements");
        assert!(rt.stats.commits > old_commits);
        if i >= warm {
            println!("sample {} {} {} {} {} {}", i - warm, end.as_nanos(), n, rt.stats.layout_nodes, rt.stats.commits - old_commits, rt.stats.glyphs);
        }
    }
}

struct Data {
    keys: Vec<String>,
    order: Vec<usize>,
    version: u64,
    table: bool,
    built: Cell<usize>,
    visible: Range<usize>,
}

fn data_view(s: &Data, _: &mut Cx<Data>) -> El {
    col().w_full().h_full().child(col().key("viewport").size(400.0, 480.0).scroll(ScrollSpec { stick_bottom: false }).child(
        col().key("rows").w_full().growth(GrowthSpec::default())
            .virtual_rows(s.order.len(), ROW_HEIGHT, |s: &Data, i| s.keys[s.order[i]].as_str().into(), |s: &Data, i| {
                s.built.set(s.built.get() + 1);
                let line = row().w_full().h(ROW_HEIGHT);
                if s.table {
                    (0..3).fold(line, |line, _| {
                        line.child(el().w(100.0).child(text("Value").font(TextStyle::new(18.0, 400.0))))
                    })
                } else if s.keys[s.order[i]].starts_with("node-") {
                    line
                } else {
                    line.child(text("Row").font(TextStyle::new(18.0, 400.0)))
                }
            })
            .virtual_rows_version(s.version)
            .on_visible_rows(|s: &mut Data, range| { s.visible = range; false }),
    ))
}

fn rank(index: usize) -> u32 {
    (index as u32).wrapping_mul(0x9e3779b9)
}

fn sort(s: &mut Data, descending: bool) {
    s.order.sort_unstable_by(|&a, &b| if descending { rank(b).cmp(&rank(a)) } else { rank(a).cmp(&rank(b)) });
    s.version += 1;
}

fn collections(mode: &str, n: usize, warm: usize, samples: usize) {
    let tree = mode.starts_with("tree-");
    let table = mode.starts_with("table-");
    let prefix = if tree { "node" } else { "row" };
    let mut data = Data {
        keys: (0..n).map(|i| format!("{prefix}-{i}")).collect(),
        order: (0..n).collect(), version: 0, table,
        built: Cell::new(0), visible: 0..0,
    };
    // One root with many sibling children, matching Sati's tree dataset.
    let parents: Vec<_> = (0..n).map(|i| if i == 0 { None } else { Some(0usize) }).collect();
    if table { sort(&mut data, false); }
    let mut rt = Runtime::new(data, data_view, SIZE, Env::new(true, 1.0));
    rt.frame(DT);
    for i in 0..warm + samples {
        let seek = if tree { 0 } else { (i * 839) % (n - 100) };
        rt.state.built.set(0);
        let old_commits = rt.stats.commits;
        let expanded = mode != "tree-expand" || i % 2 == 0;
        let start = Instant::now();
        rt.update(|s, tx| {
            if mode == "table-sort" { sort(s, i % 2 == 0); }
            if mode == "tree-uncached" || mode == "tree-expand" {
                s.order.clear();
                s.order.extend(parents.iter().enumerate().filter_map(|(index, parent)| (parent.is_none() || expanded).then_some(index)));
                // A permanently expanded tree's keys haven't changed. Only charge Rune
                // for revalidating keys when the projection really changes.
                if mode == "tree-expand" { s.version += 1; }
            }
            if !tree { tx.scroll_to_instant("viewport", 0.0, seek as f32 * ROW_HEIGHT); }
        });
        rt.frame(DT);
        let end = start.elapsed();
        assert!(rt.stats.commits > old_commits, "no committed data frame");
        let requested = &rt.state.keys[rt.state.order[seek]];
        let target = rt.find(requested);
        assert!(target.is_some_and(|(_, y)| (0.0..480.0).contains(&y)),
            "requested row {seek} not painted in viewport: {target:?}, callback range {:?}", rt.state.visible);
        assert!(rt.state.visible.len() <= 32, "too many visible rows");
        assert!(rt.state.built.get() <= 512, "virtual list built {} rows for one frame", rt.state.built.get());
        assert_eq!(rt.state.order.len(), if expanded { n } else { 1 });
        if table {
            let r = seek..(seek + 20).min(rt.state.order.len());
            let descending = mode == "table-sort" && i % 2 == 0;
            assert!(rt.state.order[r].windows(2).all(|w| (rank(w[0]) < rank(w[1])) != descending));
        }
        if i >= warm {
            println!("sample {} {} {} {} {} {}", i - warm, end.as_nanos(), rt.state.built.get(), rt.stats.layout_nodes, rt.stats.commits - old_commits, rt.stats.glyphs);
        }
    }
}

fn images(n: usize, warm: usize, samples: usize, path: &Path) {
    let cache = ImageCache::new(Arc::new(|| {}));
    let paths: Vec<_> = (0..n).map(|i| path.join(format!("{i:03}.png"))).collect();
    for i in 0..warm + samples {
        let start = Instant::now();
        let handles: Vec<_> = (0..8).map(|j| {
            let p = &paths[(i * 8 + j) % n];
            if j == 0 { drop(cache.file(p, 32.0, 1.0)); }
            cache.file(p, 32.0, 1.0)
        }).collect();
        for image in &handles { assert_eq!(image.wait().expect("fixture decode"), [32, 32]); }
        drop(handles);
        if i >= warm { emit(i - warm, start, 8, 0, 0, 0); }
    }
}

struct Mixed { tiles: usize, image: rune::Image }

fn mixed_view(s: &Mixed, _: &mut Cx<Mixed>) -> El {
    (0..s.tiles.div_ceil(8)).fold(col().size(SIZE.0, SIZE.1).fill(Color::BLACK), |root, r| {
        root.child((0..(s.tiles - r * 8).min(8)).fold(row().size(800.0, 19.0).clip_rounded(0.0), |line, _| {
            line.child(row().size(100.0, 19.0).fill(Color::WHITE.alpha(0.25))
                .child(el().size(14.0, 14.0).pixels(s.image.pixels()))
                .child(text("Sati 12345").font(TextStyle::new(12.0, 400.0))))
        }))
    })
}

fn mixed(n: usize, warm: usize, samples: usize, path: &Path) {
    let cache = ImageCache::new(Arc::new(|| {}));
    let image = cache.file(path.join("000.png"), 32.0, 1.0);
    image.wait().expect("fixture decode");
    let mut rt = Runtime::new(Mixed { tiles: n, image }, mixed_view, SIZE, Env::new(true, 1.0));
    for i in 0..warm + samples {
        let commits = rt.stats.commits;
        let start = Instant::now();
        rt.invalidate();
        rt.frame(DT);
        assert!(rt.stats.commits > commits && rt.stats.layout_nodes >= 3 * n);
        if i >= warm { emit(i - warm, start, n, rt.stats.layout_nodes, rt.stats.commits - commits, rt.stats.glyphs); }
    }
}

fn main() {
    let args: Vec<_> = std::env::args().collect();
    assert_eq!(args.len(), 6, "usage: sati_rune_stress CASE SIZE WARM SAMPLES FIXTURES");
    let (case, n, warm, samples, path) = (
        args[1].as_str(), args[2].parse().unwrap(), args[3].parse().unwrap(), args[4].parse().unwrap(), Path::new(&args[5]),
    );
    match case {
        "targets" => targets(n, warm, samples),
        "list" | "table-warm" | "table-sort" | "tree-warm" | "tree-uncached" | "tree-expand" => collections(case, n, warm, samples),
        "images-decode" => images(n, warm, samples, path),
        "mixed-cpu" => mixed(n, warm, samples, path),
        _ => panic!("unknown case {case}"),
    }
    if let Ok(info) = fs::read_to_string("/proc/self/status") {
        if let Some(line) = info.lines().find_map(|line| line.strip_prefix("VmHWM:")) {
            println!("memory {}", line.trim());
        }
    }
    println!("complete");
}
