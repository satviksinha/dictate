import CoreGraphics

/// Which key of the keyboard a touch lands on. The keyboard reads touches itself, so that one in
/// the gap between two keys still types.
public enum KeyHit {
    /// The key for a touch at `point`, as indexes into `rows`: each row's key frames, left to
    /// right. The row is the one nearest in height. In it, a touch on a key is that key's, however
    /// wide the key; one in a gap or past the row's ends goes to the key whose edge is nearest.
    ///
    /// Measuring to the keys' middles instead gave the ends of the space bar to return and emoji,
    /// whose middles are nearer than the middle of so wide a key.
    public static func key(at point: CGPoint, in rows: [[CGRect]]) -> (row: Int, key: Int)? {
        let filled = rows.indices.filter { !rows[$0].isEmpty }
        guard let row = filled.min(by: { abs(rows[$0][0].midY - point.y) < abs(rows[$1][0].midY - point.y) }),
            let key = rows[row].indices.min(by: {
                distance(from: point.x, to: rows[row][$0]) < distance(from: point.x, to: rows[row][$1])
            })
        else { return nil }
        return (row, key)
    }

    /// How far `x` is outside a key, side to side: zero anywhere on it.
    private static func distance(from x: CGFloat, to frame: CGRect) -> CGFloat {
        max(frame.minX - x, x - frame.maxX, 0)
    }
}
