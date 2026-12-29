"""Make async display capture and encoding stop cooperatively."""
from pathlib import Path


def replace(text, old, new):
    if text.count(old) != 1:
        raise RuntimeError(f"Unexpected source for {old[:100]!r}")
    return text.replace(old, new)


video_path = Path("multi/src/video.cpp")
video = video_path.read_text(encoding="utf-8")
start = video.index("  void captureThread(\n")
end = video.index("  int encode_avcodec(", start)
worker = video[start:end]
worker = replace(worker, "  void captureThread(\n", "  void captureThread(\n    std::stop_token stop,\n")
worker = replace(worker, "    std::vector<capture_ctx_t> capture_ctxs;", """    const auto running = [&] {
      return !stop.stop_requested() && capture_ctx_queue->running();
    };
    std::vector<capture_ctx_t> capture_ctxs;""")
worker = replace(worker, "    if (!initial_capture_ctx) {", "    if (!initial_capture_ctx || stop.stop_requested()) {")
worker = worker.replace("while (capture_ctx_queue->running())", "while (running())")
worker = worker.replace("if (!capture_ctx_queue->running())", "if (!running())")
worker = worker.replace("while (capture_ctx_queue->running() &&", "while (running() &&")
worker = worker.replace("if(!capture_ctx_queue->running()||capture_ctxs.empty())return;", "if (!running() || capture_ctxs.empty()) return;")
worker = replace(worker, "      auto status = disp->capture(push_captured_image_callback, pull_free_image_callback, &display_cursor);", """      auto status = disp->capture(push_captured_image_callback, pull_free_image_callback, &display_cursor);
      if (stop.stop_requested() && group_name == "SDS") {
        BOOST_LOG(info) << "SDS video P" << session_id << " display capture returned";
      }
      if (!running()) return;""")
worker = replace(worker, """        while (capture_ctx_queue->peek()) {
          capture_ctxs.emplace_back(std::move(*capture_ctx_queue->pop()));
        }""", """        while (capture_ctx_queue->peek()) {
          auto next = capture_ctx_queue->pop();
          if (!next) return false;
          capture_ctxs.emplace_back(std::move(*next));
        }""")
video = video[:start] + worker + video[end:]

start = video.index("  void encode_run(\n")
end = video.index("  input::touch_port_t make_port(", start)
encoder = video[start:end]
encoder = replace(encoder, """    while (true) {
      bool requested_idr_frame = false;""", """    while (!shutdown_event->peek()) {
      bool requested_idr_frame = false;""")
encoder = replace(encoder, "        if (auto img = images->pop(max_frametime)) {", """        if (auto img = images->pop(max_frametime)) {
          if (shutdown_event->peek()) break;""")
video = video[:start] + encoder + video[end:]
video = replace(video, """    capture_thread_ctx.capture_ctx_queue->stop();

    capture_thread_ctx.capture_thread.join();""", """    const bool sds_capture = capture_thread_ctx.group_name == "SDS";
    const auto seat = capture_thread_ctx.session_id;
    if (sds_capture) BOOST_LOG(info) << "SDS video P" << seat << " stopping display capture";
    capture_thread_ctx.capture_thread.request_stop();
    capture_thread_ctx.capture_ctx_queue->stop();
    if (capture_thread_ctx.capture_thread.joinable()) capture_thread_ctx.capture_thread.join();
    if (sds_capture) BOOST_LOG(info) << "SDS video P" << seat << " display capture joined";""")
video_path.write_text(video, encoding="utf-8")

display_path = Path("multi/src/platform/windows/display_base.cpp")
display = display_path.read_text(encoding="utf-8")
display = replace(display, """        case platf::capture_e::error:
        case platf::capture_e::interrupted:
          return status;
        case platf::capture_e::timeout:
          if (!push_captured_image_cb(std::move(img_out), false)) {
            return capture_e::ok;
          }
          break;
        case platf::capture_e::ok:
          if (!push_captured_image_cb(std::move(img_out), true)) {
            return capture_e::ok;
          }
          break;""", """        case platf::capture_e::error:
          return status;
        case platf::capture_e::interrupted:
          img_out.reset();
          release_snapshot();
          return status;
        case platf::capture_e::timeout:
        case platf::capture_e::ok:
          if (!push_captured_image_cb(std::move(img_out), status == platf::capture_e::ok)) {
            img_out.reset();
            const auto released = release_snapshot();
            return released == platf::capture_e::ok ? capture_e::interrupted : released;
          }
          break;""")
display_path.write_text(display, encoding="utf-8")

header_path = Path("multi/src/video.h")
header = header_path.read_text(encoding="utf-8")
header = replace(header, "#include <chrono>", "#include <chrono>\n#include <stop_token>")
header = replace(header, """    int session_id = 0
  );""", """    int session_id = 0,
    std::stop_token stop = {}
  );""")
header_path.write_text(header, encoding="utf-8")

video = video_path.read_text(encoding="utf-8")
for function, signature in (("capture_async", "int session_id = 0"), ("capture", "int session_id")):
    start = video.index(f"  void {function}(\n")
    end = video.index("  ) {", start)
    video = video[:start] + video[start:end].replace(signature, "int session_id,\n    std::stop_token stop") + video[end:]
# The defaults were internal and all three parameters travel together.
start = video.index("  void capture_async(\n")
end = video.index("  ) {", start)
video = video[:start] + video[start:end].replace(" = {}", "") + video[end:]
video = replace(video, "    BOOST_LOG(info) << \"SDS: capture queue ready for player \" << session_id;", """    std::stop_callback wake_capture(stop, [&, capture_stop = ref->capture_thread.get_stop_source()]() mutable {
      if (group_name == "SDS") capture_stop.request_stop();
      images->stop();
    });
    if (stop.stop_requested()) return;
    BOOST_LOG(info) << "SDS: capture queue ready for player " << session_id;""")
video = replace(video, "    config = resolve_dynamic_range(*chosen_encoder, config);", """    if (stop.stop_requested()) return;
    config = resolve_dynamic_range(*chosen_encoder, config);""")
video = replace(video, "capture_async(std::move(mail), config, channel_data, group_name, session_key, session_id);",
                "capture_async(std::move(mail), config, channel_data, group_name, session_key, session_id, stop);")
video_path.write_text(video, encoding="utf-8")

stream_path = Path("multi/src/stream.cpp")
stream = stream_path.read_text(encoding="utf-8")
stream = replace(stream, "    safe::signal_t controlEnd;", "    std::stop_source video_stop;\n    safe::signal_t controlEnd;")
stream = replace(stream, "      session->shutdown_event->raise(true);\n      session->controlEnd.raise(true);",
                 "      session->shutdown_event->raise(true);\n      session->video_stop.request_stop();\n      session->controlEnd.raise(true);")
stream = replace(stream, "      session.shutdown_event->raise(true);",
                 "      session.shutdown_event->raise(true);\n      session.video_stop.request_stop();")
stream = replace(stream, "    video::capture(session->mail, session->config.monitor, session, session->group, session->session_key, session->session_id);",
                 """    video::capture(session->mail, session->config.monitor, session, session->group,
                   session->session_key, session->session_id, session->video_stop.get_token());""")
stream_path.write_text(stream, encoding="utf-8")
