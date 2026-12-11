from docx import Document
from docx.shared import Pt, Inches, RGBColor
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.enum.table import WD_TABLE_ALIGNMENT

OUT = r"C:\Users\Shon\Desktop\pro\cricket_app\docs\MVP_Points_System.docx"

doc = Document()

style = doc.styles["Normal"]
style.font.name = "Calibri"
style.font.size = Pt(10.5)

def h(text, level=1):
    doc.add_heading(text, level=level)

def p(text, bold=False, italic=False):
    para = doc.add_paragraph()
    run = para.add_run(text)
    run.bold = bold
    run.italic = italic
    return para

def bullets(items):
    for item in items:
        doc.add_paragraph(item, style="List Bullet")

def table(headers, rows):
    t = doc.add_table(rows=1, cols=len(headers))
    t.style = "Light Grid Accent 1"
    t.alignment = WD_TABLE_ALIGNMENT.CENTER
    hdr = t.rows[0].cells
    for i, header in enumerate(headers):
        hdr[i].text = header
        for para in hdr[i].paragraphs:
            for run in para.runs:
                run.bold = True
    for row in rows:
        cells = t.add_row().cells
        for i, value in enumerate(row):
            cells[i].text = str(value)
    doc.add_paragraph()

title = doc.add_heading("ActiScore MVP & Achievement Badges", 0)
title.alignment = WD_ALIGN_PARAGRAPH.CENTER
p("Why every number in the points system exists", italic=True)

h("1. Why we have our own system", 1)
p(
    "CricHeroes' current MVP is built on their proprietary Pressure Index. Their public "
    "article is older than the live app: the article says batters and bowlers are no longer "
    "penalised, while their app shows negative points, and their own article warns that the "
    "tables are examples that change. Matching their numbers to the decimal is therefore not "
    "possible from the outside."
)
p(
    "So ActiScore owns its model. Every weight below is stored in the database (mvp_config) and "
    "can be tuned in the admin panel without releasing a new app. The goal is not to copy "
    "another product; it is to make every point explainable to a player who asks 'why did I "
    "get 18.4?'"
)

h("2. The formula at a glance", 1)
table(
    ["Section", "What is counted", "Default weight"],
    [
        ["Batting", "Runs, fours, sixes, strike rate vs team, not out", "1.0 / 0.5 / 1.0 / 8% capped / 2.0"],
        ["Bowling", "Wickets, dots, maidens, 3/5/10-wicket bonus, economy vs team", "20 / 0.5 / 5 / 5-10-15 / capped 10"],
        ["Fielding", "Catches, stumpings, run outs", "8 / 8 / 10"],
        ["Pressure", "Ball-by-ball win-probability swing", "15% of the raw swing"],
    ],
)
p(
    "Total = Batting + Bowling + Fielding + Pressure. Each component is stored separately so the "
    "app can show the split (Bat / Bowl / Field) and a per-line breakdown sheet."
)

h("3. Batting points and why", 1)
table(
    ["Item", "Points", "Why this number"],
    [
        ["Each run", "1.0", "Runs are the currency of the game. 1 run = 1 point keeps the model readable: 50 runs is about 5 points before bonuses, which sits in the same range as one good bowling spell."],
        ["Each four", "0.5", "A boundary is worth more than the four runs alone because it also builds pressure. Half a point keeps a four from outweighing the run value."],
        ["Each six", "1.0", "Double a four: it clears the rope, usually against the field, and is the biggest single-ball event in a T20 innings."],
        ["Strike-rate adjustment", "±8% of batting points, capped at 10%", "Rewards tempo without letting a 2-over slog win the award. The 8% follows the published CricHeroes table for matches up to 20 overs; the 10% cap stops one innings from swinging the whole MVP."],
        ["Not out", "2.0", "Roughly 20 runs of value. Finishing unbeaten is a real skill and should not be invisible, but it must not beat a match-winning score."],
    ],
)
p(
    "Worked: 46 runs with 2 fours and 4 sixes at 100 strike rate in a team striking at 110. "
    "Runs 46; boundaries 1 + 4 = 5; strike-rate penalty about -0.37 (capped); total ~50.6 before "
    "the not-out bonus. The strike-rate part can only ever move the batting total by 10%."
)

