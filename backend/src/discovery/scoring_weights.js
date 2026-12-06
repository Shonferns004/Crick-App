// Weights are percentages and can be changed without touching the engine.
export const DEFAULT_WEIGHTS = Object.freeze({
  teams: 20,
  mutual: 20,
  interests: 15,
  groups: 15,
  players: 10,
  tournaments: 10,
  role: 5,
  city: 5,
});

export function weightsFromEnv() {
  const raw = process.env.DISCOVERY_WEIGHTS;
  if (!raw) return { ...DEFAULT_WEIGHTS };
  try {
    const parsed = JSON.parse(raw);
    const merged = { ...DEFAULT_WEIGHTS, ...parsed };
    const total = Object.values(merged).reduce((sum, n) => sum + Number(n || 0), 0);
    return total > 0 ? merged : { ...DEFAULT_WEIGHTS };
  } catch {
    return { ...DEFAULT_WEIGHTS };
  }
}
