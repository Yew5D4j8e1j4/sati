#+build linux
package renderer

import "base:runtime"
import "core:sync"
import "core:sys/posix"
import "core:thread"
import plat "../platform"
import vk "vendor:vulkan"

when ODIN_PLATFORM_SUBTARGET != .Android {

VK_DMABUF_Readiness :: struct {
	dmabuf_waiter: ^VK_DMABUF_Waiter,
	dmabuf_submitted, dmabuf_completed: u64,
	dmabuf_blocked: bool,
	dmabuf_trace: bool,
	dmabuf_sync_file_failed: bool,
	dmabuf_retired: [dynamic]VK_Retired_Resource,
}

@(private)
VK_DMABUF_Wait_Set :: struct {
	count: u32,
	semaphores: [VK_DMABUF_RING_SLOTS + 2]vk.Semaphore,
	points: [VK_DMABUF_RING_SLOTS + 2]u64,
}

@(private)
VK_DMABUF_Waiter :: struct {
	device: vk.Device,
	wake: proc(rawptr),
	wake_data: rawptr,
	worker: ^thread.Thread,
	interrupt: vk.Semaphore,
	completed: vk.Semaphore,
	explicit_sync: bool,
	mutex: sync.Mutex,
	work: sync.Cond,
	generation: u64,
	pending: VK_DMABUF_Wait_Set,
	stopping: bool,
	failed: bool,
}

@(private)
vk_dmabuf_make_timeline :: proc(dev: ^VK_Device, exportable: bool) -> (vk.Semaphore, bool) {
	if exportable {
		sem, fd, ok := vk_create_syncobj_timeline(dev)
		if ok {_ = posix.close(posix.FD(fd))}
		return sem, ok
	}
	timeline := vk.SemaphoreTypeCreateInfo{sType = .SEMAPHORE_TYPE_CREATE_INFO, semaphoreType = .TIMELINE}
	info := vk.SemaphoreCreateInfo{sType = .SEMAPHORE_CREATE_INFO, pNext = &timeline}
	sem: vk.Semaphore
	ok := vk.CreateSemaphore(dev.device, &info, nil, &sem) == .SUCCESS
	return sem, ok
}

vk_dmabuf_init_readiness :: proc(p: ^VK_Painter, presenter: plat.DMABUF_Presenter) -> bool {
	if presenter.wake == nil {return false}
	waiter := new(VK_DMABUF_Waiter, p.allocator)
	if waiter == nil {return false}
	p.dmabuf_waiter = waiter
	p.dmabuf_trace = posix.getenv("SATI_DMABUF_TRACE") != nil
	p.dmabuf_retired.allocator = p.allocator
	waiter.device = p.shared.dev.device
	waiter.wake, waiter.wake_data = presenter.wake, presenter.data
	waiter.explicit_sync = p.shared.dev.has_explicit_sync && presenter.supports_explicit_sync != nil &&
	                       presenter.supports_explicit_sync(presenter.data)
	ok: bool
	// With explicit sync, use the same semaphore payload type for completion,
	// compositor release and interruption. RADV can then wait on all points in
	// one DRM syncobj ioctl rather than testing unlike sync types in a loop.
	if waiter.completed, ok = vk_dmabuf_make_timeline(&p.shared.dev, waiter.explicit_sync); !ok {return false}
	if waiter.interrupt, ok = vk_dmabuf_make_timeline(&p.shared.dev, waiter.explicit_sync); !ok {return false}
	waiter.worker = thread.create_and_start_with_data(waiter, vk_dmabuf_wait_worker)
	return waiter.worker != nil
}

@(private)
vk_dmabuf_wait_worker :: proc(data: rawptr) {
	context = runtime.default_context()
	waiter := cast(^VK_DMABUF_Waiter)data
	sync.mutex_lock(&waiter.mutex)
	defer sync.mutex_unlock(&waiter.mutex)
	for !waiter.stopping {
		if waiter.pending.count == 0 {
			sync.cond_wait(&waiter.work, &waiter.mutex)
			continue
		}
		wait := waiter.pending
		generation := waiter.generation
		wait.semaphores[wait.count] = waiter.interrupt
		wait.points[wait.count] = generation + 1
		info := vk.SemaphoreWaitInfo{
			sType = .SEMAPHORE_WAIT_INFO, flags = {.ANY}, semaphoreCount = wait.count + 1,
			pSemaphores = raw_data(wait.semaphores[:]), pValues = raw_data(wait.points[:]),
		}
		sync.mutex_unlock(&waiter.mutex)
		result := vk.WaitSemaphores(waiter.device, &info, max(u64))
		sync.mutex_lock(&waiter.mutex)
		if waiter.stopping {return}
		if result != .SUCCESS {
			waiter.failed = true
			waiter.wake(waiter.wake_data)
			return
		}
		if generation == waiter.generation {
			waiter.pending = {}
			waiter.wake(waiter.wake_data)
		}
	}
}

@(private)
vk_dmabuf_update_wait :: proc(waiter: ^VK_DMABUF_Waiter, wait: VK_DMABUF_Wait_Set) -> bool {
	sync.mutex_guard(&waiter.mutex)
	if waiter.failed {return false}
	if waiter.pending == wait {return true}
	waiter.generation += 1
	signal := vk.SemaphoreSignalInfo{
		sType = .SEMAPHORE_SIGNAL_INFO, semaphore = waiter.interrupt, value = waiter.generation,
	}
	if vk.SignalSemaphore(waiter.device, &signal) != .SUCCESS {
		waiter.failed = true
		return false
	}
	waiter.pending = wait
	sync.cond_signal(&waiter.work)
	return true
}

@(private)
vk_dmabuf_destroy_readiness :: proc(p: ^VK_Painter) {
	waiter := p.dmabuf_waiter
	if waiter == nil {return}
	if waiter.worker != nil {
		sync.mutex_lock(&waiter.mutex)
		waiter.stopping = true
		signal := vk.SemaphoreSignalInfo{
			sType = .SEMAPHORE_SIGNAL_INFO, semaphore = waiter.interrupt, value = waiter.generation + 1,
		}
		_ = vk.SignalSemaphore(waiter.device, &signal)
		sync.cond_signal(&waiter.work)
		sync.mutex_unlock(&waiter.mutex)
		thread.join(waiter.worker)
		thread.destroy(waiter.worker)
	}
	if p.dmabuf_submitted != 0 {
		info := vk.SemaphoreWaitInfo{
			sType = .SEMAPHORE_WAIT_INFO, semaphoreCount = 1,
			pSemaphores = &waiter.completed, pValues = &p.dmabuf_submitted,
		}
		_ = vk.WaitSemaphores(waiter.device, &info, max(u64))
	}
	vk_dmabuf_reap(p, max(u64))
	delete(p.dmabuf_retired)
	if waiter.completed != 0 {vk.DestroySemaphore(waiter.device, waiter.completed, nil)}
	if waiter.interrupt != 0 {vk.DestroySemaphore(waiter.device, waiter.interrupt, nil)}
	free(waiter, p.allocator)
	p.dmabuf_waiter = nil
}

@(private)
vk_dmabuf_reap :: proc(p: ^VK_Painter, completed: u64) {
	keep := 0
	for &retired in p.dmabuf_retired {
		if retired.point <= completed {
			switch &res in retired.resource {
			case VK_Buffer: vk_destroy_buffer(&p.shared.dev, &res)
			case VK_Image: vk_destroy_image(&p.shared.dev, &res)
			}
		} else {
			p.dmabuf_retired[keep] = retired
			keep += 1
		}
	}
	resize(&p.dmabuf_retired, keep)
}

@(private)
vk_dmabuf_pick_slot :: proc(p: ^VK_Painter, presenter: plat.DMABUF_Presenter) -> (index: int, ok: bool) {
	waiter := p.dmabuf_waiter
	if waiter == nil {return -1, false}
	completed: u64
	if p.dmabuf_submitted != p.dmabuf_completed &&
	   vk.GetSemaphoreCounterValue(waiter.device, waiter.completed, &completed) != .SUCCESS {return -1, false}
	p.dmabuf_completed = max(p.dmabuf_completed, completed)
	vk_dmabuf_reap(p, p.dmabuf_completed)

	wait: VK_DMABUF_Wait_Set
	next_gpu := max(u64)
	for &slot, i in p.slots {
		if slot.wl_buf != 0 {
			if slot.explicit_sync && slot.rel_pt > 0 {
				released: u64
				if vk.GetSemaphoreCounterValue(waiter.device, slot.rel_sem, &released) != .SUCCESS {return -1, false}
				if released < slot.rel_pt {
					wait.semaphores[wait.count] = slot.rel_sem
					wait.points[wait.count] = slot.rel_pt
					wait.count += 1
					continue
				}
			} else if !slot.explicit_sync && presenter.buffer_busy(presenter.data, slot.wl_buf) {
				// Implicit synchronization wakes via wl_buffer.release.
				continue
			}
		}
		if slot.gpu_point <= p.dmabuf_completed {
			if p.dmabuf_blocked && !vk_dmabuf_update_wait(waiter, {}) {return -1, false}
			p.dmabuf_blocked = false
			return i, true
		}
		next_gpu = min(next_gpu, slot.gpu_point)
	}
	if next_gpu != max(u64) {
		wait.semaphores[wait.count] = waiter.completed
		wait.points[wait.count] = next_gpu
		wait.count += 1
	}
	p.dmabuf_blocked = true
	return -1, vk_dmabuf_update_wait(waiter, wait)
}

// Only check buffer ownership here after a render found the ring busy.
vk_dmabuf_can_render :: proc(p: ^VK_Painter, presenter: plat.DMABUF_Presenter) -> bool {
	if !p.dmabuf_blocked {return true}
	slot, ok := vk_dmabuf_pick_slot(p, presenter)
	return slot >= 0 || !ok
}

}
