"""Keep a completed capture loop from blocking session teardown in a driver release."""
from pathlib import Path


def replace(text, before, after):
    if text.count(before) != 1:
        raise RuntimeError(f"Unexpected host source: {before[:120]!r}")
    return text.replace(before, after)


path = Path("multi/src/video.cpp")
source = path.read_text(encoding="utf-8")
source = replace(source, "  struct capture_thread_async_ctx_t {", """  struct capture_retirement_t {
    std::atomic_bool only_releasing_resources {false};
    std::atomic_bool exited {false};
  };

  // A seat cannot open a second D3D capture while its previous worker still
  // owns driver resources, even if the first session has finished stopping.
  std::array<std::atomic_bool, 2> sds_capture_live {};

  struct capture_thread_async_ctx_t {
    std::shared_ptr<capture_retirement_t> retirement;""")
worker_start = source.index("  void captureThread(\n")
worker_end = source.index("  int encode_avcodec(", worker_start)
worker = source[worker_start:worker_end]
worker = replace(worker, "    int session_id\n  )", "    int session_id,\n    const std::shared_ptr<capture_retirement_t> &retirement\n  )")
worker = replace(worker, """      if (stop.stop_requested() && group_name == "SDS") {
        BOOST_LOG(info) << "SDS video P" << session_id << " display capture returned";
      }
      if (!running()) return;""", """      if (!running()) {
        if (retirement) {
          // After this publication, local destructors own everything they
          // access. The weak display and reinit signal are no longer used.
          // Neither this worker nor its local guards can publish more frames.
          retirement->only_releasing_resources.store(true, std::memory_order_release);
          BOOST_LOG(info) << "SDS video P" << session_id << " display capture returned; releasing resources";
        }
        return;
      }""")
source = source[:worker_start] + worker + source[worker_end:]

begin = source.index("    capture_thread_ctx.capture_thread = std::jthread {", source.index("  int start_capture_async(capture_thread_async_ctx_t &capture_thread_ctx) {"))
end = source.index("\n\n    return 0;", begin)
source = source[:begin] + """    const auto seat = capture_thread_ctx.session_id;
    const bool sds = capture_thread_ctx.group_name == "SDS" && seat >= 1 && seat <= 2;
    auto retirement = sds ? std::make_shared<capture_retirement_t>() : nullptr;
    if (sds && sds_capture_live[seat - 1].exchange(true)) {
      BOOST_LOG(error) << "SDS video P" << seat << " previous capture is still releasing; restart SDS if it persists";
      return -1;
    }
    capture_thread_ctx.retirement = retirement;
    bool started = false;
    auto undo_start = util::fail_guard([&] {
      if (sds && !started) sds_capture_live[seat - 1].store(false);
    });
    capture_thread_ctx.capture_thread = std::jthread {
      [queue = capture_thread_ctx.capture_ctx_queue, display = &capture_thread_ctx.display_wp,
       reinit = &capture_thread_ctx.reinit_event, encoder = capture_thread_ctx.encoder_p,
       group = capture_thread_ctx.group_name, key = capture_thread_ctx.session_key,
       seat, retirement](std::stop_token stop) {
        captureThread(stop, queue, *display, *reinit, *encoder, group, key, seat, retirement);
        if (retirement) {
          sds_capture_live[seat - 1].store(false);
          retirement->exited.store(true, std::memory_order_release);
        }
      }
    };
    started = true;""" + source[end:]
source = replace(source, """    if (capture_thread_ctx.capture_thread.joinable()) capture_thread_ctx.capture_thread.join();""", """    if (capture_thread_ctx.capture_thread.joinable()) {
      const auto ticket = capture_thread_ctx.retirement;
      if (ticket) {
        const auto until = std::chrono::steady_clock::now() + 1200ms;
        while (!ticket->exited.load(std::memory_order_acquire) &&
               std::chrono::steady_clock::now() < until) {
          std::this_thread::sleep_for(15ms);
        }
        if (!ticket->exited.load(std::memory_order_acquire) &&
            ticket->only_releasing_resources.load(std::memory_order_acquire)) {
          capture_thread_ctx.capture_thread.detach();
          BOOST_LOG(warning) << "SDS video P" << seat << " driver cleanup still active; session teardown can continue";
          return;
        }
      }
      capture_thread_ctx.capture_thread.join();
    }""")
source = replace(source, """    auto ref = group_ref ? std::move(group_ref) : capture_thread_async.ref();""", """    auto ref = group_name == "SDS" || group_ref
        ? std::move(group_ref) : capture_thread_async.ref();""")
path.write_text(source, encoding="utf-8")

routes = Path("multi/src/sds_routes.h")
source = routes.read_text(encoding="utf-8")
source = replace(source, "  // TeknoParrot puts", r"""  for (int p : {1, 2}) {
    const auto expected = L"emulators\\SDS-GBA-P" + std::to_wstring(p) +
        L"\\SDS-Loopback\\visualboyadvance-m.exe";
    if (!_wcsicmp(relative.c_str(), expected.c_str())) return p;
  }
  // TeknoParrot puts""")
routes.write_text(source, encoding="utf-8")