h("4. Bowling points and why", 1)
table(
    ["Item", "Points", "Why this number"],
    [
        ["Each wicket", "20", "A wicket is worth about one batter's average innings in T20 cricket. 5 wickets (100 points) is roughly equivalent to a match-winning 100, which is the right balance between bat and ball."],
        ["Each dot ball", "0.5", "Dot balls are the bowler's version of a boundary: they build pressure even when no wicket falls. Half a point per dot means a maiden over is worth about 3 points before bonuses."],
        ["Each maiden", "5", "A maiden is six dots plus a psychological over. 5 points is roughly 1.5x a six, which matches how captains value it."],
        ["3 wickets", "+5", "About 25% of the wicket haul. Recognises a spell that changed the innings."],
        ["5 wickets", "+10", "About 50% of the haul. A five-for is a match-defining event."],
        ["10 wickets", "+15", "Rare in amateur cricket; a big one-off bonus rather than a scale."],
        ["Economy adjustment", "±(team RPO − bowler RPO) × overs, capped at ±10", "A bowler who concedes two runs an over less than the team rate across four overs earns 8 points. The 10-point cap stops one expensive over from erasing a five-for."],
    ],
)
p(
    "Worked: 3 wickets, 4 overs, 24 runs, team rate 8.0. Wickets 60, 3-wicket bonus 5, economy "
    "(8.0 − 6.0) × 4 = 8, dots maybe 8 × 0.5 = 4, total about 77 points — clearly a match-winning "
    "spell, which is the intent."
)

h("5. Fielding points and why", 1)
table(
    ["Item", "Points", "Why this number"],
    [
        ["Catch", "8", "About 40% of a wicket. The bowler did most of the work to create the chance; the fielder converted it. Both should be rewarded, but the bowler more."],
        ["Stumping", "8", "Same conversion value as a catch; wicket-keeping skill rather than catching."],
        ["Run out", "10", "Half a wicket plus the assist. A direct hit creates the dismissal with no bowler credit, so the fielder gets more than a catch."],
    ],
)
p(
    "Dropped catches, missed run outs and fielding positions are not recorded by the scorer, so "
    "they cannot be scored. The model never invents them."
)

h("6. Pressure Index: the modifier", 1)
p(
    "Every ball changes the batting side's win probability. We compute that change from the "
    "target, runs needed, balls left and wickets in hand, then credit the swing to the batter "
    "and debit it from the bowler. The raw swing is multiplied by 0.15, so pressure can nudge a "
    "ranking but never replace the core points."
)
p(
    "Why 15%? A tight finish should separate two otherwise equal performances, not let a single "
    "dot ball outrank a century. 15% is enough to break ties and reward context, and small "
    "enough that the award still reflects the scorecard."
)

h("7. How the awards are chosen", 1)
bullets(
    [
        "Player of the Match: the best winning-side player inside the top three of the MVP list. If no winning-side player is in the top three, the overall leader wins it.",
        "Best batter: highest batting component. Best bowler: highest bowling component.",
        "Fighter of the Match: the best losing-side player inside the top three, skipped if that player already won Player of the Match.",
        "Star performers: ranks 2–5 by total points, shown on the match summary with their Bat / Bowl / Field split.",
    ]
)

