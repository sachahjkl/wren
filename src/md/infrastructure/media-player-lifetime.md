# Media player lifetime

How a `media.Player` (`src/media/player.fm`) and its `Track_Store`s (`src/media/store.fm`) end, and why the owner
never waits for the player's threads.

## The problem

A player decodes on its own threads: a video thread and an audio thread. Each thread calls a decoder of the system
(Media Foundation on Windows, VA-API on Linux) or a built-in one. A system decoder can hang. On a Windows CI runner,
Microsoft's H.264 decoder (`msmpeg2vdec.dll`) did not return from `ProcessOutput`.

`player_destroy` joined the threads with no bound. The owner calls it on the interface thread: a tab that closes
(`tab_free` → `page_cleanup` → `media_destroy` → `media_teardown`), a new load, a source buffer that goes. So the hang
of a decoder froze the interface until the shutdown watchdog ended the process 10 s later. A user who closes a tab
with a video can hit the same freeze.

The interface thread never waits for something it does not control. So `player_destroy` does not join.

## The design

### The player owns the audio output preference

Copy the profile's audio output choice into each player before starting its workers.
A player can outlive its page and profile, so it never borrows their settings.
Preference changes apply to new players. The audio worker honours the environment override when it opens an output.
In automatic mode, it tries the device first and uses the clocked null output if the device cannot open.

The worker checks output progress while decoding, waiting for room, retrying a short write and draining at end of stream.
Pause disarms the deadline. After confirmed playback the worker can reopen the device once. Further loss uses clocked
silence. The worker keeps the unwritten part of a block and fills the abandoned interval with paced silence.
This keeps the media clock continuous even on an audio-only stream. A seek drops that interval with the old queue.
Output open, stop, flush and close stay on the worker, outside the player lock.

### Finish at a media position

The video worker keeps the greatest presentation end of the samples it feeds in the current seek.
Publish that end before draining the decoder. The clock uses it only after the decoder finishes.
An empty ready queue only means that the last picture is on screen.
Keep the clock running through that picture's interval. If audio drains first, start the wall clock at the
end of the written audio, even if the device no longer reports a position.
Do not end an open source, or end while audio still has queued frames or replacement silence.
If the video worker drains after a stall without producing another picture, resume from the frozen position.
Keep the last picture on screen through its remaining interval. Wait for play if the user paused during the stall.
An empty closed audio store finishes the current seek even if it never created a decoder or opened an output.
A pending coded packet still needs a decoder. The demuxer publishes a track description before its samples.
If the store cannot supply one, fail the current generation and release the packet. Do not wait for a later
description or feed the packet to the previous decoder. Preserve the store's default description for producers
that use one description for all configuration IDs.
After both tracks finish, freeze at the media end. A late tick adds no playback time.

A media element publishes its finite duration as its final position. A source without a finite duration
keeps the player's final position. The script and the media view read the same position.
A seek replaces the published position and leaves the ended state.

### Reopen a media source at the current position

Reopening clears end of stream without a public seek or a play request. If neither worker committed to a
stream drain, keep decoding in order. A worker commits a drain under the player lock after checking that its
empty read belongs to the current source closure. A reopen invalidates an empty read even if the source
closes again before the worker returns from the store.

If either worker committed to a drain, use one internal seek at the current position. Restart both workers at
that position so queued audio, video and the clock agree. Keep the shown picture until its replacement. The
workers rebuild decoder history and trim the lead-in as for a seek. The owner does not read the stores for
this transition. A still-playing element keeps its play request; a paused element stays paused. If the element
already published its end, keep its published position and clear its ended flag so a later play starts there.

After a successful append, extend the media duration to the end of the accepted new frames if needed.
Otherwise the element can still report the old end while the player consumes new packets on the open source.
Accumulate the new end during coded frame processing so duration growth does not scan the stores.

Drive reopening through the page's MediaSource bindings with decodable audio. Wait for the first playback end
before appending to the same SourceBuffer. Check that the second sourceopen leaves the position at the first
end and clears the element's ended flag. Check that duration grows before closing the source again. Play from
the retained position and wait for playback to reach the new end. Source state alone cannot show that the
player resumed decoding.

When a video-only clock reaches an exhausted store, stop at the greatest coded presentation end. Do not
count time spent waiting for new data as playback. An open source cannot publish playback end.

### The player is reference counted

- The owner holds one reference. Each thread that `player_create` starts holds one reference.
- `player_destroy` sets `quit`, wakes the threads, cuts the callbacks (see below), drops the owner's reference and
  returns at once.
- Each thread drops its reference when its procedure ends, after it destroyed its decoder.
- The audio worker closes its output. The video worker releases its pictures. The last reference frees the player
  and releases its references to the stores.
- The threads start with `self_cleanup`. The thread library frees the `Thread` when the procedure ends. The player
  keeps no `^thread.Thread`, because that pointer can be freed at any time.
- The threads run with `base.process_context()`. A thread can outlive the caller, so it must not allocate from the
  caller's allocator. The player owns the storage for both picture queues.

If a decoder never returns, its thread and the player stay allocated until the process ends. That is the accepted
cost: a leak of one player is better than a frozen browser.

### The video worker owns pictures until release

Presentation borrows the current picture. When it drops a late picture or replaces the current one, it transfers the
picture to a bounded return batch. It does not allocate or call the picture's release procedure. The batch has room
for the ready queue and the current picture together, including the extra ready slot for the pair around a seek
target. The worker takes the batch under the presentation lock before it produces another picture. It releases the
batch outside the lock. The worker also takes and releases the pictures discarded by a seek or left at close.

