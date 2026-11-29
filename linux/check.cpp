#include "ink.hpp"

#include <array>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <string_view>

void require(bool condition) {
    if (!condition) { std::fputs("Annotation geometry or history check failed.\n", stderr); std::exit(1); }
}

bool sampled(const Stroke& stroke, Point a, Point b) {
    const double r = 14 + stroke.width / 2;
    const double threshold = r * r;
    if (!stroke.bounds.overlaps(enclosing(a, b).padded(r))) return false;
    const int steps = std::max(1, int(std::ceil(std::hypot(b.x - a.x, b.y - a.y) / 7)));
    for (int i = 0; i <= steps; ++i) {
        const double t = double(i) / steps;
        const Point p{a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t};
        if (!stroke.bounds.overlaps(enclosing(p, p).padded(r))) continue;
        for (std::size_t j = 1; j < stroke.points.size(); ++j) {
            if (squaredDistance(p, stroke.points[j - 1], stroke.points[j]) <= threshold) return true;
        }
    }
    return false;
}

void benchmark() {
    Stroke stroke{{}, {}, {1, 0, 0}, 3, false};
    stroke.append({0, 0});
    for (int i = 0; i < 255; ++i) stroke.append({double(i * 4), 170});
    using Query = bool (*)(const Stroke&, Point, Point);
    const Query exact = [](const Stroke& stroke, Point a, Point b) { return hits(stroke, a, b); };
    auto time = [&](Query query, double y, double span, int count) {
        const auto start = std::chrono::steady_clock::now();
        int matches = 0;
        for (int i = 0; i < count; ++i) {
            const double x = 50 + (i % 31) / 4.0;
            matches += query(stroke, {x, y}, {x + span, y});
        }
        const auto elapsed = std::chrono::steady_clock::now() - start;
        require(matches == (y == 170 ? count : 0));
        return std::chrono::duration<double, std::nano>(elapsed).count() / count;
    };
    struct Sample { const char* name; double y, span; int count; };
    for (const auto& run : std::array{Sample{"short hit", 170, 8, 100000},
                                    Sample{"short miss", 100, 8, 100000},
                                    Sample{"long miss", 100, 870, 10000}}) {
        std::array<double, 5> baseline{}, measured{};
        for (std::size_t i = 0; i < baseline.size(); ++i) {
            baseline[i] = time(sampled, run.y, run.span, run.count);
            measured[i] = time(exact, run.y, run.span, run.count);
        }
        std::sort(baseline.begin(), baseline.end());
        std::sort(measured.begin(), measured.end());
        std::printf("%s: %.1f -> %.1f ns/query (%.2fx)\n",
                    run.name, baseline[2], measured[2], baseline[2] / measured[2]);
    }
}

int main(int argc, char** argv) {
    if (argc == 2 && std::string_view(argv[1]) == "--benchmark") {
        benchmark();
        return 0;
    }
    auto make = [](double x, double y) {
        auto stroke = std::make_shared<Stroke>(Stroke{{}, {}, {1, 0, 0}, 2, false});
        stroke->append({x, y});
        return stroke;
    };
    auto a = make(1.75, 10), b = make(4, 20), c = make(6, 30);
    require(hits(*a, {0, 0}, {14, 0}, 9));
    require(!hits(*a, {0, 0}, {14, 0}, 8.9));
    b->append({4, 50});
    require(hits(*b, {0, 35}, {20, 35}));
    require(!hits(*b, {60, 35}, {100, 35}));
    History history;
    for (const auto& stroke : {a, b, c}) history.add(stroke);
    require(history.erase([&](const Stroke& stroke) { return &stroke == a.get(); }));
    require(history.erase([&](const Stroke& stroke) { return &stroke == b.get(); }));
    history.undo();
    require(history.strokes() == std::vector<History::Ink>{a, b, c});
    history.redo();
    require(history.strokes() == std::vector<History::Ink>{c});
    history.clear();
    require(history.strokes().empty());
    history.undo();
    require(history.strokes() == std::vector<History::Ink>{c});
    history.add(a);
    require(!history.canRedo());
    std::puts("Passed Linux eraser tangency, stacking, clear, and history checks.");
}
