#!/usr/bin/env python3
"""diagram.py - draws plain SVG diagrams for the execution summary page.

Usage as a library (Python 3, standard library only):

    import sys; sys.path.insert(0, os.path.expanduser("~/.claude/skills/track/scripts"))
    from diagram import Svg
    s = Svg("flow", 900, 200, "What the diagram shows, in one sentence.")
    s.box(20, 60, 160, 54, "Upload lands", pill=True)
    s.box(260, 60, 160, 54, ["Start the job", "not waited for"], "new")
    s.edge("M180 87 H258", "starts", (219, 73))
    open("summary/diagrams/flow.svg", "w").write(s.render())

Usage as a script: `diagram.py --example <out.svg>` writes the example below.

The SVG carries no colours or <style>: the summary page styles it through
classes, so it follows the page's light and dark themes. Box classes: "" (plain),
"new" (new in this change), "dim" (unchanged), "gone" (removed). Edge classes:
"dash", "new", "bad", "gone", combinable ("new dash"). Coordinates are in the
viewBox's units; the page scales the drawing to its column.
"""
import sys
from html import escape

LINE = 18  # spacing between lines of one label


def _num(v):
    return "%g" % v


class Svg:
    def __init__(self, uid, w, h, label):
        """`uid` prefixes the arrowhead's id, so give each diagram on a page its own."""
        self.uid, self.w, self.h, self.label, self.parts = uid, w, h, label, []

    def add(self, s):
        self.parts.append(s)

    def text(self, x, y, lines, cls="", anchor="middle"):
        """One or more lines centred vertically on y."""
        lines = [lines] if isinstance(lines, str) else lines
        y0 = y - (len(lines) - 1) * LINE / 2
        attr = ' class="%s"' % cls if cls else ""
        for i, ln in enumerate(lines):
            self.add('<text%s x="%s" y="%s" text-anchor="%s" dominant-baseline="central">%s</text>'
                     % (attr, _num(x), _num(y0 + i * LINE), anchor, escape(ln)))

    def box(self, x, y, w, h, lines, cls="", pill=False):
        self.add('<rect class="%s" x="%s" y="%s" width="%s" height="%s" rx="%s"/>'
                 % (("box " + cls).strip(), _num(x), _num(y), _num(w), _num(h), _num(h / 2 if pill else 7)))
        self.text(x + w / 2, y + h / 2, lines, cls)

    def cyl(self, x, y, w, h, lines, cls=""):
        """A cylinder (a store): body plus the front lip of its top."""
        r = 8
        self.add('<path class="%s" d="M%s %s a%s %s 0 0 1 %s 0 v%s a%s %s 0 0 1 %s 0 z M%s %s a%s %s 0 0 0 %s 0"/>'
                 % (("box " + cls).strip(), _num(x), _num(y + r), _num(w / 2), r, _num(w), _num(h - 2 * r),
                    _num(w / 2), r, _num(-w), _num(x), _num(y + r), _num(w / 2), r, _num(w)))
        self.text(x + w / 2, y + h / 2 + 5, lines, cls)

    def diamond(self, cx, cy, hw, hh, lines, cls=""):
        """A decision, centred on (cx, cy) with half-width hw and half-height hh."""
        self.add('<path class="%s" d="M%s %s L%s %s L%s %s L%s %s Z"/>'
                 % (("box " + cls).strip(), _num(cx - hw), _num(cy), _num(cx), _num(cy - hh),
                    _num(cx + hw), _num(cy), _num(cx), _num(cy + hh)))
        self.text(cx, cy, lines, cls)

    def frame(self, x, y, w, h, label, right=False):
        """A labelled group around other shapes; the label sits in its top corner."""
        self.add('<rect class="frame" x="%s" y="%s" width="%s" height="%s" rx="10"/>'
                 % (_num(x), _num(y), _num(w), _num(h)))
        self.add('<text class="fl" x="%s" y="%s" text-anchor="%s">%s</text>'
                 % (_num(x + w - 14 if right else x + 14), _num(y + 22), "end" if right else "start", escape(label)))

    def edge(self, d, label=None, at=None, cls=""):
        """An arrow along SVG path data `d`, with an optional label centred at `at`."""
        self.add('<path class="%s" d="%s" marker-end="url(#%s-ah)"/>' % (("edge " + cls).strip(), d, self.uid))
        if label:
            self.text(at[0], at[1], label, "el")

    def render(self):
        return ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" role="img" aria-label="%s">'
                '<defs><marker id="%s-ah" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="8" markerHeight="8"'
                ' orient="auto-start-reverse"><path class="ah" d="M0 0 L10 5 L0 10 z"/></marker></defs>%s</svg>\n'
                % (self.w, self.h, escape(self.label), self.uid, "".join(self.parts)))


def example():
    """The track lane's stages, from planning to Jet's review."""
    s = Svg("lane", 1000, 300, "A lane task moves from plan to build, review and summary, "
            "then waits for Jet's review; the summary page draws its diagrams as SVG.")
    s.frame(10, 10, 980, 150, "lane track · one task")
    bw, bh, y = 150, 54, 60
    xs = [40, 230, 420, 610, 800]
    s.box(xs[0], y, bw, bh, "plan", "dim")
    s.box(xs[1], y, bw, bh, ["build", "one unit at a time"])
    s.box(xs[2], y, bw, bh, "review")
    s.box(xs[3], y, bw, bh, ["summary", "page with SVG"], "new")
    s.box(xs[4], y, bw, bh, "jet-review", pill=True)
    for a, b in zip(xs, xs[1:]):
        s.edge("M%s %s H%s" % (a + bw, y + bh / 2, b - 2))
    s.edge("M%s %s V%s H%s V%s" % (xs[2] + bw / 2, y + bh, y + bh + 26, xs[1] + bw / 2, y + bh + 2),
           "findings to fix", ((xs[1] + xs[2] + bw) / 2, y + bh + 26), "dash")
    s.cyl(xs[3], 200, bw, 60, ["glance.json", "diagrams/"])
    s.box(xs[1], 203, bw, bh, ["Mermaid", "only diagrams"], "gone")
    s.edge("M%s %s V%s" % (xs[3] + bw / 2, 198, y + bh + 2), "reads", (xs[3] + bw / 2 + 30, 180))
    s.diamond(xs[4] + bw / 2, 230, 75, 32, ["merge?"])
    s.edge("M%s %s V%s" % (xs[4] + bw / 2, y + bh, 196), "Jet", (xs[4] + bw / 2 + 22, 178), "new")
    return s.render()


def main(argv):
    if len(argv) != 3 or argv[1] != "--example":
        sys.stderr.write("usage: diagram.py --example <out.svg>\n")
        return 2
    with open(argv[2], "w", encoding="utf-8") as f:
        f.write(example())
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
