#pragma once
#include <chrono>

class CycleTimer {
public:
    static double currentSeconds() {
        using namespace std::chrono;
        return duration<double>(steady_clock::now().time_since_epoch()).count();
    }
};