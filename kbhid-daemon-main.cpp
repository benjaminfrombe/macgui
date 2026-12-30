#include <atomic>
#include <chrono>
#include <csignal>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <fcntl.h>
#include <iostream>
#include <iterator>
#include <memory>
#include <mutex>
#include <string>
#include <sys/stat.h>
#include <thread>
#include <unistd.h>
#include <pqrs/karabiner/driverkit/virtual_hid_device_driver.hpp>
#include <pqrs/karabiner/driverkit/virtual_hid_device_service.hpp>
#include <pqrs/osx/autorelease_pool.hpp>

using namespace std::chrono_literals;

namespace {
constexpr const char* kFifo = "/var/run/kbhid.fifo";
constexpr const char* kReady = "/var/run/kbhid.ready";
std::atomic<bool> ready_flag(false);
std::atomic<bool> failed_flag(false);

bool char_to_usage(unsigned char c, uint16_t& usage, bool& shift) {
  shift = false;
  if (c >= 'a' && c <= 'z') { usage = static_cast<uint16_t>(0x04 + (c - 'a')); return true; }
  if (c >= 'A' && c <= 'Z') { usage = static_cast<uint16_t>(0x04 + (c - 'A')); shift = true; return true; }
  if (c >= '1' && c <= '9') { usage = static_cast<uint16_t>(0x1e + (c - '1')); return true; }
  if (c == '0') { usage = 0x27; return true; }
  switch (c) {
    case '\n': case '\r': usage = 0x28; return true;
    case 0x7f: case '\b': usage = 0x2a; return true;
    case '\t': usage = 0x2b; return true;
    case ' ': usage = 0x2c; return true;
    case '-': usage = 0x2d; return true;
    case '_': usage = 0x2d; shift = true; return true;
    case '=': usage = 0x2e; return true;
    case '+': usage = 0x2e; shift = true; return true;
    case '[': usage = 0x2f; return true;
    case '{': usage = 0x2f; shift = true; return true;
    case ']': usage = 0x30; return true;
    case '}': usage = 0x30; shift = true; return true;
    case '\\': usage = 0x31; return true;
    case '|': usage = 0x31; shift = true; return true;
    case ';': usage = 0x33; return true;
    case ':': usage = 0x33; shift = true; return true;
    case '\'': usage = 0x34; return true;
    case '"': usage = 0x34; shift = true; return true;
    case '`': usage = 0x35; return true;
    case '~': usage = 0x35; shift = true; return true;
    case ',': usage = 0x36; return true;
    case '<': usage = 0x36; shift = true; return true;
    case '.': usage = 0x37; return true;
    case '>': usage = 0x37; shift = true; return true;
    case '/': usage = 0x38; return true;
    case '?': usage = 0x38; shift = true; return true;
    case '!': usage = 0x1e; shift = true; return true;
    case '@': usage = 0x1f; shift = true; return true;
    case '#': usage = 0x20; shift = true; return true;
    case '$': usage = 0x21; shift = true; return true;
    case '%': usage = 0x22; shift = true; return true;
    case '^': usage = 0x23; shift = true; return true;
    case '&': usage = 0x24; shift = true; return true;
    case '*': usage = 0x25; shift = true; return true;
    case '(': usage = 0x26; shift = true; return true;
    case ')': usage = 0x27; shift = true; return true;
  }
  return false;
}

void type_input(pqrs::karabiner::driverkit::virtual_hid_device_service::client& client,
                std::mutex& client_mutex,
                const std::string& input) {
  for (unsigned char c : input) {
    uint16_t usage = 0;
    bool shift = false;
    if (!char_to_usage(c, usage, shift)) continue;
    {
      pqrs::karabiner::driverkit::virtual_hid_device_driver::hid_report::keyboard_input report;
      if (shift) {
        report.modifiers.insert(pqrs::karabiner::driverkit::virtual_hid_device_driver::hid_report::modifier::left_shift);
      }
      report.keys.insert(usage);
      std::lock_guard<std::mutex> lock(client_mutex);
      client.async_post_report(report);
    }
    std::this_thread::sleep_for(10ms);
    {
      pqrs::karabiner::driverkit::virtual_hid_device_driver::hid_report::keyboard_input report;
      std::lock_guard<std::mutex> lock(client_mutex);
      client.async_post_report(report);
    }
    std::this_thread::sleep_for(10ms);
  }
}
} // namespace

int main(int argc, char** argv) {
  if (argc < 2 || (std::string(argv[1]) != "type" && std::string(argv[1]) != "serve")) {
    std::cerr << "usage: kbhid-daemon type|serve" << std::endl;
    return 2;
  }
  const bool serve = (std::string(argv[1]) == "serve");
  std::string input;
  if (!serve) {
    input.assign(std::istreambuf_iterator<char>(std::cin), std::istreambuf_iterator<char>());
  }

  pqrs::dispatcher::extra::initialize_shared_dispatcher(
      pqrs::osx::autorelease_pool::execute_with_autorelease_pool);

  std::mutex client_mutex;
  auto client = std::make_unique<pqrs::karabiner::driverkit::virtual_hid_device_service::client>();

  client->connect_failed.connect([](auto&&) { failed_flag = true; });
  client->error_occurred.connect([](auto&&) { failed_flag = true; });
  client->connected.connect([&client] {
    pqrs::karabiner::driverkit::virtual_hid_device_service::virtual_hid_keyboard_parameters parameters;
    parameters.set_country_code(pqrs::hid::country_code::us);
    client->async_virtual_hid_keyboard_initialize(parameters);
  });
  client->virtual_hid_keyboard_ready.connect([](auto&& ready) {
    if (ready) {
      ready_flag = true;
    }
  });
  client->async_start();

  for (int i = 0; i < 600 && !ready_flag && !failed_flag; ++i) {
    std::this_thread::sleep_for(10ms);
  }
  if (!ready_flag) {
    std::cerr << "virtual keyboard not ready" << std::endl;
    return 1;
  }

  if (!serve) {
    std::this_thread::sleep_for(10ms);
    type_input(*client, client_mutex, input);
    std::this_thread::sleep_for(120ms);
  } else {
    ::unlink(kReady);
    ::unlink(kFifo);
    if (::mkfifo(kFifo, 0600) != 0) {
      std::cerr << "mkfifo failed" << std::endl;
      return 1;
    }
    ::chmod(kFifo, 0600);
    ::chown(kFifo, 0, 0);
    {
      FILE* f = std::fopen(kReady, "w");
      if (f) {
        std::fputs("ready\n", f);
        std::fclose(f);
      }
    }
    ::chmod(kReady, 0600);
    ::chown(kReady, 0, 0);
    for (;;) {
      if (failed_flag) break;
      int fd = ::open(kFifo, O_RDONLY);
      if (fd < 0) break;
      char buf[256];
      ssize_t n;
      while ((n = ::read(fd, buf, sizeof(buf))) > 0) {
        if (failed_flag) break;
        std::string chunk(buf, static_cast<size_t>(n));
        type_input(*client, client_mutex, chunk);
      }
      ::close(fd);
    }
    ::unlink(kReady);
  }

  {
    std::lock_guard<std::mutex> lock(client_mutex);
    client = nullptr;
  }
  pqrs::dispatcher::extra::terminate_shared_dispatcher();
  return 0;
}
