# Execution contracts

Each row names the trigger, required result, and failure the test is meant to
catch. A checked boundary is not proof of every branch in its subsystem.

## Frame and input

| Trigger | Required result | Must never happen | Test |
|---|---|---|---|
| State, scratch, or Clay allocation fails | Return `Out_Of_Memory`, release prior allocations, allow retry | Publish a partial context or replace the active Clay context | `init_allocation_failures_release_partial_context_and_allow_retry` |
| First frame; 99/100/101/250 ms; repeated or backward tick | Layout delta is 0 on first/non-forward samples and capped at 100 ms; animation advances by full elapsed seconds | Clock underflow, animation cap, or ms treated as seconds | `frame_clock_caps_layout_delta_but_animation_keeps_elapsed_time` |
| Clay transition steps across 160 ms, 15 ms, 0 ms and 250 ms | Advance by 0.100, 0.015, 0 and 0.100 seconds | Feed Clay milliseconds or advance on a repeated tick | `clay_transition_receives_capped_seconds_from_frame_end` |
| 63/64/65 motion events, then another frame | Preserve the first 64 in FIFO order; drain and accept new events | Overwrite retained samples or replay them next frame | `input_queue_keeps_fifo_prefix_at_capacity_and_accepts_next_frame` |
| Quit or window close after 64 queued events | End the frame loop without consuming a queue slot | Drop the close request | `input_queue_keeps_fifo_prefix_at_capacity_and_accepts_next_frame` |
| Mouse/key release, focus loss, or touch cancel after a motion burst | Replace an older motion sample; route the terminal event in order | Leave a held control stuck or synthesize a click from lost pointer travel | `input_overflow_releases_or_cancels_captures_without_false_clicks`, `input_overflow_delivers_touch_cancel` |
| Release cannot fit and no motion can be evicted | Discard the ambiguous batch and cancel keyboard, pointer, and touch capture | Replay an unmatched press or activate on the canceled release | `input_overflow_releases_or_cancels_captures_without_false_clicks` |
| Hit-target capacity exceeded; grow fails; retry succeeds | Keep completed targets on failure; include the extra target after growth | Lose or replace the old hit scene on allocation failure | `hit_target_overflow_and_failed_growth_preserve_completed_targets` |
| Nested scroller, clipped controls, or disabled item | Inner viewport gets wheel input; focus scrolls into view and skips disabled items | Ancestor also scrolls or disabled item activates | `nested_scrollpanes_route_wheel_to_the_inner_viewport`, `tab_navigation_scrolls_clipped_controls_into_view`, `selection_widgets_skip_disabled_items` |
| Vertical wheel over a horizontal pane or clipped progress bar | Pass vertical input to the parent; keep horizontal input in the strip | Swallow an axis or route using a later mouse move | `wheel_skips_progress_and_routes_horizontal_and_vertical_independently` |
| Wheel crosses a nested or floating pane | Keep the gesture owner at edges; re-pick after 180 ms idle | Hand off during a gesture | `wheel_latch_survives_crossing_nested_and_floating_panes_until_pause` |
| Tree or sorted table workspace allocation fails | Reject the frame, preserve selection and sort state, allow a retry with workspace | Index an empty slice or accidentally enable disabled rows | `tree_workspace_failure_rejects_frame_without_losing_selection`, `table_workspace_failure_preserves_sort_selection_and_disabled_rows` |
| 100k inline list/table rows | Submit only nearby rows; reveal keyboard selection; keep source IDs and sort state | Build all rows or shift cell geometry when a column is hidden | `inline_vlist_submits_only_nearby_rows_and_reveals_keyboard_selection`, `inline_table_uses_sort_state_and_source_order_without_cell_callbacks` |
| Grid spans; tile wrap at exact width and one less | Preserve grid hit geometry and tile identities across reflow | Ignore track gaps, stretch a partial row, or lose input | `grid_places_spans_inline_and_preserves_hit_geometry`, `tilepane_wraps_at_exact_width_and_reflows_without_changing_ids` |
| Tween delay, retarget, or disappearance | Start on schedule; retarget from the current value; re-entry starts fresh | Consume idle time before the request or leak progress across tracks | `animation_delay_and_idle`, `animation_retarget_and_duplicate_sample`, `animation_tracks_are_independent_and_reenter` |

## Resources