End of stream and video errors stop decoding. The video worker still services the return batch until close, even if
the owner or the audio worker drops the last other reference. The worker drops its own reference after releasing the
pictures and decoder. Final player disposal does not release pictures. Before publishing, the worker checks the seek
generation and close flag under the lock. Presentation cannot take a ready picture from an old seek generation.
The old current picture stays visible until it has a replacement.

### A sample description change drains the old decoder

Keep the first coded sample of the new description and its description on the worker. Compare the video parameters
and the codec configuration to the active description. A new configuration identifier alone does not require a
new decoder. Stop feeding the old decoder, send its drain command once and pull until it asks for input. A full ready
queue only suspends pulling. Destroy the old decoder before creating its replacement or submitting the saved sample.
A drain at this boundary does not end the stream.

After a push, pull to completion before feeding again. A refusal keeps the sample for retry even if the decoder
asks for input without a picture, as the AV1 backend can do. At the end of the source, drain to completion and then
publish video end, including when the source has no samples. A missing track description for a sample, a failed
decoder creation or a pull error is terminal for video. On seek, discard the pending sample and description and flush
the decoder without completing its drain. On close, discard both states. Decoder calls and picture releases run
outside the presentation lock.

### The stores are reference counted

A `Track_Store` is shared by its owner (a media element, a `SourceBuffer`, the developer tools' player) and a player.
The owner releases its store right after `player_destroy`, while the player's threads can still read it.

- `store_create` gives one reference to the owner. `store_release` drops a reference; the last one frees the store.
- `player_create` takes one reference to each store it gets (`store_retain`). The player releases them when it is
  freed.
- Every access of the player's threads to a store goes through a `store_*` procedure that takes the store's mutex.
  The threads never read the fields directly. So a store that the owner changes (an append, a removal, a clear)
  while a thread reads it stays consistent, and only the free needs the reference count.
- The arrays of a store take `base.process_allocator()` at `store_create`, because the last release can run on a
  player thread.

Appending a sample transfers its payload to the store. A reader can keep a reference after removal, so the last
blob reference frees the payload through `base.process_allocator()`. Demuxers and synthetic store fixtures must
allocate transferred payloads through that allocator. The poison build reads the backing heap's metadata on
release, so a payload from the raw Formula heap is not interchangeable.

### The callbacks are cut under a lock

The player calls two procedures of its owner from its threads:

- `notify(user)`: something changed, look at the state. In a page, `user` is the `Media_Element`.
- `capture(capture_user, samples, rate)`: the audio for a `MediaElementAudioSourceNode`.

The owner frees what `user` and `capture_user` point to right after `player_destroy`. So after `player_destroy`
returns, no thread may call either procedure.

- `poke` calls `notify` under `notify_mu`, a lock that only guards `notify` and `user`. It cannot use `p.mu`:
  `player_tick` calls `poke` while it holds `p.mu`, and `p.mu` is not recursive. The lock order is `p.mu`, then
  `notify_mu`. Nothing takes `p.mu` while it holds `notify_mu`.
- `player_destroy` sets `notify` to nil under `notify_mu`. A call in progress finishes before that, and no call starts
  after it.
- `capture` is already called under `p.mu` (`audio_push`). `player_destroy` sets `capture` to nil under `p.mu`, in the
  same section that sets `quit`.

Both callbacks are short and do not block: `media_player_notify` does a compare-and-swap and a `host.post` (a mutex
around an append, a semaphore post); `capture_sink` copies the samples into the node's ring under the graph's lock.
So `player_destroy` waits at most for one short call, never for a decoder.

### Live players and players_settle

A process-wide count of live players goes up in `player_create` and down when the last reference frees a player.
`players_settle(bound) -> bool` waits on a condition until the count is 0 or the bound passes.

- `page.process_shutdown` calls it with a bound of 2 s, before the Wasm engine and the other process-wide parts go.
  In the browser this runs after the windows are gone. If the bound passes, it logs one line and the process goes
  on: a hung decoder never holds the browser's exit. The shutdown watchdog (10 s) is longer than the bound.
- The end-to-end harness (`src/e2e`) calls it before `base.mem_report` when all memory is tracked
  (`WREN_TRACK_MEMORY`). Without it, a player that ends a moment after its page is counted as a leak.
- The unit tests of `src/page` do not call it: their trackers count only the context's allocator, and a player and its
  threads allocate only from the process allocator.

## Refused

- **A join with a bound, then a forced end of the thread.** A thread cannot be ended safely: it can hold a lock (the
  heap's, or one inside the decoder), and the process then deadlocks later. `TerminateThread` documents this.
- **A reaper thread that joins the players' threads.** It gives the same result as `self_cleanup` with one more thread,
  one more queue and one more shutdown step.
- **Detached threads with a player that the owner still frees.** The threads read the player and the stores after
  `player_destroy`. Without a reference they read freed memory.

## The test

The audio clock tests advance the clock explicitly. They wait for the real worker's notification before
checking its end state or decoder error. Each wait needs a bound because a missing notification is a regression.
The deadline can only fail a test. It never advances the player.

`src/media/player_lifetime_test.fm` gives a player a decoder whose `pull` blocks until the test releases it. The test
checks that `player_destroy` returns at once while the decoder is still blocked, that `notify` is not called after it,
and that the player and its store are freed when the decoder returns. The decoder's wait has its own bound, so the
test fails instead of hanging if `player_destroy` joins again. The player gets the decoder through
`player_create_with`, a package-private form of `player_create` that takes the procedure that makes the video decoder:
a per-player seam, so the other tests of the package that run at the same time keep the real decoders.

The same seam drives the real player in `src/media/player_video_test.fm`. A fake decoder keeps pictures until drain.
With a one-picture queue, presentation must make room before the worker can complete a description change.
Seek and close interrupt this drain before it reaches the next sample. The tests also gate a picture release at
end of stream and on seek. The owner can still take the presentation lock, and the worker releases every picture.
