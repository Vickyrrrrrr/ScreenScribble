#include "ink.hpp"

#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/extensions/Xrender.h>
#include <X11/extensions/shape.h>
#include <X11/keysym.h>
#include <cairo/cairo-xlib.h>
#include <poll.h>

#include <array>
#include <cerrno>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <stdexcept>
#include <string>
#include <string_view>

using Clock = std::chrono::steady_clock;
using namespace std::chrono_literals;

enum class Tool { Pen, Sharpie, Eraser, Focus };
enum class Board { Screen, White, Black };
enum class Action { Pen, Sharpie, Eraser, Focus, Ink, Board, Undo, Redo, Clear, Pass, Close };

struct Button { Action action; const char* label; double width; };
constexpr std::array buttons{
    Button{Action::Pen, "Pen", 52}, Button{Action::Sharpie, "Sharpie", 76}, Button{Action::Eraser, "Eraser", 67},
    Button{Action::Focus, "Focus", 61}, Button{Action::Ink, "Ink", 48}, Button{Action::Board, "Board", 65},
    Button{Action::Undo, "Undo", 58}, Button{Action::Redo, "Redo", 58}, Button{Action::Clear, "Clear", 59},
    Button{Action::Pass, "Click through", 113}, Button{Action::Close, "Close", 59}
};
constexpr std::array<Color, 7> palette{{
    {.98, .22, .31}, {1, .67, .12}, {.16, .56, 1}, {.18, .79, .47},
    {.68, .37, 1}, {.98, .98, 1}, {.08, .09, .12}
}};
constexpr std::array<double, 3> widths{3, 5.5, 9.5};
constexpr double rowWidth = 730, rowHeight = 46, optionWidth = 423;

void color(cairo_t* ctx, Color value) {
    cairo_set_source_rgba(ctx, value.red, value.green, value.blue, value.alpha);
}

void rounded(cairo_t* ctx, double x, double y, double w, double h, double radius) {
    constexpr double pi = 3.14159265358979323846;
    cairo_new_sub_path(ctx);
    cairo_arc(ctx, x + w - radius, y + radius, radius, -pi / 2, 0);
    cairo_arc(ctx, x + w - radius, y + h - radius, radius, 0, pi / 2);
    cairo_arc(ctx, x + radius, y + h - radius, radius, pi / 2, pi);
    cairo_arc(ctx, x + radius, y + radius, radius, pi, pi * 1.5);
    cairo_close_path(ctx);
}

void label(cairo_t* ctx, const char* text, double x, double y, double w, Color tone) {
    cairo_text_extents_t extents;
    cairo_text_extents(ctx, text, &extents);
    color(ctx, tone);
    cairo_move_to(ctx, x + (w - extents.width) / 2 - extents.x_bearing, y);
    cairo_show_text(ctx, text);
}

void paintSegment(cairo_t* ctx, Point a, Point b, double width) {
    if (a.x == b.x && a.y == b.y) {
        cairo_arc(ctx, a.x, a.y, width / 2, 0, 6.283185307179586);
        cairo_fill(ctx);
    } else {
        cairo_move_to(ctx, a.x, a.y);
        cairo_line_to(ctx, b.x, b.y);
        cairo_stroke(ctx);
    }
}

void paintStroke(cairo_t* ctx, const Stroke& stroke, double opacity = 1) {
    if (stroke.points.empty()) return;
    Color tone = stroke.color;
    tone.alpha *= opacity;
    color(ctx, tone);
    cairo_set_line_width(ctx, stroke.width);
    cairo_set_line_join(ctx, CAIRO_LINE_JOIN_ROUND);
    cairo_set_line_cap(ctx, CAIRO_LINE_CAP_ROUND);
    const auto first = stroke.points.front();
    if (stroke.points.size() == 1) {
        paintSegment(ctx, first, first, stroke.width);
        return;
    }
    cairo_move_to(ctx, first.x, first.y);
    for (auto p : stroke.points) cairo_line_to(ctx, p.x, p.y);
    cairo_stroke(ctx);
}

class App {
public:
    explicit App(bool boardOnly) : boardOnly_(boardOnly) {}
    ~App() {
        if (inkContext_) cairo_destroy(inkContext_);
        if (ink_) cairo_surface_destroy(ink_);
        if (canvas_) cairo_surface_destroy(canvas_);
        if (display_) XCloseDisplay(display_);
    }

