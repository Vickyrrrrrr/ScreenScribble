#pragma once

#include <algorithm>
#include <cmath>
#include <memory>
#include <unordered_set>
#include <vector>

struct Point { double x, y; };
struct Rect {
    double left = 0, top = 0, right = 0, bottom = 0;
    bool empty() const { return left >= right || top >= bottom; }
    bool overlaps(Rect other) const {
        return left <= other.right && right >= other.left && top <= other.bottom && bottom >= other.top;
    }
    Rect padded(double n) const { return {left - n, top - n, right + n, bottom + n}; }
    void include(Rect other) {
        if (empty()) { *this = other; return; }
        left = std::min(left, other.left);
        top = std::min(top, other.top);
        right = std::max(right, other.right);
        bottom = std::max(bottom, other.bottom);
    }
};

inline Rect enclosing(Point a, Point b) {
    return {std::min(a.x, b.x), std::min(a.y, b.y), std::max(a.x, b.x), std::max(a.y, b.y)};
}

struct Color { double red, green, blue, alpha = 1; };
struct Stroke {
    std::vector<Point> points;
    Rect bounds;
    Color color;
    double width;
    bool transient;

    void append(Point point) {
        if (points.empty()) {
            bounds = {point.x, point.y, point.x, point.y};
        } else {
            bounds = {
                std::min(bounds.left, point.x), std::min(bounds.top, point.y),
                std::max(bounds.right, point.x), std::max(bounds.bottom, point.y)
            };
        }
        points.push_back(point);
    }
};

inline double squaredDistance(Point p, Point a, Point b) {
    const double dx = b.x - a.x, dy = b.y - a.y;
    const double length = dx * dx + dy * dy;
    const double t = length ? std::clamp(((p.x - a.x) * dx + (p.y - a.y) * dy) / length, 0.0, 1.0) : 0;
    const double x = p.x - a.x - t * dx, y = p.y - a.y - t * dy;
    return x * x + y * y;
}

inline bool crosses(Point a, Point b, Point c, Point d) {
    auto orientation = [](Point from, Point to, Point p) {
        return (to.x - from.x) * (p.y - from.y) - (to.y - from.y) * (p.x - from.x);
    };
    auto opposite = [](double x, double y) { return (x < 0 && y > 0) || (x > 0 && y < 0); };
    return opposite(orientation(a, b, c), orientation(a, b, d)) &&
           opposite(orientation(c, d, a), orientation(c, d, b));
}

inline bool hits(const Stroke& stroke, Point start, Point end, double radius = 14) {
    const double expanded = radius + stroke.width / 2;
    const Rect query = enclosing(start, end).padded(expanded);
    if (stroke.points.empty() || !stroke.bounds.overlaps(query)) return false;
    const double threshold = expanded * expanded;
    if (stroke.points.size() == 1) return squaredDistance(stroke.points.front(), start, end) <= threshold;
    for (std::size_t i = 1; i < stroke.points.size(); ++i) {
        const Point a = stroke.points[i - 1], b = stroke.points[i];
        if (!enclosing(a, b).overlaps(query)) continue;
        if (crosses(start, end, a, b) || squaredDistance(a, start, end) <= threshold ||
            squaredDistance(b, start, end) <= threshold || squaredDistance(start, a, b) <= threshold ||
            squaredDistance(end, a, b) <= threshold) return true;
    }
    return false;
}

class History {
public:
    using Ink = std::shared_ptr<const Stroke>;
    const std::vector<Ink>& strokes() const { return strokes_; }
    bool canUndo() const { return !past_.empty(); }
    bool canRedo() const { return !future_.empty(); }

    void add(Ink stroke) {
        finishErase();
        strokes_.push_back(stroke);
        record({Kind::Add, std::move(stroke), {}, {}});
    }

    template<typename Predicate>
    bool erase(Predicate matches) {
        const auto start = erased_.size();
        std::size_t write = 0;
        for (std::size_t read = 0; read < strokes_.size(); ++read) {
            if (matches(*strokes_[read])) {
                erased_.push_back({write, std::move(strokes_[read])});
            } else {
                if (write != read) strokes_[write] = std::move(strokes_[read]);
                ++write;
            }
        }
        strokes_.resize(write);
        return erased_.size() != start;
    }

    void finishErase() {
        if (erased_.empty()) return;
        record({Kind::Erase, {}, std::move(erased_), {}});
        erased_.clear();
    }

    void clear() {
        finishErase();
        if (strokes_.empty()) return;
        record({Kind::Clear, {}, {}, std::move(strokes_)});
        strokes_.clear();
    }

    void undo() {
        finishErase();
        if (!canUndo()) return;
        Edit edit = take(past_);
        switch (edit.kind) {
            case Kind::Add: strokes_.pop_back(); break;
            case Kind::Clear: strokes_ = edit.cleared; break;
            case Kind::Erase:
                for (auto it = edit.erased.rbegin(); it != edit.erased.rend(); ++it) {
                    strokes_.insert(strokes_.begin() + it->index, it->stroke);
                }
                break;
        }
        future_.push_back(std::move(edit));
    }

    void redo() {
        finishErase();
        if (!canRedo()) return;
        Edit edit = take(future_);
        switch (edit.kind) {
            case Kind::Add: strokes_.push_back(edit.stroke); break;
            case Kind::Clear: strokes_.clear(); break;
            case Kind::Erase: {
                std::unordered_set<const Stroke*> removed;
                for (const auto& item : edit.erased) removed.insert(item.stroke.get());
                std::erase_if(strokes_, [&](const Ink& stroke) { return removed.contains(stroke.get()); });
                break;
            }
        }
        past_.push_back(std::move(edit));
    }

private:
    enum class Kind { Add, Erase, Clear };
    struct Removal { std::size_t index; Ink stroke; };
    struct Edit { Kind kind; Ink stroke; std::vector<Removal> erased; std::vector<Ink> cleared; };
    std::vector<Ink> strokes_;
    std::vector<Removal> erased_;
    std::vector<Edit> past_, future_;

    void record(Edit edit) {
        past_.push_back(std::move(edit));
        future_.clear();
    }

    static Edit take(std::vector<Edit>& stack) {
        Edit edit = std::move(stack.back());
        stack.pop_back();
        return edit;
    }
};
