// The original room sources use Eglantine's application-wide logging backend.
// This standalone host leaves that backend out; its own startup/exit goes to stderr.
#pragma once
#include <fmt/format.h>
#define LOG_INFO(...) ((void)0)
#define LOG_ERROR(...) ((void)0)