    void initialize() {
        display_ = XOpenDisplay(nullptr);
        if (!display_) throw std::runtime_error("Open ScreenScribble from an X11 graphical session.");
        XSetErrorHandler([](Display* display, XErrorEvent* event) {
            if (event->error_code != BadWindow) {
                char message[128]{};
                XGetErrorText(display, event->error_code, message, sizeof(message));
                std::fprintf(stderr, "ScreenScribble X11: %s\n", message);
            }
            return 0;
        });
        screen_ = DefaultScreen(display_);
        root_ = RootWindow(display_, screen_);
        visual_ = DefaultVisual(display_, screen_);
        depth_ = DefaultDepth(display_, screen_);
        width_ = DisplayWidth(display_, screen_);
        height_ = DisplayHeight(display_, screen_);
        int event, error;
        if (!XShapeQueryExtension(display_, &event, &error)) {
            throw std::runtime_error("The X server needs the Shape extension for click-through.");
        }
        if (boardOnly_) {
            board_ = Board::White;
            width_ = std::min(width_, 1000);
            height_ = std::min(height_, 640);
        } else {
            const std::string selection = "_NET_WM_CM_S" + std::to_string(screen_);
            if (XGetSelectionOwner(display_, XInternAtom(display_, selection.c_str(), False)) == None) {
                throw std::runtime_error("No X11 compositor is running. Enable desktop compositing, or use --board.");
            }
            XVisualInfo info{};
            info.screen = screen_;
            info.depth = 32;
            int count = 0;
            XVisualInfo* choices = XGetVisualInfo(display_, VisualScreenMask | VisualDepthMask, &info, &count);
            bool found = false;
            for (int i = 0; i < count; ++i) {
                auto* format = XRenderFindVisualFormat(display_, choices[i].visual);
                if (format && format->type == PictTypeDirect && format->direct.alphaMask) {
                    visual_ = choices[i].visual;
                    depth_ = choices[i].depth;
                    found = true;
                    break;
                }
            }
            if (choices) XFree(choices);
            if (!found) throw std::runtime_error("The X server has no 32-bit alpha visual. Use --board.");
        }

        XSetWindowAttributes attrs{};
        attrs.colormap = XCreateColormap(display_, root_, visual_, AllocNone);
        attrs.background_pixel = 0;
        attrs.border_pixel = 0;
        attrs.override_redirect = !boardOnly_;
        attrs.event_mask = ExposureMask | ButtonPressMask | ButtonReleaseMask | PointerMotionMask | KeyPressMask;
        if (boardOnly_) attrs.event_mask |= StructureNotifyMask;
        window_ = XCreateWindow(display_, root_, 0, 0, width_, height_, 0, depth_, InputOutput, visual_,
                                CWColormap | CWBackPixel | CWBorderPixel | CWOverrideRedirect | CWEventMask, &attrs);
        XStoreName(display_, window_, "ScreenScribble");
        if (boardOnly_) {
            char name[] = "screenscribble";
            char className[] = "ScreenScribble";
            XClassHint windowClass{name, className};
            XSetClassHint(display_, window_, &windowClass);
            wmProtocols_ = XInternAtom(display_, "WM_PROTOCOLS", False);
            wmDelete_ = XInternAtom(display_, "WM_DELETE_WINDOW", False);
            XSetWMProtocols(display_, window_, &wmDelete_, 1);
        } else {
            XSelectInput(display_, root_, StructureNotifyMask);
        }
        canvas_ = cairo_xlib_surface_create(display_, window_, visual_, width_, height_);
        resetInk();
        setupHotkey();
        show();
    }

