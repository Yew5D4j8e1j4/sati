"""Generate separate, standalone Odin packages, including true empty/hello baselines."""
CASES = ("empty", "hello", "sdl-linked", "sdl-init", "window", "show", "gpu",
         "gpu-clear", "clay", "clay-layout", "window-clay", "headless-sati",
         "blank-sati", "text-sati", "demo")


def program(case, traced):
    imports, body = [], []

    def add(code):
        body.extend(code.strip().splitlines())

    def mark(name):
        if traced:
            add(f'meter.mark("{name}")')

    if traced:
        imports.append('import "../meter"')
        mark("main")
        add("defer meter.dump()")
    if case == "hello":
        imports.append('import "core:fmt"')
        add('fmt.println("hello world")')
    sdl = case in CASES[2:8] or case == "window-clay"
    if sdl:
        imports.append('import SDL "vendor:sdl3"')
    if sdl and case != "sdl-linked":
        add('assert(SDL.Init({.VIDEO})); defer SDL.Quit()')
        mark("sdl")
    if sdl and case not in ("sdl-linked", "sdl-init"):
        add('w := SDL.CreateWindow("Startup bench", 900, 600, {.HIDDEN, .RESIZABLE, .HIGH_PIXEL_DENSITY})')
        add('assert(w != nil); defer SDL.DestroyWindow(w)')
        mark("window")
    if case in ("gpu", "gpu-clear"):
        add('''p := SDL.CreateProperties()
assert(SDL.SetBooleanProperty(p, SDL.PROP_GPU_DEVICE_CREATE_SHADERS_SPIRV_BOOLEAN, true))
assert(SDL.SetBooleanProperty(p, SDL.PROP_GPU_DEVICE_CREATE_PREFERLOWPOWER_BOOLEAN, true))
d := SDL.CreateGPUDeviceWithProperties(p)
SDL.DestroyProperties(p)
assert(d != nil); defer SDL.DestroyGPUDevice(d)''')
        mark("device")
        add("assert(SDL.ClaimWindowForGPUDevice(d, w)); defer SDL.ReleaseWindowFromGPUDevice(d, w)")
        mark("claim")
    if case in ("show", "gpu-clear"):
        add("assert(SDL.ShowWindow(w))")
        mark("show")
    if case == "gpu-clear":
        add('''cmd := SDL.AcquireGPUCommandBuffer(d)
assert(cmd != nil)
tex: ^SDL.GPUTexture
assert(SDL.WaitAndAcquireGPUSwapchainTexture(cmd, w, &tex, nil, nil) && tex != nil)
target := SDL.GPUColorTargetInfo{texture = tex, load_op = .CLEAR, store_op = .STORE, clear_color = {0,0,0,1}}
pass := SDL.BeginGPURenderPass(cmd, &target, 1, nil)
assert(pass != nil)
SDL.EndGPURenderPass(pass)
assert(SDL.SubmitGPUCommandBuffer(cmd))''')
        mark("submit")
        add("assert(SDL.WaitForGPUIdle(d))")
        mark("idle")
    if case in ("clay", "clay-layout", "window-clay"):
        imports += ['import CLAY "../clay"', 'import "core:mem"', 'import "core:c"']
        add('''memory, err := mem.alloc_bytes(int(CLAY.MinMemorySize()), alignment = 16)
assert(err == nil); defer delete(memory)
arena := CLAY.CreateArenaWithCapacityAndMemory(c.size_t(len(memory)), raw_data(memory))
assert(CLAY.Initialize(arena, {900,600}, {}) != nil)''')
        mark("clay")
        if case == "clay-layout":
            add('CLAY.BeginLayout(); _ = CLAY.EndLayout(0)')
            mark("layout")
    if case in ("headless-sati", "blank-sati", "text-sati"):
        imports.append('import sati "../sati"')
        add(f'assert(sati.init({{headless = {str(case == "headless-sati").lower()}}}) == .None); defer sati.deinit()')
        mark("init")
        if case == "text-sati":
            add('_, err := sati.load_font({path = "assets/NotoSans-Regular.ttf"}); assert(err == .None)')
            mark("font")
        add("assert(sati.frame_begin())")
        if case == "text-sati":
            add('sati.text("hello world", {font_size = 20, color = {255,255,255,255}})')
        add("assert(sati.frame_end())")
    mark("done")
    return "package main\n" + "\n".join(imports) + "\nmain :: proc() {\n\t" + "\n\t".join(body) + "\n}\n"
