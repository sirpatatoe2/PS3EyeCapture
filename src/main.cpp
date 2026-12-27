#include <Windows.h>
#include <conio.h>

#include <atomic>
#include <chrono>
#include <cstdint>
#include <iostream>
#include <memory>
#include <string>
#include <thread>
#include <vector>

#include "ps3eye.hpp"

struct CameraWorker {
    std::shared_ptr<ps3eye::camera> camera;
    std::atomic<bool> running{ false };
    std::atomic<unsigned long long> frames{ 0 };
    std::atomic<bool> failed{ false };
    std::thread thread;
    std::string label;
};

static void CaptureLoop(CameraWorker* worker) {
    const size_t frameBytes =
        static_cast<size_t>(worker->camera->width()) *
        static_cast<size_t>(worker->camera->height()) *
        static_cast<size_t>(worker->camera->bytes_per_pixel());

    std::vector<uint8_t> frame(frameBytes);

    while (worker->running.load()) {
        if (!worker->camera->get_frame(frame.data())) {
            worker->failed.store(true);
            worker->running.store(false);
            break;
        }
        worker->frames.fetch_add(1);
    }
}

int main() {
    std::cout << "PS3EyeCapture - dual camera diagnostic\n";
    std::cout << "Target: 640x480 @ 60 FPS, BGR\n\n";

    ps3eye::camera::set_debug(true);
    auto devices = ps3eye::list_devices();

    std::cout << "Detected PS3 Eye cameras: " << devices.size() << "\n";
    if (devices.size() < 2) {
        std::cerr << "Two cameras are required for this test.\n";
        return 1;
    }

    std::vector<std::unique_ptr<CameraWorker>> workers;
    workers.reserve(2);

    for (size_t i = 0; i < 2; ++i) {
        auto worker = std::make_unique<CameraWorker>();
        worker->camera = devices[i];
        worker->label = "Camera " + std::to_string(i + 1);

        char port[256] = {};
        worker->camera->usb_port(port, sizeof(port));
        std::cout << worker->label << " USB path: " << port << "\n";

        if (!worker->camera->init(ps3eye::res_VGA, 60, ps3eye::fmt_BGR)) {
            std::cerr << worker->label << " initialization failed: "
                      << worker->camera->error_string() << "\n";
            for (auto& started : workers) {
                started->running.store(false);
                started->camera->stop();
                if (started->thread.joinable()) started->thread.join();
            }
            return 2;
        }

        if (!worker->camera->start()) {
            std::cerr << worker->label << " start failed: "
                      << worker->camera->error_string() << "\n";
            worker->camera->stop();
            for (auto& started : workers) {
                started->running.store(false);
                started->camera->stop();
                if (started->thread.joinable()) started->thread.join();
            }
            return 3;
        }

        worker->running.store(true);
        worker->thread = std::thread(CaptureLoop, worker.get());
        workers.push_back(std::move(worker));
    }

    std::cout << "\nCapturing both cameras. Press any key to stop.\n";
    auto previous = std::chrono::steady_clock::now();

    while (!_kbhit()) {
        std::this_thread::sleep_for(std::chrono::milliseconds(100));
        const auto now = std::chrono::steady_clock::now();
        if (now - previous >= std::chrono::seconds(1)) {
            for (const auto& worker : workers) {
                const auto count = worker->frames.exchange(0);
                std::cout << worker->label << ": " << count << " FPS";
                if (worker->failed.load()) std::cout << " (capture stopped)";
                std::cout << "\n";
            }
            previous = now;
        }
        if (workers[0]->failed.load() || workers[1]->failed.load()) break;
    }

    if (_kbhit()) _getch();

    // Stop the camera streams before joining, so a thread blocked in get_frame
    // has a chance to be released by the upstream camera implementation.
    for (auto& worker : workers) {
        worker->running.store(false);
        worker->camera->stop();
    }
    for (auto& worker : workers) {
        if (worker->thread.joinable()) worker->thread.join();
    }

    std::cout << "Stopped.\n";
    return 0;
}