    void run() {
        while (running_) {
            if (!XPending(display_)) {
                pollfd input{ConnectionNumber(display_), POLLIN, 0};
                const int status = poll(&input, 1, fading_.empty() || !visible_ ? -1 : 16);
                if (status < 0 && errno != EINTR) break;
                if (input.revents & (POLLERR | POLLHUP | POLLNVAL)) break;
            }
            for (int eventCount = 0; eventCount < 128 && XPending(display_); ++eventCount) {
                XEvent event;
                XNextEvent(display_, &event);
                dispatch(event);
            }
            if (visible_ && !fading_.empty()) {
                const auto now = Clock::now();
                for (const auto& fade : fading_) dirty_.include(fade.stroke->bounds.padded(fade.stroke->width));
                std::erase_if(fading_, [&](const Fade& fade) { return now >= fade.until; });
            }
            if (visible_ && !dirty_.empty()) repaint();
        }
    }

private:
    struct Fade { History::Ink stroke; Clock::time_point until; };
    Display* display_ = nullptr;
    Window root_ = None, window_ = None, previousFocus_ = None;
    Atom wmProtocols_ = None, wmDelete_ = None;
    int previousRevert_ = RevertToPointerRoot, screen_ = 0, width_ = 0, height_ = 0, depth_ = 0;
    Visual* visual_ = nullptr;
    cairo_surface_t* canvas_ = nullptr;
    cairo_surface_t* ink_ = nullptr;
    cairo_t* inkContext_ = nullptr;
    KeyCode toggleKey_ = 0;
    History history_;
    std::shared_ptr<Stroke> active_;
    std::vector<Fade> fading_;
    Rect dirty_;
    Point cursor_{0, 0}, lastErase_{0, 0};
    Tool tool_ = Tool::Pen;
    Board board_ = Board::Screen;
    bool boardOnly_, running_ = true, visible_ = false, pass_ = false, options_ = false;
    bool erasing_ = false, persistent_ = true, focusSeen_ = false;
    std::size_t pen_ = 0, sharpie_ = 1, widthChoice_ = 1;
    double focusRadius_ = 135;

    Rect full() const { return {0, 0, double(width_), double(height_)}; }
    double scale() const { return std::max(.1, std::min(1.0, (width_ - 24) / rowWidth)); }
    double toolbarLeft() const { return (width_ - rowWidth * scale()) / 2; }
    double toolbarTop() const { return height_ - 20 - rowHeight * scale(); }
    double optionX() const { return (width_ - optionWidth * scale()) / 2; }
    double optionY() const { return toolbarTop() - (rowHeight + 8) * scale(); }

    bool hasOptions() const { return options_ && tool_ != Tool::Eraser; }
    Rect toolbarBounds() const {
        return {toolbarLeft(), hasOptions() ? optionY() : toolbarTop(), width_ - toolbarLeft(), height_ - 20.0};
    }

    void setupHotkey() {
        toggleKey_ = XKeysymToKeycode(display_, XK_a);
        auto* mods = XGetModifierMapping(display_);
        unsigned numLock = 0;
        if (mods) {
            const auto key = XKeysymToKeycode(display_, XK_Num_Lock);
            for (int modifier = 0; modifier < 8; ++modifier) {
                for (int offset = 0; offset < mods->max_keypermod; ++offset) {
                    if (mods->modifiermap[modifier * mods->max_keypermod + offset] == key) numLock = 1U << modifier;
                }
            }
            XFreeModifiermap(mods);
        }
        for (unsigned extra : {0U, unsigned(LockMask), numLock, numLock | LockMask}) {
            XGrabKey(display_, toggleKey_, ControlMask | ShiftMask | extra, root_, False, GrabModeAsync, GrabModeAsync);
        }
    }

    void updateInput() {
        if (!pass_) {
            XShapeCombineMask(display_, window_, ShapeInput, 0, 0, None, ShapeSet);
            return;
        }
        auto rectangle = [](double x, double y, double width, double height) {
            return XRectangle{short(std::floor(x)), short(std::floor(y)),
                static_cast<unsigned short>(std::ceil(width)), static_cast<unsigned short>(std::ceil(height))};
        };
        std::array input{
            rectangle(toolbarLeft(), toolbarTop(), rowWidth * scale(), rowHeight * scale()),
            rectangle(optionX(), optionY(), optionWidth * scale(), rowHeight * scale())
        };
        XShapeCombineRectangles(display_, window_, ShapeInput, 0, 0, input.data(),
                                hasOptions() ? 2 : 1, ShapeSet, Unsorted);
    }

    void restoreFocus() {
        if (previousFocus_ == None || previousFocus_ == PointerRoot) {
            XSetInputFocus(display_, PointerRoot, RevertToPointerRoot, CurrentTime);
            return;
        }
        XWindowAttributes attrs;
        if (XGetWindowAttributes(display_, previousFocus_, &attrs) && attrs.map_state == IsViewable) {
            XSetInputFocus(display_, previousFocus_, previousRevert_, CurrentTime);
        }
    }

