"""Rebuild the shared iPad and offline browser tactical boards with Pillow."""

import base64
import json
import math
from io import BytesIO
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "BodyNote" / "Assets.xcassets"
PAGE = (1024, 768)
SUPERSAMPLE = 4
TURF = "#E1EFDB"
LINE = "#32674C"
BROKEN_LINE = "#719578"
GOAL = "#1B503B"

# FIH Rules of Hockey, Field and Equipment Specifications §1.3–1.5 (metres).
WIDTH, LENGTH, QUARTER = 55.0, 91.4, 22.9
HALF_GOAL, GOAL_DEPTH = 3.66 / 2, 1.20
CIRCLE_RADIUS, OUTER_OFFSET, PENALTY_SPOT = 14.63, 5.0, 6.475
# Keep the FIH dash centres and extend each mark from 0.30 to 0.50 m on screen.
BOARD_DASH_LENGTH, DASH_SPACING = 0.50, 3.30


def semicircle_point(distance, radius):
    """Walk from the top centre along the D's straight edge and then its arc."""
    distance_from_center = abs(distance)
    if distance_from_center <= HALF_GOAL:
        return distance, radius
    angle = (distance_from_center - HALF_GOAL) / radius
    return math.copysign(HALF_GOAL + radius * math.sin(angle), distance), radius * math.cos(angle)


def make_board(depth, sideways):
    width, height = PAGE
    field_width, field_height = (depth, WIDTH) if sideways else (WIDTH, depth)
    scale = min((width - 84) / field_width, (height - 96) / field_height)
    image = Image.new("RGB", (width * SUPERSAMPLE, height * SUPERSAMPLE), "#FFFFFF")
    draw = ImageDraw.Draw(image)

    def pixel(x, y):
        # In field coordinates x crosses the goalmouth and y runs from its baseline.
        dx, dy = (y - depth / 2, x) if sideways else (x, y - depth / 2)
        return (round((width / 2 + dx * scale) * SUPERSAMPLE),
                round((height / 2 + dy * scale) * SUPERSAMPLE))

    def line(points, color=LINE, weight=2):
        draw.line([pixel(*p) for p in points], fill=color, width=round(weight * SUPERSAMPLE), joint="curve")

    half_width = WIDTH / 2
    corners = [(-half_width, 0), (half_width, 0), (half_width, depth), (-half_width, depth)]
    draw.polygon([pixel(*p) for p in corners], fill=TURF)
    line(corners + [corners[0]])
    for mark in (QUARTER, LENGTH / 2, LENGTH - QUARTER):
        if mark < depth:
            line([(-half_width, mark), (half_width, mark)])

    def end_of_field(baseline, direction):
        def towards_midfield(x, y):
            return x, baseline + direction * y

        def circle_segment(radius, start, stop, color, weight):
            steps = max(1, math.ceil((stop - start) / 0.22))
            points = (semicircle_point(start + (stop - start) * step / steps, radius)
                      for step in range(steps + 1))
            line([towards_midfield(*p) for p in points], color, weight)

        length = HALF_GOAL + math.pi * CIRCLE_RADIUS / 2
        circle_segment(CIRCLE_RADIUS, -length, length, LINE, 2.3)
        outside = CIRCLE_RADIUS + OUTER_OFFSET
        outer_length = HALF_GOAL + math.pi * outside / 2
        half_dash = BOARD_DASH_LENGTH / 2
        repeats = math.floor((outer_length + half_dash) / DASH_SPACING)
        for index in range(-repeats, repeats + 1):
            center = index * DASH_SPACING
            circle_segment(outside, max(-outer_length, center - half_dash),
                           min(outer_length, center + half_dash), BROKEN_LINE, 1.7)

        dot_x, dot_y = pixel(*towards_midfield(0, PENALTY_SPOT))
        radius = max(2.0, 0.075 * scale) * SUPERSAMPLE
        draw.ellipse((dot_x - radius, dot_y - radius, dot_x + radius, dot_y + radius), fill=LINE)

        for side in (-1, 1):
            outside_edge = side * half_width
            line([towards_midfield(outside_edge, CIRCLE_RADIUS),
                  towards_midfield(outside_edge + side * 0.30, CIRCLE_RADIUS)])
            for offset in (5, 10):
                x = side * (HALF_GOAL + offset)
                line([towards_midfield(x, 0), towards_midfield(x, -0.30)])

        goal = [towards_midfield(-HALF_GOAL, 0), towards_midfield(-HALF_GOAL, -GOAL_DEPTH),
                towards_midfield(HALF_GOAL, -GOAL_DEPTH), towards_midfield(HALF_GOAL, 0)]
        draw.polygon([pixel(*p) for p in goal], fill="#D3E3D7")
        for x in (-HALF_GOAL / 2, 0, HALF_GOAL / 2):
            line([towards_midfield(x, 0), towards_midfield(x, -GOAL_DEPTH)], BROKEN_LINE, 0.9)
        line([towards_midfield(-HALF_GOAL, -GOAL_DEPTH / 2),
              towards_midfield(HALF_GOAL, -GOAL_DEPTH / 2)], BROKEN_LINE, 0.9)
        line(goal + [goal[0]], GOAL, 2.8)

    end_of_field(0, 1)
    if depth == LENGTH:
        end_of_field(depth, -1)
    return image.resize((width * 2, height * 2), Image.Resampling.LANCZOS)


def main():
    preview = {}
    for asset, key, depth in [("HockeyFullBoard", "hockeyFull", LENGTH),
                              ("HockeyHalfBoard", "hockeyHalf", LENGTH / 2),
                              ("HockeyQuarterBoard", "hockeyQuarter", QUARTER)]:
        buffer = BytesIO()
        make_board(depth, sideways=(depth == LENGTH)).save(buffer, format="PNG", optimize=True)
        png = buffer.getvalue()
        directory = ASSETS / (asset + ".imageset")
        directory.mkdir(exist_ok=True)
        (directory / "art.png").write_bytes(png)
        (directory / "Contents.json").write_text(
            '{"images":[{"filename":"art.png","idiom":"universal"}],"info":{"author":"xcode","version":1}}\n',
            encoding="utf-8")
        preview[key] = "data:image/png;base64," + base64.b64encode(png).decode("ascii")

    # Use the identical PNG bytes on file://, where drawing a sibling file can taint the canvas.
    script = "// Generated by Scripts/generate-hockey-boards.py\nconst hockeyBoardArt = " + json.dumps(preview, indent=2) + ";\n"
    (ROOT / "Preview" / "hockey-board-art.js").write_text(script, encoding="utf-8")


if __name__ == "__main__":
    main()
