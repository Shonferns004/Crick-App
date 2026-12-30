-- YouTube videos of a match, and the moments marked in them. Only the video's
-- id and times are kept; the video itself stays on YouTube.
CREATE TABLE IF NOT EXISTS match_videos (
  id TEXT PRIMARY KEY,
  match_id TEXT NOT NULL REFERENCES matches(id) ON DELETE CASCADE,
  youtube_id TEXT NOT NULL,
  kind TEXT NOT NULL DEFAULT 'live' CHECK (kind IN ('live', 'recorded')),
  -- The moment the video's first second was filmed; NULL until it is known.
  started_at BIGINT,
  -- Corrects the automatic times when the stream runs late or early.
  offset_seconds INTEGER NOT NULL DEFAULT 0,
  added_by TEXT,
  created_at BIGINT NOT NULL,
  UNIQUE (match_id, youtube_id)
);

CREATE TABLE IF NOT EXISTS highlights (
  id TEXT PRIMARY KEY,
  match_id TEXT NOT NULL REFERENCES matches(id) ON DELETE CASCADE,
  video_id TEXT REFERENCES match_videos(id) ON DELETE SET NULL,
  -- The phone may mark a ball before it has been saved, so this is no key.
  ball_ref TEXT,
  event TEXT NOT NULL CHECK (event IN ('four', 'six', 'wicket', 'catch', 'milestone')),
  player_id TEXT REFERENCES players(id) ON DELETE SET NULL,
  team_id TEXT REFERENCES teams(id) ON DELETE SET NULL,
  tournament_id TEXT REFERENCES tournaments(id) ON DELETE SET NULL,
  -- When the ball was scored. While start_seconds is NULL the place in the
  -- video is worked out from this and the video's start.
  happened_at BIGINT,
  start_seconds INTEGER,
  end_seconds INTEGER,
  source TEXT NOT NULL DEFAULT 'manual' CHECK (source IN ('manual', 'auto')),
  created_by TEXT,
  created_at BIGINT NOT NULL
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_highlights_ball
  ON highlights (match_id, ball_ref, event) WHERE ball_ref IS NOT NULL;
CREATE INDEX IF NOT EXISTS highlights_recent_idx ON highlights (created_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS highlights_match_idx ON highlights (match_id, created_at DESC);
CREATE INDEX IF NOT EXISTS highlights_player_idx ON highlights (player_id, created_at DESC);
CREATE INDEX IF NOT EXISTS highlights_team_idx ON highlights (team_id, created_at DESC);
CREATE INDEX IF NOT EXISTS highlights_tournament_idx ON highlights (tournament_id, created_at DESC);
CREATE INDEX IF NOT EXISTS highlights_video_idx ON highlights (video_id);