| Trigger | Required result | Must never happen | Test |
|---|---|---|---|
| 15/16/17 font loads; release and reload | Reject the 17th; preserve existing faces; issue a new handle | Change the default on rejection or revive the freed handle | `font_table_rejects_overflow_and_keeps_stale_handles_invalid` |
| Missing, corrupt, or ambiguous font source | Reject it; preserve the default; accept a later valid font | Register a partial face or replace the live default | `invalid_font_sources_preserve_the_default_and_allow_a_valid_load` |
| Glyph table full; all pages pinned; next frame | Reject a new glyph; evict the unused page when eligible; reindex survivors | Evict a page used this frame or leave stale hash entries | `glyph_table_keeps_pages_used_this_frame_and_reindexes_after_eviction` |
| Glyph exceeds an empty page or all pages are full | Reject impossible sizes before eviction; reuse only unpinned space | Wrap an oversized row or evict a live glyph | `glyph_atlas_rejects_oversized_rects_and_reuses_only_unpinned_pages` |
| Image 129/257; repeated slot reuse | Double capacity at each boundary; preserve live handles | Resolve a released generation | `image_slots_reuse_capacity_without_reviving_stale_handles` |
| 7/8/9 upload results; 4 MiB byte boundary | Drain in FIFO order, at most eight; oversized head drains alone | Starve the large result, skip the head, or lose budget accounting | `image_upload_budget_keeps_fifo_at_count_and_byte_limits` |
| Full decode mailbox; cancel a pending job and a ready result | Resume after a slot opens; drain survivors in order; join even while backpressured | Deliver canceled work, reorder survivors, or wait forever on shutdown | `image_worker_cancels_queued_and_ready_jobs_and_drains_in_order` |
| Decode results reach 16 MiB or one result exceeds it | Accept equality; wait above the budget; drain an oversized result alone | Overcommit a nonempty mailbox or starve the oversized head | `image_worker_applies_byte_backpressure_and_accepts_oversized_result` |
| Late decode after destroy; missing file | Ignore the stale completion; mark the missing file failed | Write into the replacement slot or mark a failed decode ready | `async_images_upload_after_first_frame` (GPU) |
| Reuse an atlas tile beside a live tile | Keep neighboring texels; replicate the edge gutter; keep mipmapped images standalone | Bleed, overwrite a live tile, or reuse the old handle | `image_batch_uploads_shared_atlas_tiles_and_reuses_cells` (GPU) |

## Paint and rendering

| Trigger | Required result | Must never happen | Test |
|---|---|---|---|
| `PAINT_COMMAND_CAPACITY ± 1`; unmatched clip or overlay marker | Accept through the cap; reject malformed or excess commands; recover next frame | Publish a partial command list or carry scopes forward | `paint_rejects_partial_frames_and_recovers_after_invalid_scopes` |
| Clip/overlay depth at limit; extra push; unwind | Reject excess, preserve parent, and return to empty | Overwrite a saved scope or pop below zero | `paint_scope_stacks_reject_overflow_without_losing_parents` |
| Gradient or overlay-node table fills | Preserve existing entries and reject the extra entry | Wrap a paint index or overwrite live entries | `paint_tables_refuse_new_entries_at_capacity` |
| Quad capacity ±1; 16th and 17th distinct textures | Reject over-capacity frame; split on a new texture past the slot limit; reuse existing slots | Submit a partial frame or split on duplicate texture | `quad_collection_rejects_overflow_then_accepts_next_frame`, `texture_batch_splits_only_for_a_new_texture_past_capacity` |
| Recovery throttled, then creation fails, then succeeds | Skip drawing; enforce the retry delay; rebuild and reload images | Draw stale GPU resources or lose image dimensions | `gpu_device_rebuild_reloads_images_without_reviving_old_textures` (windowed GPU) |
| Rounded clips, gradients, borders, and shadows overlap | Render the shared paint to the expected pixels | Pass geometry checks while output pixels are wrong | `gpu_shared_paint_readback` (GPU) |

## Run and read results

Run from the repository root. GPU tests are registered only when enabled.
Windowed recovery was checked on Wayland; the offscreen driver rejected
reclaiming the swapchain.

```sh
odin test sati
python3 -B bench/stress/run_assertions.py
SDL_VIDEODRIVER=offscreen odin test sati -define:SATI_GPU_TESTS=true
SDL_VIDEODRIVER=wayland odin test sati -define:SATI_GPU_RECOVERY_TESTS=true \
  -define:ODIN_TEST_NAMES=gpu_device_rebuild_reloads_images_without_reviving_old_textures
```

Use the [steady-state runner](../bench/stress/run.py) for scale and the
[image runner](../bench/stress/run_images.py) for decode/upload bursts and churn.
Use `--strict` for workloads expected to pass; the full preset also probes limits.

| Full-preset case | Observed boundary |
|---|---|
| Focusable layout boxes | 8,000 pass by default; 10,000 pass after `CLAY.SetMaxElementCount(16_384)` before init |
| Uncached 100k-node tree | 8 MiB scratch passes; default 2 MiB rejects the frame with a scratch diagnostic |
| Mixed draw workload | 180 tiles passed; 192 and 256 correctly exceeded the 2,048-instance cap |

Deliberate defects confirmed failures for both time-unit mistakes, clamped
animation, overwritten input, rejected exact upload budget, lost decode
cancellation, and partially accepted paint/quad frames.

The assertion runner checks invalid calls in child processes: lifecycle,
layout/paint inputs, resource lifetime, and widget arguments. A crash or a
different assertion message/source file fails the scenario.

**Open paths:** SDL/TTF/GPU failures beyond the cases above; cancellation during
decode/shutdown races; other GPU/window backends.
Sati calls Clay scroll update with drag disabled, so Clay does not consume its
delta there.
