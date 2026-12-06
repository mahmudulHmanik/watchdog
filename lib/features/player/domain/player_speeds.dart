/// Playback speeds offered by the speed menu and the `<` / `>` keys.
library;

const kPlayerSpeeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

/// The next speed in [kPlayerSpeeds] above ([dir] > 0) or below ([dir] < 0)
/// [current]; stays at the end of the list. A speed that is not in the list
/// (the 2x hold, an mpv script) steps to its nearest neighbour in that
/// direction.
double stepSpeed(double current, int dir) {
  if (dir > 0) {
    for (final v in kPlayerSpeeds) {
      if (v > current + 1e-6) return v;
    }
    return kPlayerSpeeds.last;
  }
  for (final v in kPlayerSpeeds.reversed) {
    if (v < current - 1e-6) return v;
  }
  return kPlayerSpeeds.first;
}
