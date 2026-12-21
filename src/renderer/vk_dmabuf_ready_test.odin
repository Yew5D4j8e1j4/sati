#+build linux
package renderer

import "core:sys/posix"
import "core:testing"
import plat "../platform"
import vk "vendor:vulkan"

when ODIN_PLATFORM_SUBTARGET != .Android {

@(test)
dmabuf_readiness_waits_for_release_and_gpu_completion :: proc(t: ^testing.T) {
	p: VK_Painter
	if !vk_painter_init(&p, .Integrated) {return}
	defer vk_painter_destroy(&p)

	pipe: [2]posix.FD
	if !testing.expect(t, posix.pipe(&pipe) == .OK) {return}
	defer {
		_ = posix.close(pipe[0])
		_ = posix.close(pipe[1])
	}
	// Join the readiness worker before closing the wake pipe.
	defer vk_dmabuf_destroy_readiness(&p)
	presenter := plat.DMABUF_Presenter{
		data = &pipe[1],
		wake = proc(data: rawptr) {
			byte := u8(1)
			_ = posix.write((cast(^posix.FD)data)^, &byte, 1)
		},
		supports_explicit_sync = proc(_: rawptr) -> bool {return true},
		buffer_busy = proc(_: rawptr, _: plat.DMABUF_Buffer) -> bool {return true},
	}
	if !testing.expect(t, vk_dmabuf_init_readiness(&p, presenter)) {return}

	wait_for_wake :: proc(t: ^testing.T, fd: posix.FD) -> bool {
		poll_fd := posix.pollfd{fd = fd, events = {.IN}}
		if !testing.expect(t, posix.poll(&poll_fd, 1, 5000) == 1 && .IN in poll_fd.revents) {return false}
		byte: u8
		return testing.expect(t, posix.read(fd, &byte, 1) == 1)
	}

	device := p.shared.dev.device
	signal :: proc(device: vk.Device, sem: vk.Semaphore, point: u64) -> vk.Result {
		info := vk.SemaphoreSignalInfo{sType = .SEMAPHORE_SIGNAL_INFO, semaphore = sem, value = point}
		return vk.SignalSemaphore(device, &info)
	}
	// Hold every compositor release, even if GPU work for another slot is done.
	for &slot, i in p.slots {
		ok: bool
		slot.rel_sem, ok = vk_dmabuf_make_timeline(&p.shared.dev, p.dmabuf_waiter.explicit_sync)
		if !testing.expect(t, ok) {return}
		slot.wl_buf = plat.DMABUF_Buffer(i + 1)
		slot.explicit_sync = true
		slot.rel_pt = 1
	}
	// The compositor may release a discarded buffer before the GPU completes.
	p.slots[0].gpu_point = 1
	// Keep teardown safe even when an assertion below exits the test early.
	defer if p.dmabuf_submitted != 0 && p.dmabuf_completed == 0 {
		_ = signal(device, p.dmabuf_waiter.completed, 1)
	}
	p.dmabuf_submitted = 1
	index, ok := vk_dmabuf_pick_slot(&p, presenter)
	testing.expect(t, ok && index == -1)
	testing.expect(t, !vk_dmabuf_can_render(&p, presenter))
	testing.expect_value(t, signal(device, p.slots[0].rel_sem, 1), vk.Result.SUCCESS)
	if !wait_for_wake(t, pipe[0]) {return}
	testing.expect(t, !vk_dmabuf_can_render(&p, presenter))

	point := u64(1)
	timeline := vk.TimelineSemaphoreSubmitInfo{
		sType = .TIMELINE_SEMAPHORE_SUBMIT_INFO,
		signalSemaphoreValueCount = 1, pSignalSemaphoreValues = &point,
	}
	submit := vk.SubmitInfo{
		sType = .SUBMIT_INFO, pNext = &timeline,
		signalSemaphoreCount = 1, pSignalSemaphores = &p.dmabuf_waiter.completed,
	}
	if !testing.expect_value(t, vk.QueueSubmit(p.shared.dev.queue, 1, &submit, 0), vk.Result.SUCCESS) {return}
	if !wait_for_wake(t, pipe[0]) {return}
	testing.expect(t, vk_dmabuf_can_render(&p, presenter))
	index, ok = vk_dmabuf_pick_slot(&p, presenter)
	testing.expect(t, ok && index == 0)

	// Closing the renderer must interrupt indefinitely held compositor points.
	p.slots[0].rel_pt = 2
	index, ok = vk_dmabuf_pick_slot(&p, presenter)
	testing.expect(t, ok && index == -1)
}

}