h("8. Achievement badges", 1)
p(
    "Badges are 3D medals created in the admin panel. Each badge is a rule, not code:"
)
table(
    ["Field", "Meaning"],
    [
        ["metric", "runs, balls, sr, fours, sixes, wickets, economy, dots, maidens, catches, mvp, potm, fifties, hundreds, wins, matches"],
        ["op", "at least, more than, at most, less than, exactly"],
        ["value", "the threshold, e.g. 50"],
        ["scope", "one match or a career"],
    ],
)
p(
    "Example: { metric: runs, op: >=, value: 50, scope: match } creates 'Fifty Up'. When a match "
    "finishes, the server recomputes the MVP, evaluates every active badge for every player, and "
    "stores the award. Career badges are evaluated by 'Recalculate all' and are awarded once per "
    "player. Awards are idempotent: re-running never duplicates a medal."
)
p(
    "Medals appear on the player's profile, on the match summary under 'Badges unlocked', and as "
    "an in-app notification when the player is linked to an account. Admins can preview how many "
    "players would earn a career badge before saving it."
)

h("9. Worked example from a real scored match", 1)
p("2-over match, Ucs 12 vs Shon11. Ucs 52/0, Shon 43/0. Sam: 25 runs off 7, bowled 1 over for 32.")
table(
    ["Player", "Bat", "Bowl", "Field", "Total"],
    [
        ["Sam", "~27.2", "~-6.0", "0", "~21.2"],
        ["Dhoni", "~34.9", "~-2.0", "0", "~32.9"],
        ["Tanmay", "~19.5", "~-1.0", "0", "~18.5"],
        ["Henry", "~21.6", "~+1.5", "0", "~23.1"],
    ],
)
p(
    "Numbers differ from CricHeroes because their Pressure Index weights are private. What matters "
    "is that each row can be opened in the app and every line explains itself: runs × 1.0, "
    "boundary bonus, strike-rate adjustment, wickets × 20, dots × 0.5, economy adjustment, catch "
    "× 8 and so on."
)

h("10. Tuning guide", 1)
table(
    ["If you want…", "Change this weight", "Effect"],
    [
        ["Batting to dominate", "batting_run up, bowling_wicket down", "Higher totals for big scores"],
        ["Bowling to dominate", "bowling_wicket up", "Wicket-takers climb faster"],
        ["Fairer short formats", "batting_sr_cap, bowling_economy_cap down", "Less swing in 2-over games"],
        ["More clutch weighting", "pressure_weight up", "Tight finishes matter more"],
        ["Spinners rewarded", "bowling_dot, bowling_maiden up", "Dot-ball pressure gains value"],
    ],
)

h("11. Questions players will ask", 1)
bullets(
    [
        "Why not copy CricHeroes exactly? Their live MVP uses an unpublished pressure model; their public article is out of date. We keep ours transparent and tunable instead of guessing.",
        "Why can a bowler get negative points? Economy and pressure can subtract; a costly spell is evidence against a player, and the cap keeps the damage bounded.",
        "Why is a catch only 8 and a wicket 20? The bowler created the chance, the fielder converted it; both get paid, the creator gets more.",
        "Why doesn't my 2-over 46 count like a 50-over 46? Strike-rate and economy caps keep short formats from distorting the model. Format-specific weights can be added later.",
        "Where do the badge values come from? From the same ball log. No manual entry, no votes, no hidden scores.",
    ]
)

h("12. Current defaults", 1)
table(
    ["Key", "Value"],
    [
        ["batting_run", "1.0"],
        ["batting_four / batting_six", "0.5 / 1.0"],
        ["batting_sr_pct / batting_sr_cap", "0.08 / 0.10"],
        ["batting_not_out", "2.0"],
        ["bowling_wicket", "20"],
        ["bowling_dot / bowling_maiden", "0.5 / 5"],
        ["bowling_economy_cap", "10"],
        ["bowling_w3 / w5 / w10", "5 / 10 / 15"],
        ["fielding_catch / runout / stumping", "8 / 10 / 8"],
        ["pressure_weight", "0.15"],
    ],
)

p(
    "Every weight lives in the mvp_config table and is editable in Admin → Badges. Saving new "
    "weights followed by Recalculate all updates past matches without an app release.",
    italic=True,
)

import os
os.makedirs(os.path.dirname(OUT), exist_ok=True)
doc.save(OUT)
print("saved", OUT)