    void show() {
        if (!boardOnly_) XGetInputFocus(display_, &previousFocus_, &previousRevert_);
        visible_ = true;
        XMapRaised(display_, window_);
        updateInput();
        if (!boardOnly_ && !pass_) XSetInputFocus(display_, window_, RevertToPointerRoot, CurrentTime);
        dirty_ = full();
        repaint();
    }

    void hide() {
        finishGesture();
        visible_ = false;
        focusSeen_ = false;
        fading_.clear();
        XUnmapWindow(display_, window_);
        if (!boardOnly_ && !pass_) restoreFocus();
        XFlush(display_);
    }

    void resetInk() {
        if (inkContext_) cairo_destroy(inkContext_);
        if (ink_) cairo_surface_destroy(ink_);
        ink_ = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, width_, height_);
        inkContext_ = cairo_create(ink_);
        rebuildInk();
    }

    void rebuildInk() { rebuildInk(full()); }

    void rebuildInk(Rect region) {
        cairo_save(inkContext_);
        cairo_rectangle(inkContext_, std::floor(region.left), std::floor(region.top),
                        std::ceil(region.right) - std::floor(region.left),
                        std::ceil(region.bottom) - std::floor(region.top));
        cairo_clip(inkContext_);
        cairo_set_operator(inkContext_, CAIRO_OPERATOR_CLEAR);
        cairo_paint(inkContext_);
        cairo_set_operator(inkContext_, CAIRO_OPERATOR_OVER);
        for (const auto& stroke : history_.strokes()) {
            if (stroke->bounds.padded(stroke->width).overlaps(region)) paintStroke(inkContext_, *stroke);
        }
        if (active_ && active_->bounds.padded(active_->width).overlaps(region)) paintStroke(inkContext_, *active_);
        cairo_restore(inkContext_);
        dirty_.include(region);
    }

    bool selected(Action action) const {
        switch (action) {
            case Action::Pen: return tool_ == Tool::Pen;
            case Action::Sharpie: return tool_ == Tool::Sharpie;
            case Action::Eraser: return tool_ == Tool::Eraser;
            case Action::Focus: return tool_ == Tool::Focus;
            case Action::Ink: return hasOptions();
            case Action::Board: return board_ != Board::Screen;
            case Action::Pass: return pass_;
            default: return false;
        }
    }

    void toolbarPanel(cairo_t* context, double w) {
        rounded(context, 0, 0, w, rowHeight, 13);
        color(context, {.09, .10, .14, .96});
        cairo_fill_preserve(context);
        color(context, {.35, .39, .48});
        cairo_set_line_width(context, 1);
        cairo_stroke(context);
        cairo_select_font_face(context, "sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_NORMAL);
        cairo_set_font_size(context, 13);
    }

    void drawToolbar(cairo_t* context) {
        cairo_save(context);
        cairo_translate(context, toolbarLeft(), toolbarTop());
        cairo_scale(context, scale(), scale());
        toolbarPanel(context, rowWidth);
        double x = 6;
        for (const auto& button : buttons) {
            const bool active = selected(button.action);
            const bool disabled = (button.action == Action::Undo && !history_.canUndo()) ||
                                  (button.action == Action::Redo && !history_.canRedo()) ||
                                  (button.action == Action::Clear && history_.strokes().empty() && fading_.empty());
            if (active) {
                rounded(context, x + 2, 6, button.width - 4, 34, 8);
                color(context, {.29, .34, .48});
                cairo_fill(context);
            }
            const char* text = button.label;
            if (button.action == Action::Board && board_ == Board::White) text = "White";
            if (button.action == Action::Board && board_ == Board::Black) text = "Black";
            label(context, text, x, 28, button.width, disabled ? Color{.53, .56, .63} : Color{.95, .96, 1});
            x += button.width;
        }
        cairo_restore(context);
        if (!hasOptions()) return;
        cairo_save(context);
        cairo_translate(context, optionX(), optionY());
        cairo_scale(context, scale(), scale());
        toolbarPanel(context, optionWidth);
        if (tool_ == Tool::Focus) {
            const std::string radius = "Spotlight radius  " + std::to_string(int(focusRadius_)) + " px";
            label(context, "−", 14, 28, 70, {.95, .96, 1});
            label(context, radius.c_str(), 88, 28, 245, {.95, .96, 1});
            label(context, "+", 337, 28, 70, {.95, .96, 1});
        } else {
            const auto activeColor = tool_ == Tool::Pen ? pen_ : sharpie_;
            for (std::size_t i = 0; i < palette.size(); ++i) {
                const double cx = 24 + 32 * i;
                cairo_arc(context, cx, 23, 8, 0, 6.283185307179586);
                color(context, palette[i]);
                cairo_fill_preserve(context);
                color(context, i == activeColor ? Color{1, 1, 1} : Color{.42, .45, .51});
                cairo_set_line_width(context, i == activeColor ? 2 : 1);
                cairo_stroke(context);
            }
            if (tool_ == Tool::Pen) {
                constexpr std::array names{"Fine", "Medium", "Bold"};
                for (std::size_t i = 0; i < names.size(); ++i) {
                    label(context, names[i], 241 + i * 58, 28, 57,
                          i == widthChoice_ ? Color{1, 1, 1} : Color{.58, .64, .76});
                }
            } else {
                label(context, persistent_ ? "Persistent" : "Auto-fade", 247, 28, 159, {.95, .96, 1});
            }
        }
        cairo_restore(context);
    }

    void repaint() {
        const auto area = dirty_;
        dirty_ = {};
        auto* context = cairo_create(canvas_);
        cairo_rectangle(context, std::floor(area.left), std::floor(area.top),
                        std::ceil(area.right) - std::floor(area.left), std::ceil(area.bottom) - std::floor(area.top));
        cairo_clip(context);
        cairo_set_operator(context, CAIRO_OPERATOR_SOURCE);
        color(context, board_ == Board::White ? Color{.98, .98, .99} :
                       board_ == Board::Black ? Color{.09, .10, .12} : Color{0, 0, 0, 0});
        cairo_paint(context);
        cairo_set_operator(context, CAIRO_OPERATOR_OVER);
        cairo_set_source_surface(context, ink_, 0, 0);
        cairo_paint(context);
        const auto now = Clock::now();
        for (const auto& fade : fading_) {
            if (fade.stroke->bounds.padded(fade.stroke->width).overlaps(area)) {
                const double fraction = std::chrono::duration<double>(fade.until - now).count() / .25;
                paintStroke(context, *fade.stroke, std::clamp(fraction, 0.0, 1.0));
            }
        }
        if (tool_ == Tool::Focus && focusSeen_ && !pass_) {
            auto* shade = cairo_pattern_create_radial(cursor_.x, cursor_.y, focusRadius_ * .66,
                                                       cursor_.x, cursor_.y, focusRadius_);
            cairo_pattern_add_color_stop_rgba(shade, 0, 0, 0, 0, 0);
            cairo_pattern_add_color_stop_rgba(shade, 1, 0, 0, 0, .60);
            cairo_set_source(context, shade);
            cairo_paint(context);
            cairo_pattern_destroy(shade);
        }
        if (toolbarBounds().overlaps(area)) drawToolbar(context);
        cairo_destroy(context);
        cairo_surface_flush(canvas_);
        XFlush(display_);
    }

    void finishGesture() {
        if (active_) {
            if (active_->transient) {
                const auto affected = active_->bounds.padded(active_->width);
                fading_.push_back({std::move(active_), Clock::now() + 1000ms});
                rebuildInk(affected);
            } else {
                history_.add(std::move(active_));
            }
        }
        if (erasing_) {
            erasing_ = false;
            history_.finishErase();
        }
        dirty_.include(toolbarBounds());
    }

    void inkAt(Point point) {
        if (!active_) return;
        const auto from = active_->points.empty() ? point : active_->points.back();
        if (!active_->points.empty() && squaredDistance(point, from, from) < 1) return;
        active_->append(point);
        color(inkContext_, active_->color);
        cairo_set_line_cap(inkContext_, CAIRO_LINE_CAP_ROUND);
        cairo_set_line_width(inkContext_, active_->width);
        paintSegment(inkContext_, from, point, active_->width);
        dirty_.include(enclosing(from, point).padded(active_->width + 1));
    }

    void eraseAt(Point point) {
        Rect affected;
        auto intersects = [&](const Stroke& stroke) {
            if (!hits(stroke, lastErase_, point)) return false;
            affected.include(stroke.bounds.padded(stroke.width));
            return true;
        };
        history_.erase(intersects);
        std::erase_if(fading_, [&](const Fade& fade) { return intersects(*fade.stroke); });
        if (!affected.empty()) rebuildInk(affected);
        lastErase_ = point;
    }

    void select(Tool next) {
        finishGesture();
        if (tool_ == Tool::Focus) dirty_ = full();
        tool_ = next;
        focusSeen_ = false;
        if (tool_ == Tool::Eraser) options_ = false;
        updateInput();
        dirty_ = full();
    }

    void changeRadius(double by) {
        focusRadius_ = std::clamp(focusRadius_ + by, 40.0, 500.0);
        dirty_ = full();
    }

    void activate(Action action) {
        switch (action) {
            case Action::Pen: select(Tool::Pen); break;
            case Action::Sharpie: select(Tool::Sharpie); break;
            case Action::Eraser: select(Tool::Eraser); break;
            case Action::Focus: select(Tool::Focus); break;
            case Action::Ink:
                if (tool_ == Tool::Eraser) break;
                options_ = !options_;
                updateInput();
                dirty_ = full();
                break;
            case Action::Board:
                finishGesture();
                board_ = board_ == Board::Screen ? Board::White :
                         board_ == Board::White ? Board::Black : boardOnly_ ? Board::White : Board::Screen;
                if (board_ == Board::White && pen_ == 5) pen_ = 6;
                if (board_ == Board::Black && pen_ == 6) pen_ = 5;
                dirty_ = full();
                break;
            case Action::Undo:
                finishGesture();
                if (history_.canUndo()) { history_.undo(); rebuildInk(); }
                break;
            case Action::Redo:
                finishGesture();
                if (history_.canRedo()) { history_.redo(); rebuildInk(); }
                break;
            case Action::Clear:
                finishGesture();
                history_.clear();
                fading_.clear();
                rebuildInk();
                break;
            case Action::Pass:
                finishGesture();
                pass_ = !pass_;
                updateInput();
                if (!boardOnly_) {
                    if (pass_) restoreFocus();
                    else {
                        XGetInputFocus(display_, &previousFocus_, &previousRevert_);
                        XSetInputFocus(display_, window_, RevertToPointerRoot, CurrentTime);
                    }
                }
                dirty_ = full();
                break;
            case Action::Close: hide(); running_ = false; break;
        }
    }

    bool toolbarClick(Point point) {
        if (point.y >= toolbarTop() && point.y < toolbarTop() + rowHeight * scale()) {
            const double x = (point.x - toolbarLeft()) / scale();
            if (x < 0 || x > rowWidth) return false;
            double right = 6;
            for (const auto& button : buttons) {
                if (x >= right && x < right + button.width) { activate(button.action); break; }
                right += button.width;
            }
            return true;
        }
        if (!hasOptions() || point.y < optionY() || point.y >= optionY() + rowHeight * scale()) return false;
        const double x = (point.x - optionX()) / scale();
        if (x < 0 || x > optionWidth) return false;
        if (tool_ == Tool::Focus) {
            if (x < 92) changeRadius(-15);
            if (x > 319) changeRadius(15);
        } else if (x >= 8 && x < 232) {
            (tool_ == Tool::Pen ? pen_ : sharpie_) = std::size_t((x - 8) / 32);
        } else if (x >= 241) {
            if (tool_ == Tool::Pen) widthChoice_ = std::min<std::size_t>(2, (x - 241) / 58);
            else persistent_ = !persistent_;
        }
        dirty_.include(toolbarBounds());
        return true;
    }

    void button(const XButtonEvent& event) {
        const Point point{double(event.x), double(event.y)};
        if (event.button == Button4 || event.button == Button5) {
            if (tool_ == Tool::Focus && !pass_) changeRadius(event.button == Button4 ? 15 : -15);
            return;
        }
        if (event.button != Button1 || toolbarClick(point) || pass_) return;
        if (tool_ == Tool::Focus) { motion(point); return; }
        if (tool_ == Tool::Eraser) {
            erasing_ = true;
            lastErase_ = point;
            eraseAt(point);
        } else {
            const bool sharpie = tool_ == Tool::Sharpie;
            active_ = std::make_shared<Stroke>(Stroke{{}, {}, palette[sharpie ? sharpie_ : pen_],
                sharpie ? 9 : widths[widthChoice_], sharpie && !persistent_});
            inkAt(point);
        }
    }

    void motion(Point next) {
        if (pass_) return;
        if (active_) inkAt(next);
        else if (erasing_) eraseAt(next);
        else if (tool_ == Tool::Focus) {
            if (!focusSeen_) dirty_ = full();
            else dirty_.include(enclosing(cursor_, next).padded(focusRadius_ + 2));
            cursor_ = next;
            focusSeen_ = true;
        }
    }

    void keys(XKeyEvent event) {
        const unsigned modifiers = event.state & (ControlMask | ShiftMask | Mod1Mask | Mod4Mask);
        if (event.keycode == toggleKey_ && modifiers == (ControlMask | ShiftMask)) {
            if (visible_) hide(); else show();
            return;
        }
        if (!visible_ || pass_) return;
        const auto symbol = XLookupKeysym(&event, 0);
        if (modifiers & ControlMask) {
            if (symbol == XK_z) activate(modifiers & ShiftMask ? Action::Redo : Action::Undo);
            return;
        }
        switch (symbol) {
            case XK_Escape: hide(); break;
            case XK_p: activate(Action::Pen); break;
            case XK_s: activate(Action::Sharpie); break;
            case XK_e: activate(Action::Eraser); break;
            case XK_f: activate(Action::Focus); break;
            case XK_w: activate(Action::Board); break;
            case XK_c: case XK_Delete: activate(Action::Clear); break;
            case XK_Tab: activate(Action::Pass); break;
            case XK_bracketleft: if (tool_ == Tool::Focus) changeRadius(-15); break;
            case XK_bracketright: if (tool_ == Tool::Focus) changeRadius(15); break;
            default:
                if (symbol >= XK_1 && symbol <= XK_7 && (tool_ == Tool::Pen || tool_ == Tool::Sharpie)) {
                    (tool_ == Tool::Pen ? pen_ : sharpie_) = symbol - XK_1;
                    dirty_.include(toolbarBounds());
                }
                break;
        }
    }

    void dispatch(XEvent& event) {
        switch (event.type) {
            case Expose:
                dirty_.include({double(event.xexpose.x), double(event.xexpose.y),
                    double(event.xexpose.x + event.xexpose.width), double(event.xexpose.y + event.xexpose.height)});
                break;
            case ConfigureNotify:
                if (event.xconfigure.window != (boardOnly_ ? window_ : root_)) break;
                if (event.xconfigure.width == width_ && event.xconfigure.height == height_) break;
                finishGesture();
                width_ = event.xconfigure.width;
                height_ = event.xconfigure.height;
                if (!boardOnly_) XResizeWindow(display_, window_, width_, height_);
                cairo_xlib_surface_set_size(canvas_, width_, height_);
                resetInk();
                updateInput();
                break;
            case ClientMessage:
                if (boardOnly_ && event.xclient.window == window_ && event.xclient.format == 32 &&
                    event.xclient.message_type == wmProtocols_ && Atom(event.xclient.data.l[0]) == wmDelete_) {
                    activate(Action::Close);
                }
                break;
            case ButtonPress: button(event.xbutton); break;
            case ButtonRelease:
                if (event.xbutton.button == Button1) {
                    if (active_ || erasing_) motion({double(event.xbutton.x), double(event.xbutton.y)});
                    finishGesture();
                }
                break;
            case MotionNotify: motion({double(event.xmotion.x), double(event.xmotion.y)}); break;
            case KeyPress: keys(event.xkey); break;
        }
    }
};

int main(int argc, char** argv) {
    const std::string_view option = argc == 2 ? argv[1] : "";
    if (option == "--help") {
        std::puts("ScreenScribble for Linux\nUsage: screenscribble [--board]\n"
                  "Ctrl+Shift+A shows or hides the overlay. Esc hides it.\n"
                  "P Pen, S Sharpie, E Eraser, F Focus, W Board, C Clear, Tab Click through.\n"
                  "1–7 chooses ink. Ctrl+Z undoes. Ctrl+Shift+Z redoes.\n"
                  "Use --board for an opaque whiteboard without an X11 compositor.");
        return 0;
    }
    if (argc > 2 || (argc == 2 && option != "--board")) {
        std::fputs("Usage: screenscribble [--board]\n", stderr);
        return 2;
    }
    try {
        App app(option == "--board");
        app.initialize();
        app.run();
    } catch (const std::exception& error) {
        std::fprintf(stderr, "ScreenScribble: %s\n", error.what());
        return 1;
    }
}
